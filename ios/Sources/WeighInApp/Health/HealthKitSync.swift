import Foundation
import HealthKit
#if canImport(WeighInKit)
import WeighInKit
#endif

public struct HealthSyncOutcome: Equatable, Sendable {
    public let written: Int
    public let error: String?
    public let atMs: Int64

    public init(written: Int = 0, error: String? = nil, atMs: Int64 = Int64(Date().timeIntervalSince1970 * 1000)) {
        self.written = written
        self.error = error
        self.atMs = atMs
    }
}

/// Copies the readings to Apple Health. Nothing is read from there.
///
/// Every value has a fixed name made of its reading's id and its kind, so an edit replaces what was written before, and a
/// deleted reading disappears from Apple Health as well.
public final class HealthKitSync {
    public struct Result {
        public var outcome: HealthSyncOutcome
        public var synced: [(UUID, Int64)] = []
        public var deleted: [UUID] = []
    }

    private enum Kind: String, CaseIterable {
        case weight, fat, lean, bmi

        static let extras: [Kind] = [.lean, .bmi]

        var type: HKQuantityType {
            switch self {
            case .weight: return HKQuantityType(.bodyMass)
            case .fat: return HKQuantityType(.bodyFatPercentage)
            case .lean: return HKQuantityType(.leanBodyMass)
            case .bmi: return HKQuantityType(.bodyMassIndex)
            }
        }

        func quantity(of m: Measurement, heightCm: Double) -> HKQuantity? {
            switch self {
            case .weight: return HKQuantity(unit: .gramUnit(with: .kilo), doubleValue: m.weightKg)
            case .fat: return m.fatPercent.map { HKQuantity(unit: .percent(), doubleValue: $0 / 100.0) }
            case .lean: return m.leanKg.map { HKQuantity(unit: .gramUnit(with: .kilo), doubleValue: $0) }
            case .bmi: return BodyComposition.bmi(weightKg: m.weightKg, heightCm: heightCm).map { HKQuantity(unit: .count(), doubleValue: $0) }
            }
        }

        func name(_ id: UUID) -> String { "weighin-\(id.uuidString)-\(rawValue)" }
    }

    private static let notAvailable = "Apple Health is not available on this device."
    private static let notAllowed = "WeighIn may not write your weight. Allow it in the Health app: tap your picture, then Apps under Privacy, then WeighIn."
    private static let notPossible = "This copy of WeighIn was installed without the right to use Apple Health."

    private let store: HKHealthStore? = HKHealthStore.isHealthDataAvailable() ? HKHealthStore() : nil

    public init() {}

    public var isAvailable: Bool { store != nil }

    private static func explain(_ error: Error) -> String {
        // This is what a copy gets that was signed without the entitlement for Apple Health.
        error.localizedDescription.contains("entitlement") ? notPossible : error.localizedDescription
    }

    private func mayWrite(_ kind: Kind) -> Bool {
        store?.authorizationStatus(for: kind.type) == .sharingAuthorized
    }

    /// Returns what went wrong, or nil.
    public func requestAuthorization(extras: Bool) async -> String? {
        guard let store else { return Self.notAvailable }
        let kinds: [Kind] = extras ? Kind.allCases : [.weight, .fat]
        do {
            try await store.requestAuthorization(toShare: Set(kinds.map(\.type)), read: [])
        } catch {
            return Self.explain(error)
        }
        // Saying no is not an error to the system. It also does not ask a second time.
        return mayWrite(.weight) ? nil : Self.notAllowed
    }

    public func sync(measurements: [Measurement], deletions: [UUID], extras: Bool, heightCm: Double) async -> Result {
        guard let store else { return Result(outcome: HealthSyncOutcome(error: Self.notAvailable)) }
        guard mayWrite(.weight) else { return Result(outcome: HealthSyncOutcome(error: Self.notAllowed)) }

        var result = Result(outcome: HealthSyncOutcome())
        var written = 0
        do {
            if !deletions.isEmpty {
                for kind in Kind.allCases {
                    try await delete(kind.type, named: deletions.map(kind.name), from: store)
                }
                result.deleted = deletions
            }

            let kinds = (extras ? Kind.allCases : [.weight, .fat]).filter(mayWrite)
            let pending = measurements.filter { $0.rev != $0.healthSyncedRev }
            for start in stride(from: 0, to: pending.count, by: 200) {
                let batch = pending[start..<min(start + 200, pending.count)]
                var samples: [HKSample] = []
                for kind in kinds {
                    var stale: [String] = []
                    for m in batch {
                        if let quantity = kind.quantity(of: m, heightCm: heightCm) {
                            samples.append(HKQuantitySample(type: kind.type, quantity: quantity, start: m.date, end: m.date, metadata: [
                                HKMetadataKeyWasUserEntered: m.source == MeasurementSource.manual,
                                HKMetadataKeySyncIdentifier: kind.name(m.id),
                                HKMetadataKeySyncVersion: Int(m.rev),
                            ]))
                        } else if m.healthSyncedRev > 0 {
                            stale.append(kind.name(m.id))
                        }
                    }
                    try await delete(kind.type, named: stale, from: store)
                }
                try await store.save(samples)
                result.synced += batch.map { ($0.id, $0.rev) }
                written += batch.count
            }
            result.outcome = HealthSyncOutcome(written: written)
        } catch {
            result.outcome = HealthSyncOutcome(written: written, error: Self.explain(error))
        }
        return result
    }

    /// Takes lean mass and BMI out of Apple Health again. Earlier versions also wrote the resting burn of a whole day for
    /// every weigh-in, which counted too much, so that goes as well.
    public func removeExtras() async {
        guard let store else { return }
        let mine = HKQuery.predicateForObjects(from: HKSource.default())
        for type in Kind.extras.map(\.type) + [HKQuantityType(.basalEnergyBurned)] where store.authorizationStatus(for: type) == .sharingAuthorized {
            _ = try? await store.deleteObjects(of: type, predicate: mine)
        }
    }

    private func delete(_ type: HKQuantityType, named names: [String], from store: HKHealthStore) async throws {
        // What was never allowed was never written.
        guard !names.isEmpty, store.authorizationStatus(for: type) == .sharingAuthorized else { return }
        do {
            _ = try await store.deleteObjects(of: type, predicate: HKQuery.predicateForObjects(withMetadataKey: HKMetadataKeySyncIdentifier, allowedValues: names))
        } catch let error as HKError where error.code == .errorNoData {
            // It is gone already.
        }
    }
}
