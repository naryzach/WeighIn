import Foundation

public struct WeighInPayload: Codable, Sendable {
    public var settings: AppSettings?
    public var profile: BodyProfile?
    public var goalWeightKg: Double?
    public var unitSystem: UnitSystem?
    public var measurements: [Measurement]
    /// Readings that were deleted here and that Apple Health still has.
    public var healthDeletions: [UUID]

    public init(
        settings: AppSettings = AppSettings(),
        measurements: [Measurement] = [],
        healthDeletions: [UUID] = []
    ) {
        self.settings = settings
        self.profile = settings.profile
        self.goalWeightKg = settings.goalWeightKg
        self.unitSystem = settings.unitSystem
        self.measurements = measurements
        self.healthDeletions = healthDeletions
    }

    private enum CodingKeys: String, CodingKey {
        case settings, profile, goalWeightKg, unitSystem, measurements, healthDeletions
    }

    /// Leaves out a reading that can't be read, and keeps all the others.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        guard c.contains(.settings) || c.contains(.measurements) else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "This is no WeighIn file."))
        }
        settings = c.value(.settings)
        profile = c.value(.profile)
        goalWeightKg = c.value(.goalWeightKg)
        unitSystem = c.value(.unitSystem)
        measurements = c.list(.measurements)
        healthDeletions = c.list(.healthDeletions)
    }
}

/// The readings and settings, in one JSON file. Used from the main thread only.
public final class WeighInRepository {
    public let baseDirectory: URL
    private let file: DataFile

    public private(set) var settings: AppSettings = AppSettings()
    /// Oldest first.
    public private(set) var measurements: [Measurement] = []
    /// Readings that were deleted here and that Apple Health still has.
    public private(set) var healthDeletions: [UUID] = []

    public var profile: BodyProfile { settings.profile }
    public var goalWeightKg: Double? { settings.goalWeightKg }
    public var unitSystem: UnitSystem { settings.unitSystem }

    /// - Parameter saveDelay: how long to collect changes before they are written. 0 writes every change at once.
    public init(baseDirectory: URL, saveDelay: TimeInterval = 0, seedDemoIfEmpty: Bool = false) {
        self.baseDirectory = baseDirectory
        self.file = DataFile(url: baseDirectory.appendingPathComponent("weigh_in.json"), delay: saveDelay)
        load(seedDemoIfEmpty: seedDemoIfEmpty)
    }

    public static func defaultLocation() -> URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        return docs.appendingPathComponent("WeighIn", isDirectory: true)
    }

    public var problem: DataFile.Problem? { file.problem }

    /// Called on the main thread when the data could not be read or written.
    public func onProblem(_ handler: @escaping (DataFile.Problem) -> Void) { file.onProblem(handler) }

    /// Writes what is still waiting. Call it when the app leaves the screen.
    public func flush() { file.flush() }

    private func load(seedDemoIfEmpty: Bool) {
        guard let payload = file.load({ try JSONDecoder().decode(WeighInPayload.self, from: $0) }) else {
            if seedDemoIfEmpty {
                measurements = Self.seedMeasurements(profile: settings.profile)
                settings.profileSet = true
                settings.goalWeightKg = settings.unitSystem == .imperial ? (170.0 / Units.lbPerKg) : 75.0
                save()
            }
            return
        }

        if let s = payload.settings {
            settings = s
        } else {
            // A file from before v1.0.3
            var migrated = AppSettings()
            if let p = payload.profile {
                migrated.sex = p.sex
                migrated.ageYears = p.ageYears
                migrated.heightCm = p.heightCm
                migrated.isAthlete = p.isAthlete
            }
            migrated.goalWeightKg = payload.goalWeightKg
            if let u = payload.unitSystem {
                migrated.unitSystem = u
            }
            migrated.profileSet = !payload.measurements.isEmpty
            settings = migrated
        }
        var known = Set<UUID>()
        measurements = payload.measurements.filter { known.insert($0.id).inserted }.sorted { $0.timeMs < $1.timeMs }
        healthDeletions = payload.healthDeletions
    }

    private func save() {
        let payload = WeighInPayload(settings: settings, measurements: measurements, healthDeletions: healthDeletions)
        file.save {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys]
            return try encoder.encode(payload)
        }
    }

    // MARK: - Readings

    private func insert(_ m: Measurement) {
        let at = measurements.firstIndex { $0.timeMs > m.timeMs } ?? measurements.endIndex
        measurements.insert(m, at: at)
    }

    @discardableResult
    public func saveFromScale(_ result: WeighInResult, timeMs: Int64 = Int64(Date().timeIntervalSince1970 * 1000)) -> Measurement {
        let comp = BodyComposition.estimate(weightKg: result.kg, impedanceOhm: result.impedanceOhm, profile: settings.profile)
        let m = Measurement(
            timeMs: timeMs,
            weightKg: result.kg,
            impedanceOhm: result.impedanceOhm,
            fatPercent: comp?.fatPercent,
            leanKg: comp?.leanMassKg,
            waterKg: comp?.waterKg,
            bmrKcal: comp?.bmrKcal,
            source: MeasurementSource.scale
        )
        insert(m)
        save()
        return m
    }

    @discardableResult
    public func addMeasurement(_ measurement: Measurement) -> Measurement {
        var m = measurement
        if m.fatPercent == nil, let imp = m.impedanceOhm {
            if let est = BodyComposition.estimate(weightKg: m.weightKg, impedanceOhm: imp, profile: settings.profile) {
                m.fatPercent = est.fatPercent
                m.leanKg = est.leanMassKg
                m.waterKg = est.waterKg
                m.bmrKcal = est.bmrKcal
            }
        } else if let fat = m.fatPercent, m.leanKg == nil {
            m.leanKg = m.weightKg * (1.0 - fat / 100.0)
        }
        insert(m)
        save()
        return m
    }

    /// Saves an edit. Body fat that was typed in is kept as it is. Otherwise it is estimated again when the weight or
    /// the impedance has changed, and left alone when only the time or the note has.
    @discardableResult
    public func updateMeasurement(
        id: UUID,
        timeMs: Int64,
        weightKg: Double,
        impedanceOhm: Int?,
        fatPercent: Double?,
        note: String?
    ) -> Measurement? {
        guard let idx = measurements.firstIndex(where: { $0.id == id }) else { return nil }
        let old = measurements[idx]

        let cleanedNote = note?.trimmingCharacters(in: .whitespacesAndNewlines)

        var updated = old
        updated.timeMs = timeMs
        updated.weightKg = weightKg
        updated.impedanceOhm = impedanceOhm
        updated.note = (cleanedNote?.isEmpty == false) ? cleanedNote : nil

        let weightChanged = weightKg != old.weightKg
        let impedanceChanged = impedanceOhm != old.impedanceOhm
        let fatChanged = fatPercent != old.fatPercent
        let comp: BodyComp? = (weightChanged || impedanceChanged) && !(fatChanged && fatPercent != nil)
            ? BodyComposition.estimate(weightKg: weightKg, impedanceOhm: impedanceOhm, profile: settings.profile)
            : nil

        if let comp {
            updated.fatPercent = comp.fatPercent
            updated.leanKg = comp.leanMassKg
            updated.waterKg = comp.waterKg
            updated.bmrKcal = comp.bmrKcal
        } else if weightChanged || fatChanged {
            updated.fatPercent = fatPercent
            updated.leanKg = fatPercent.map { weightKg * (1.0 - $0 / 100.0) }
            if weightChanged {
                updated.waterKg = nil
                updated.bmrKcal = nil
            }
        }
        guard updated != old else { return old }
        updated.rev = old.rev + 1

        measurements.remove(at: idx)
        insert(updated)
        save()
        return updated
    }

    public func deleteMeasurement(id: UUID) {
        guard let idx = measurements.firstIndex(where: { $0.id == id }) else { return }
        let gone = measurements.remove(at: idx)
        if gone.healthSyncedRev > 0 { healthDeletions.append(gone.id) }
        save()
    }

    /// Brings back a reading that was just deleted.
    public func restoreMeasurement(_ m: Measurement) {
        guard !measurements.contains(where: { $0.id == m.id }) else { return }
        var back = m
        if let idx = healthDeletions.firstIndex(of: m.id) {
            healthDeletions.remove(at: idx)
        } else if m.healthSyncedRev > 0 {
            // Apple Health has already deleted it, so it has to be sent again.
            back.rev += 1
            back.healthSyncedRev = 0
        }
        insert(back)
        save()
    }

    /// Adds the readings that are not there yet, and returns how many that were. A CSV file has no fractions of a
    /// second, so the same second and weight is the same reading.
    @discardableResult
    public func importMeasurements(_ rows: [Measurement]) -> Int {
        func second(_ m: Measurement) -> Int64 { m.timeMs / 1000 }
        var weights = Dictionary(grouping: measurements, by: second).mapValues { $0.map(\.weightKg) }
        var added = 0
        for row in rows {
            let there = weights[second(row)] ?? []
            guard !there.contains(where: { abs($0 - row.weightKg) < 0.005 }) else { continue }
            var item = row
            item.rev = 1
            item.healthSyncedRev = 0
            measurements.append(item)
            weights[second(row)] = there + [row.weightKg]
            added += 1
        }
        if added > 0 {
            measurements.sort { $0.timeMs < $1.timeMs }
            save()
        }
        return added
    }

    /// Estimates the body composition of every reading with an impedance again, for the profile as it is now.
    /// Returns how many changed. A reading for which there is no estimate keeps what it has.
    @discardableResult
    public func recalculateAll() -> Int {
        var count = 0
        for i in measurements.indices {
            let m = measurements[i]
            guard let comp = BodyComposition.estimate(weightKg: m.weightKg, impedanceOhm: m.impedanceOhm, profile: settings.profile) else { continue }
            var updated = m
            updated.fatPercent = comp.fatPercent
            updated.leanKg = comp.leanMassKg
            updated.waterKg = comp.waterKg
            updated.bmrKcal = comp.bmrKcal
            guard updated != m else { continue }
            updated.rev += 1
            measurements[i] = updated
            count += 1
        }
        if count > 0 { save() }
        return count
    }

    public func clearAllMeasurements() {
        healthDeletions += measurements.filter { $0.healthSyncedRev > 0 }.map(\.id)
        measurements.removeAll()
        save()
    }

    // MARK: - Apple Health

    public func markSynced(idsAndRevs: [(UUID, Int64)]) {
        let lookup = Dictionary(idsAndRevs, uniquingKeysWith: { $1 })
        var changed = false
        for i in measurements.indices {
            if let syncedRev = lookup[measurements[i].id], measurements[i].rev == syncedRev {
                measurements[i].healthSyncedRev = syncedRev
                changed = true
            }
        }
        if changed { save() }
    }

    public func markDeletionsSynced(_ ids: [UUID]) {
        guard !ids.isEmpty else { return }
        let done = Set(ids)
        healthDeletions.removeAll { done.contains($0) }
        save()
    }

    /// Makes every reading wait to be sent again. The higher number matters: Apple Health ignores one that it has.
    public func markAllUnsynced() {
        for i in measurements.indices { measurements[i].rev += 1 }
        save()
    }

    // MARK: - Settings

    public func updateSettings(_ transform: (inout AppSettings) -> Void) {
        let old = settings
        transform(&settings)
        if settings != old { save() }
    }

    // MARK: - Example data

    public static func seedMeasurements(profile: BodyProfile) -> [Measurement] {
        var list = [Measurement]()
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        let dayMs: Int64 = 86_400_000

        let startWeight = 84.5
        let endWeight = 78.2
        let totalDays = 60

        for i in 0..<totalDays {
            let progress = Double(i) / Double(totalDays)
            let base = startWeight - (startWeight - endWeight) * progress
            let noise = sin(Double(i) * 0.7) * 0.45 + cos(Double(i) * 1.3) * 0.25
            let weight = base + noise

            let time = nowMs - Int64(totalDays - i) * dayMs
            let impedance = 510 + Int(sin(Double(i)) * 25.0)
            let comp = BodyComposition.estimate(weightKg: weight, impedanceOhm: impedance, profile: profile)

            list.append(Measurement(
                timeMs: time,
                weightKg: (weight * 10).rounded() / 10.0,
                impedanceOhm: impedance,
                fatPercent: comp?.fatPercent,
                leanKg: comp?.leanMassKg,
                waterKg: comp?.waterKg,
                bmrKcal: comp?.bmrKcal,
                source: MeasurementSource.scale
            ))
        }
        return list
    }
}
