import Foundation
#if canImport(HealthKit)
import HealthKit
#endif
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

/// Optional Apple Health (HealthKit) write-only sync helper.
/// Cleanly guarded by `HKHealthStore.isHealthDataAvailable()` so unsigned/sideloaded builds
/// compile cleanly and fail gracefully at runtime if HealthKit entitlements are not signed in.
public final class HealthKitSync {
    #if canImport(HealthKit)
    private let store: HKHealthStore?
    #endif

    public init() {
        #if canImport(HealthKit)
        self.store = HKHealthStore.isHealthDataAvailable() ? HKHealthStore() : nil
        #endif
    }

    public var isAvailable: Bool {
        #if canImport(HealthKit)
        return HKHealthStore.isHealthDataAvailable()
        #else
        return false
        #endif
    }

    #if canImport(HealthKit)
    private func shareTypes(extras: Bool) -> Set<HKSampleType> {
        var types: Set<HKSampleType> = []
        if let weight = HKQuantityType.quantityType(forIdentifier: .bodyMass) {
            types.insert(weight)
        }
        if let fat = HKQuantityType.quantityType(forIdentifier: .bodyFatPercentage) {
            types.insert(fat)
        }
        if extras {
            if let lean = HKQuantityType.quantityType(forIdentifier: .leanBodyMass) {
                types.insert(lean)
            }
            if let bmr = HKQuantityType.quantityType(forIdentifier: .basalEnergyBurned) {
                types.insert(bmr)
            }
        }
        return types
    }
    #endif

    public func requestAuthorization(extras: Bool) async -> String? {
        #if canImport(HealthKit)
        guard let store else {
            return "Apple Health is not available on this device."
        }
        let types = shareTypes(extras: extras)
        do {
            try await store.requestAuthorization(toShare: types, read: [])
            return nil
        } catch {
            return "Apple Health access could not be enabled: \(error.localizedDescription)"
        }
        #else
        return "Apple Health is not available on this platform."
        #endif
    }

    public func sync(measurements: [Measurement], extras: Bool) async -> (outcome: HealthSyncOutcome, synced: [(UUID, Int64)]) {
        #if canImport(HealthKit)
        guard let store else {
            return (HealthSyncOutcome(error: "Apple Health is not available on this device."), [])
        }

        let pending = measurements.filter { $0.rev != $0.healthSyncedRev }
        guard !pending.isEmpty else {
            return (HealthSyncOutcome(written: 0), [])
        }

        var samples: [HKSample] = []
        var synced: [(UUID, Int64)] = []

        for m in pending {
            let date = m.date
            let baseMeta: [String: Any] = [
                HKMetadataKeyWasUserEntered: m.source == MeasurementSource.manual,
            ]

            if let weightType = HKQuantityType.quantityType(forIdentifier: .bodyMass) {
                var meta = baseMeta
                meta[HKMetadataKeySyncIdentifier] = "weighin-\(m.id.uuidString)-weight"
                meta[HKMetadataKeySyncVersion] = Int(m.rev)
                samples.append(HKQuantitySample(
                    type: weightType,
                    quantity: HKQuantity(unit: .gramUnit(with: .kilo), doubleValue: m.weightKg),
                    start: date,
                    end: date,
                    metadata: meta
                ))
            }

            if let fat = m.fatPercent, let fatType = HKQuantityType.quantityType(forIdentifier: .bodyFatPercentage) {
                var meta = baseMeta
                meta[HKMetadataKeySyncIdentifier] = "weighin-\(m.id.uuidString)-fat"
                meta[HKMetadataKeySyncVersion] = Int(m.rev)
                samples.append(HKQuantitySample(
                    type: fatType,
                    quantity: HKQuantity(unit: .percent(), doubleValue: fat / 100.0),
                    start: date,
                    end: date,
                    metadata: meta
                ))
            }

            if extras {
                if let lean = m.leanKg, let leanType = HKQuantityType.quantityType(forIdentifier: .leanBodyMass) {
                    var meta = baseMeta
                    meta[HKMetadataKeySyncIdentifier] = "weighin-\(m.id.uuidString)-lean"
                    meta[HKMetadataKeySyncVersion] = Int(m.rev)
                    samples.append(HKQuantitySample(
                        type: leanType,
                        quantity: HKQuantity(unit: .gramUnit(with: .kilo), doubleValue: lean),
                        start: date,
                        end: date,
                        metadata: meta
                    ))
                }
                if let bmr = m.bmrKcal, let bmrType = HKQuantityType.quantityType(forIdentifier: .basalEnergyBurned) {
                    var meta = baseMeta
                    meta[HKMetadataKeySyncIdentifier] = "weighin-\(m.id.uuidString)-bmr"
                    meta[HKMetadataKeySyncVersion] = Int(m.rev)
                    samples.append(HKQuantitySample(
                        type: bmrType,
                        quantity: HKQuantity(unit: .kilocalorie(), doubleValue: bmr),
                        start: date,
                        end: date,
                        metadata: meta
                    ))
                }
            }

            synced.append((m.id, m.rev))
        }

        guard !samples.isEmpty else {
            return (HealthSyncOutcome(written: 0), [])
        }

        do {
            try await store.save(samples)
            return (HealthSyncOutcome(written: pending.count), synced)
        } catch {
            return (HealthSyncOutcome(error: error.localizedDescription), [])
        }
        #else
        return (HealthSyncOutcome(error: "Apple Health is not available on this platform."), [])
        #endif
    }
}
