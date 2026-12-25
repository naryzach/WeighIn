import Foundation
import SwiftUI
import Combine
#if canImport(WeighInKit)
import WeighInKit
#endif

public struct ToastMessage: Identifiable, Equatable {
    public let id = UUID()
    public let text: String
    public let actionLabel: String?

    public init(text: String, actionLabel: String? = nil) {
        self.text = text
        self.actionLabel = actionLabel
    }
}

@MainActor
public final class AppState: ObservableObject {
    public let repository: WeighInRepository
    public let scaleManager: ScaleManager
    public let healthSync: HealthKitSync

    @Published public private(set) var settings: AppSettings
    @Published public private(set) var analysis: Analysis
    @Published public private(set) var lastHealthSync: HealthSyncOutcome?
    @Published public var toast: ToastMessage?

    private var toastAction: (() -> Void)?
    private var toastDismissTask: Task<Void, Never>?
    private var healthSyncTask: Task<Void, Never>?
    private var cancellables = Set<AnyCancellable>()

    public init(repository: WeighInRepository = WeighInRepository(baseDirectory: WeighInRepository.defaultLocation())) {
        self.repository = repository
        self.scaleManager = ScaleManager()
        self.healthSync = HealthKitSync()
        self.settings = repository.settings
        self.analysis = Analysis(rows: repository.measurements)
        self.scaleManager.units = repository.settings.unitSystem

        // Forward scale state updates and handle finished scale weigh-ins
        scaleManager.objectWillChange
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)

        scaleManager.results
            .receive(on: DispatchQueue.main)
            .sink { [weak self] result in
                self?.handleScaleResult(result)
            }
            .store(in: &cancellables)
    }

    // MARK: - Convenience Getters

    public var measurements: [Measurement] { analysis.rows }
    public var profile: BodyProfile { settings.profile }
    public var goalWeightKg: Double? { settings.goalWeightKg }
    public var unitSystem: UnitSystem { settings.unitSystem }
    public var latestMeasurement: Measurement? { analysis.latest }
    public var previousMeasurement: Measurement? { analysis.previous }
    public var pendingHealthCount: Int { measurements.filter { $0.rev != $0.healthSyncedRev }.count }

    public var selectedMetric: Metric {
        Metric(rawValue: settings.trendsMetric) ?? .weight
    }

    public var selectedRange: TrendRange {
        TrendRange(rawValue: settings.trendsRange) ?? .month
    }

    // MARK: - Lifecycle

    public func onSceneActive() {
        if settings.profileSet && settings.isScalePaired {
            scaleManager.startListening(
                identifier: settings.scaleIdentifier,
                name: settings.scaleName,
                units: settings.unitSystem
            )
        }
    }

    public func onSceneBackground() {
        scaleManager.stopListening()
    }

    // MARK: - Measurements & Scale Results

    private func handleScaleResult(_ result: WeighInResult) {
        let saved = repository.saveFromScale(result)
        reloadAnalysis()
        scheduleHealthSync()
        let label = Units.weight(kg: saved.weightKg, system: settings.unitSystem)
        showToast("Saved \(label)", actionLabel: "Undo") { [weak self] in
            self?.deleteMeasurement(id: saved.id, offerUndo: false)
        }
    }

    public func addManualMeasurement(
        timeMs: Int64,
        weightKg: Double,
        impedanceOhm: Int?,
        fatPercent: Double?,
        note: String?
    ) {
        let cleanedNote = note?.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalNote = (cleanedNote?.isEmpty == false) ? cleanedNote : nil
        let m = Measurement(
            timeMs: timeMs,
            weightKg: weightKg,
            impedanceOhm: impedanceOhm,
            fatPercent: fatPercent,
            leanKg: fatPercent.map { weightKg * (1.0 - $0 / 100.0) },
            source: MeasurementSource.manual,
            note: finalNote
        )
        _ = repository.addMeasurement(m)
        reloadAnalysis()
        scheduleHealthSync()
    }

    public func editMeasurement(
        _ old: Measurement,
        timeMs: Int64,
        weightKg: Double,
        impedanceOhm: Int?,
        fatPercent: Double?,
        note: String?
    ) {
        _ = repository.updateMeasurement(
            id: old.id,
            timeMs: timeMs,
            weightKg: weightKg,
            impedanceOhm: impedanceOhm,
            fatPercent: fatPercent,
            note: note
        )
        reloadAnalysis()
        scheduleHealthSync()
    }

    public func deleteMeasurement(id: UUID, offerUndo: Bool = true) {
        let removed = measurements.first { $0.id == id }
        repository.deleteMeasurement(id: id)
        reloadAnalysis()
        scheduleHealthSync()
        if offerUndo, let removed {
            let label = Units.weight(kg: removed.weightKg, system: settings.unitSystem)
            showToast("Deleted \(label)", actionLabel: "Undo") { [weak self] in
                self?.restoreMeasurement(removed)
            }
        }
    }

    public func restoreMeasurement(_ m: Measurement) {
        repository.restoreMeasurement(m)
        reloadAnalysis()
        scheduleHealthSync()
    }

    public func importCsvText(_ text: String) {
        let parsed = MeasurementCsv.parse(text, defaultUnits: settings.unitSystem)
        if let problem = parsed.problem {
            showToast(problem)
            return
        }
        let added = repository.importMeasurements(parsed.rows)
        reloadAnalysis()
        if added > 0 { scheduleHealthSync() }
        let plural = added == 1 ? "" : "s"
        let skipNote = parsed.skipped > 0 ? ", skipped \(parsed.skipped) unreadable row\(parsed.skipped == 1 ? "" : "s")." : "."
        showToast("Imported \(added) new reading\(plural)\(skipNote)")
    }

    public func exportCsvText() -> String {
        MeasurementCsv.export(measurements)
    }

    public func recalculateBodyComposition() {
        let count = repository.recalculateAll()
        reloadAnalysis()
        if count > 0 { scheduleHealthSync() }
        showToast("Recalculated \(count) reading\(count == 1 ? "" : "s").")
    }

    public func clearAllMeasurements() {
        repository.clearAllMeasurements()
        reloadAnalysis()
        showToast("All readings deleted.")
    }

    // MARK: - Settings

    public func updateSettings(_ transform: (inout AppSettings) -> Void) {
        repository.updateSettings(transform)
        settings = repository.settings
        scaleManager.units = settings.unitSystem
        if settings.profileSet && settings.isScalePaired {
            scaleManager.startListening(
                identifier: settings.scaleIdentifier,
                name: settings.scaleName,
                units: settings.unitSystem
            )
        } else if !settings.isScalePaired {
            scaleManager.stopListening()
        }
    }

    public func pairScale(identifier: String, name: String?) {
        updateSettings {
            $0.scaleIdentifier = identifier
            $0.scaleName = name ?? identifier
        }
    }

    public func forgetScale() {
        updateSettings {
            $0.scaleIdentifier = nil
            $0.scaleName = nil
        }
    }

    // MARK: - HealthKit Sync

    public func setHealthKitEnabled(_ enabled: Bool) async {
        if !enabled {
            updateSettings { $0.healthKitEnabled = false }
            return
        }
        if let err = await healthSync.requestAuthorization(extras: settings.healthKitExtras) {
            showToast(err)
            return
        }
        updateSettings { $0.healthKitEnabled = true }
        await syncHealthNow(resendAll: true)
    }

    public func setHealthKitExtras(_ enabled: Bool) async {
        if enabled && settings.healthKitEnabled {
            if let err = await healthSync.requestAuthorization(extras: true) {
                showToast(err)
                return
            }
        }
        updateSettings { $0.healthKitExtras = enabled }
        if enabled && settings.healthKitEnabled {
            await syncHealthNow(resendAll: true)
        }
    }

    public func syncHealthNow(resendAll: Bool = false) async {
        guard settings.healthKitEnabled else { return }
        if resendAll {
            repository.markAllUnsynced()
            reloadAnalysis()
        }
        let result = await healthSync.sync(measurements: measurements, extras: settings.healthKitExtras)
        if !result.synced.isEmpty {
            repository.markSynced(idsAndRevs: result.synced)
            reloadAnalysis()
        }
        lastHealthSync = result.outcome
        if let err = result.outcome.error {
            showToast("Apple Health sync failed: \(err)")
        } else if resendAll {
            let n = result.outcome.written
            showToast("Sent \(n) reading\(n == 1 ? "" : "s") to Apple Health.")
        } else {
            showToast("Synced with Apple Health.")
        }
    }

    private func scheduleHealthSync() {
        guard settings.healthKitEnabled else { return }
        healthSyncTask?.cancel()
        healthSyncTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            guard !Task.isCancelled, let self else { return }
            let result = await self.healthSync.sync(measurements: self.measurements, extras: self.settings.healthKitExtras)
            if !result.synced.isEmpty {
                self.repository.markSynced(idsAndRevs: result.synced)
                self.reloadAnalysis()
            }
            self.lastHealthSync = result.outcome
        }
    }

    // MARK: - Toast

    public func showToast(_ text: String, actionLabel: String? = nil, action: (() -> Void)? = nil) {
        toastDismissTask?.cancel()
        toastAction = action
        withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) {
            toast = ToastMessage(text: text, actionLabel: actionLabel)
        }
        toastDismissTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: actionLabel != nil ? 6_000_000_000 : 3_200_000_000)
            guard !Task.isCancelled else { return }
            self?.dismissToast()
        }
    }

    public func performToastAction() {
        let action = toastAction
        dismissToast()
        action?()
    }

    public func dismissToast() {
        toastDismissTask?.cancel()
        toastAction = nil
        withAnimation(.easeOut(duration: 0.2)) {
            toast = nil
        }
    }

    private func reloadAnalysis() {
        analysis = Analysis(rows: repository.measurements)
    }
}
