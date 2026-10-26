import Foundation
import SwiftUI
import Combine
#if canImport(WeighInKit)
import WeighInKit
#endif

public final class AppState: ObservableObject {
    @Published public var repository: WeighInRepository
    @Published public var showingAddModal: Bool = false
    @Published public var selectedTrendSpanDays: Int = 30

    public init(repository: WeighInRepository = WeighInRepository(baseDirectory: WeighInRepository.defaultLocation())) {
        self.repository = repository
    }

    public var measurements: [Measurement] {
        repository.measurements
    }

    public var profile: BodyProfile {
        repository.profile
    }

    public var goalWeightKg: Double? {
        repository.goalWeightKg
    }

    public var unitSystem: UnitSystem {
        repository.unitSystem
    }

    public var latestMeasurement: Measurement? {
        measurements.last
    }

    public var samples: [Sample] {
        measurements.map { Sample(timeMs: $0.timeMs, value: $0.weightKg) }
    }

    public var smoothedTrend: [Double] {
        Trend.smooth(samples: samples)
    }

    public var latestTrendWeightKg: Double? {
        smoothedTrend.last
    }

    public var change7DaysKg: Double? {
        guard let nowMs = measurements.last?.timeMs else { return nil }
        return Trend.changeOver(samples: samples, trend: smoothedTrend, days: 7, nowMs: nowMs)
    }

    public var change30DaysKg: Double? {
        guard let nowMs = measurements.last?.timeMs else { return nil }
        return Trend.changeOver(samples: samples, trend: smoothedTrend, days: 30, nowMs: nowMs)
    }

    public var weeklyPaceKg: Double? {
        Trend.slopePerWeek(samples: samples, windowDays: selectedTrendSpanDays)
    }

    public var goalEtaDate: Date? {
        guard let currentTrend = latestTrendWeightKg, let goal = goalWeightKg else { return nil }
        let nowMs = measurements.last?.timeMs ?? Int64(Date().timeIntervalSince1970 * 1000)
        guard let etaMs = Trend.goalEtaMs(currentTrend: currentTrend, goal: goal, slopePerWeek: weeklyPaceKg, nowMs: nowMs) else {
            return nil
        }
        return Date(timeIntervalSince1970: Double(etaMs) / 1000.0)
    }

    public var currentBMI: Double? {
        guard let m = latestMeasurement else { return nil }
        return BodyComposition.bmi(weightKg: m.weightKg, heightCm: profile.heightCm)
    }

    public func refresh() {
        objectWillChange.send()
    }

    public func addMeasurement(weightKg: Double, impedanceOhm: Int? = nil, note: String? = nil) {
        let m = Measurement(
            weightKg: weightKg,
            impedanceOhm: impedanceOhm,
            source: impedanceOhm != nil ? "scale" : "manual",
            note: note
        )
        repository.addMeasurement(m)
        refresh()
    }

    public func deleteMeasurement(id: UUID) {
        repository.deleteMeasurement(id: id)
        refresh()
    }

    public func updateProfile(_ newProfile: BodyProfile) {
        repository.updateProfile(newProfile)
        refresh()
    }

    public func updateGoalWeight(_ goalKg: Double?) {
        repository.updateGoalWeight(goalKg)
        refresh()
    }

    public func updateUnitSystem(_ unit: UnitSystem) {
        repository.updateUnitSystem(unit)
        refresh()
    }

    public func resetToDefaults() {
        repository.resetToDefaults()
        refresh()
    }
}
