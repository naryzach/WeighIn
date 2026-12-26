import Foundation
import SwiftUI
import Combine
import UIKit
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
    @Published public private(set) var isHealthBusy = false
    @Published public var toast: ToastMessage?
    /// The data could not be read or saved. Shown as an alert.
    @Published public var problem: DataFile.Problem?

    private var toastAction: (() -> Void)?
    private var toastDismissTask: Task<Void, Never>?
    private var healthSyncTask: Task<Void, Never>?
    private var cancellables = Set<AnyCancellable>()

    public init(repository: WeighInRepository = WeighInRepository(baseDirectory: WeighInRepository.defaultLocation(), saveDelay: 0.5)) {
        self.repository = repository
        self.scaleManager = ScaleManager()
        self.healthSync = HealthKitSync()
        self.settings = repository.settings
        self.analysis = Analysis(rows: repository.measurements)
        self.scaleManager.units = repository.settings.unitSystem

        repository.onProblem { [weak self] problem in self?.problem = problem }

        scaleManager.results
            .receive(on: DispatchQueue.main)
            .sink { [weak self] result in
                self?.handleScaleResult(result)
            }
            .store(in: &cancellables)

        // The screen stays on while someone stands on the scale.
        scaleManager.$state
            .map { state -> Bool in
                switch state {
                case .connecting, .weighing, .measuring: return true
                default: return false
                }
            }
            .removeDuplicates()
            .sink { UIApplication.shared.isIdleTimerDisabled = $0 }
            .store(in: &cancellables)
    }

    // MARK: - Convenience Getters

    public var measurements: [Measurement] { analysis.rows }
    public var profile: BodyProfile { settings.profile }
    public var goalWeightKg: Double? { settings.goalWeightKg }
    public var unitSystem: UnitSystem { settings.unitSystem }
    public var latestMeasurement: Measurement? { analysis.latest }
    public var previousMeasurement: Measurement? { analysis.previous }
    public var pendingHealthCount: Int {
        measurements.filter { $0.rev != $0.healthSyncedRev }.count + repository.healthDeletions.count
    }

    public var selectedMetric: Metric {
        Metric(rawValue: settings.trendsMetric) ?? .weight
    }

    public var selectedRange: TrendRange {
        TrendRange(rawValue: settings.trendsRange) ?? .month
    }

    // MARK: - Lifecycle

    public func onSceneActive() {
        listen()
        if settings.healthKitEnabled && pendingHealthCount > 0 { scheduleHealthSync() }
    }

    public func onSceneBackground() {
        scaleManager.stopListening()
        flush()
    }

    /// Writes what is still waiting to be saved.
    public func flush() { repository.flush() }

    private func listen() {
        guard settings.profileSet && settings.isScalePaired else { return scaleManager.stopListening() }
        scaleManager.startListening(
            identifier: settings.scaleIdentifier,
            name: settings.scaleName,
            units: settings.unitSystem
        )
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
        showToast(count == 0 ? "All estimates already fit your profile." : "Recalculated \(count) reading\(count == 1 ? "" : "s").")
    }

    public func clearAllMeasurements() {
        repository.clearAllMeasurements()
        reloadAnalysis()
        scheduleHealthSync()
        showToast("All readings deleted.")
    }

    // MARK: - Settings

    public func updateSettings(_ transform: (inout AppSettings) -> Void) {
        let old = settings
        repository.updateSettings(transform)
        guard repository.settings != old else { return }
        settings = repository.settings
        scaleManager.units = settings.unitSystem
        if settings.profileSet != old.profileSet || settings.scaleIdentifier != old.scaleIdentifier || settings.scaleName != old.scaleName {
            listen()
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
        guard enabled else {
            healthSyncTask?.cancel()
            updateSettings { $0.healthKitEnabled = false }
            return
        }
        isHealthBusy = true
        let problem = await healthSync.requestAuthorization(extras: settings.healthKitExtras)
        isHealthBusy = false
        if let problem {
            showToast(problem)
            return
        }
        updateSettings { $0.healthKitEnabled = true }
        await syncHealthNow(resendAll: true)
    }

    public func setHealthKitExtras(_ enabled: Bool) async {
        if enabled && settings.healthKitEnabled {
            isHealthBusy = true
            let problem = await healthSync.requestAuthorization(extras: true)
            isHealthBusy = false
            if let problem {
                showToast(problem)
                return
            }
        }
        updateSettings { $0.healthKitExtras = enabled }
        // Also when switching on: it takes the values out that earlier versions wrote wrongly.
        await healthSync.removeExtras()
        if enabled && settings.healthKitEnabled {
            await syncHealthNow(resendAll: true)
        }
    }

    /// Sends what is waiting, and says how it went.
    public func syncHealthNow(resendAll: Bool = false) async {
        guard settings.healthKitEnabled, !isHealthBusy else { return }
        if resendAll { repository.markAllUnsynced() }
        let outcome = await sendToHealth()
        if let err = outcome.error {
            showToast("Apple Health sync failed: \(err)")
        } else if resendAll {
            let n = outcome.written
            showToast("Sent \(n) reading\(n == 1 ? "" : "s") to Apple Health.")
        } else {
            showToast("Apple Health is up to date.")
        }
    }

    private func sendToHealth() async -> HealthSyncOutcome {
        isHealthBusy = true
        let result = await healthSync.sync(
            measurements: repository.measurements,
            deletions: repository.healthDeletions,
            extras: settings.healthKitExtras,
            heightCm: settings.heightCm
        )
        isHealthBusy = false
        repository.markSynced(idsAndRevs: result.synced)
        repository.markDeletionsSynced(result.deleted)
        lastHealthSync = result.outcome
        reloadAnalysis()
        return result.outcome
    }

    /// Sends soon. The delay lets a quick "Undo" cancel out before anything leaves the app.
    private func scheduleHealthSync() {
        guard settings.healthKitEnabled else { return }
        healthSyncTask?.cancel()
        healthSyncTask = Task { [weak self] in
            repeat {
                try? await Task.sleep(nanoseconds: 3_000_000_000)
                guard !Task.isCancelled, let self else { return }
                if !self.isHealthBusy {
                    _ = await self.sendToHealth()
                    return
                }
            } while true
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

    /// Has to follow every change of the readings.
    private func reloadAnalysis() {
        analysis = Analysis(rows: repository.measurements)
    }
}
