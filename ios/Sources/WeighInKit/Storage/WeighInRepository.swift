import Foundation

public struct WeighInPayload: Codable, Sendable {
    public var settings: AppSettings?
    public var profile: BodyProfile?
    public var goalWeightKg: Double?
    public var unitSystem: UnitSystem?
    public var measurements: [Measurement]

    public init(
        settings: AppSettings = AppSettings(),
        measurements: [Measurement] = []
    ) {
        self.settings = settings
        self.profile = settings.profile
        self.goalWeightKg = settings.goalWeightKg
        self.unitSystem = settings.unitSystem
        self.measurements = measurements
    }
}

public final class WeighInRepository: @unchecked Sendable {
    public let baseDirectory: URL
    private let dbFile: URL
    private let lock = NSLock()

    public private(set) var settings: AppSettings = AppSettings()
    public private(set) var measurements: [Measurement] = []

    public var profile: BodyProfile { settings.profile }
    public var goalWeightKg: Double? { settings.goalWeightKg }
    public var unitSystem: UnitSystem { settings.unitSystem }

    public init(baseDirectory: URL, seedDemoIfEmpty: Bool = false) {
        self.baseDirectory = baseDirectory
        self.dbFile = baseDirectory.appendingPathComponent("weigh_in.json")
        try? FileManager.default.createDirectory(at: baseDirectory, withIntermediateDirectories: true)
        load(seedDemoIfEmpty: seedDemoIfEmpty)
    }

    public static func defaultLocation() -> URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        return docs.appendingPathComponent("WeighIn", isDirectory: true)
    }

    public func load(seedDemoIfEmpty: Bool = false) {
        lock.lock()
        defer { lock.unlock() }

        guard let data = try? Data(contentsOf: dbFile) else {
            self.settings = AppSettings()
            self.measurements = seedDemoIfEmpty ? Self.seedMeasurements(profile: settings.profile) : []
            if seedDemoIfEmpty {
                self.settings.profileSet = true
                self.settings.goalWeightKg = self.settings.unitSystem == .imperial ? (170.0 / Units.lbPerKg) : 75.0
            }
            saveLocked()
            return
        }

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        if let payload = try? decoder.decode(WeighInPayload.self, from: data) {
            if let s = payload.settings {
                self.settings = s
            } else {
                // Migrate legacy WeighInPayload (pre-v1.0.3)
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
                self.settings = migrated
            }
            self.measurements = payload.measurements.sorted { $0.timeMs < $1.timeMs }
        } else {
            self.settings = AppSettings()
            self.measurements = []
        }
    }

    public func save() {
        lock.lock()
        defer { lock.unlock() }
        saveLocked()
    }

    private func saveLocked() {
        let payload = WeighInPayload(settings: self.settings, measurements: self.measurements)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        if let data = try? encoder.encode(payload) {
            try? data.write(to: dbFile, options: .atomic)
        }
    }

    @discardableResult
    public func saveFromScale(_ result: WeighInResult, timeMs: Int64 = Int64(Date().timeIntervalSince1970 * 1000)) -> Measurement {
        lock.lock()
        defer { lock.unlock() }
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
        measurements.append(m)
        measurements.sort { $0.timeMs < $1.timeMs }
        saveLocked()
        return m
    }

    @discardableResult
    public func addMeasurement(_ measurement: Measurement) -> Measurement {
        lock.lock()
        defer { lock.unlock() }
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
        measurements.append(m)
        measurements.sort { $0.timeMs < $1.timeMs }
        saveLocked()
        return m
    }

    @discardableResult
    public func updateMeasurement(
        id: UUID,
        timeMs: Int64,
        weightKg: Double,
        impedanceOhm: Int?,
        fatPercent: Double?,
        note: String?
    ) -> Measurement? {
        lock.lock()
        defer { lock.unlock() }
        guard let idx = measurements.firstIndex(where: { $0.id == id }) else { return nil }
        let old = measurements[idx]

        let cleanedNote = note?.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalNote = (cleanedNote?.isEmpty == false) ? cleanedNote : nil

        let impedanceChanged = impedanceOhm != old.impedanceOhm
        let fatEditedManually = fatPercent != old.fatPercent && !impedanceChanged
        let comp: BodyComp? = (!fatEditedManually && impedanceOhm != nil)
            ? BodyComposition.estimate(weightKg: weightKg, impedanceOhm: impedanceOhm, profile: settings.profile)
            : nil

        let finalFat = comp?.fatPercent ?? fatPercent
        let finalLean = comp?.leanMassKg ?? finalFat.map { weightKg * (1.0 - $0 / 100.0) }
        let finalWater = comp?.waterKg ?? (weightKg == old.weightKg ? old.waterKg : nil)
        let finalBmr = comp?.bmrKcal ?? (weightKg == old.weightKg ? old.bmrKcal : nil)

        var updated = old
        updated.timeMs = timeMs
        updated.weightKg = weightKg
        updated.impedanceOhm = impedanceOhm
        updated.fatPercent = finalFat
        updated.leanKg = finalLean
        updated.waterKg = finalWater
        updated.bmrKcal = finalBmr
        updated.note = finalNote
        updated.rev = old.rev + 1

        measurements[idx] = updated
        measurements.sort { $0.timeMs < $1.timeMs }
        saveLocked()
        return updated
    }

    public func deleteMeasurement(id: UUID) {
        lock.lock()
        defer { lock.unlock() }
        measurements.removeAll { $0.id == id }
        saveLocked()
    }

    public func restoreMeasurement(_ m: Measurement) {
        lock.lock()
        defer { lock.unlock() }
        if !measurements.contains(where: { $0.id == m.id }) {
            measurements.append(m)
            measurements.sort { $0.timeMs < $1.timeMs }
            saveLocked()
        }
    }

    @discardableResult
    public func importMeasurements(_ rows: [Measurement]) -> Int {
        lock.lock()
        defer { lock.unlock() }
        var added = 0
        for row in rows {
            let duplicate = measurements.contains { existing in
                existing.timeMs == row.timeMs && abs(existing.weightKg - row.weightKg) < 0.005
            }
            if !duplicate {
                var item = row
                item.rev = 1
                item.healthSyncedRev = 0
                measurements.append(item)
                added += 1
            }
        }
        if added > 0 {
            measurements.sort { $0.timeMs < $1.timeMs }
            saveLocked()
        }
        return added
    }

    @discardableResult
    public func recalculateAll() -> Int {
        lock.lock()
        defer { lock.unlock() }
        var count = 0
        for i in measurements.indices {
            guard let imp = measurements[i].impedanceOhm else { continue }
            let comp = BodyComposition.estimate(
                weightKg: measurements[i].weightKg,
                impedanceOhm: imp,
                profile: settings.profile
            )
            measurements[i].fatPercent = comp?.fatPercent
            measurements[i].leanKg = comp?.leanMassKg
            measurements[i].waterKg = comp?.waterKg
            measurements[i].bmrKcal = comp?.bmrKcal
            measurements[i].rev += 1
            count += 1
        }
        if count > 0 {
            saveLocked()
        }
        return count
    }

    public func markSynced(idsAndRevs: [(UUID, Int64)]) {
        lock.lock()
        defer { lock.unlock() }
        let lookup = Dictionary(uniqueKeysWithValues: idsAndRevs)
        var changed = false
        for i in measurements.indices {
            if let syncedRev = lookup[measurements[i].id], measurements[i].rev == syncedRev {
                measurements[i].healthSyncedRev = syncedRev
                changed = true
            }
        }
        if changed { saveLocked() }
    }

    public func markAllUnsynced() {
        lock.lock()
        defer { lock.unlock() }
        for i in measurements.indices {
            measurements[i].healthSyncedRev = 0
            measurements[i].rev += 1
        }
        saveLocked()
    }

    public func clearAllMeasurements() {
        lock.lock()
        defer { lock.unlock() }
        measurements.removeAll()
        saveLocked()
    }

    public func updateSettings(_ transform: (inout AppSettings) -> Void) {
        lock.lock()
        defer { lock.unlock() }
        transform(&self.settings)
        saveLocked()
    }

    public func updateProfile(_ newProfile: BodyProfile) {
        updateSettings {
            $0.sex = newProfile.sex
            $0.ageYears = newProfile.ageYears
            $0.heightCm = newProfile.heightCm
            $0.isAthlete = newProfile.isAthlete
        }
    }

    public func updateGoalWeight(_ goalKg: Double?) {
        updateSettings { $0.goalWeightKg = goalKg }
    }

    public func updateUnitSystem(_ unit: UnitSystem) {
        updateSettings { $0.unitSystem = unit }
    }

    public func loadDemoHistory() {
        lock.lock()
        defer { lock.unlock() }
        self.measurements = Self.seedMeasurements(profile: settings.profile)
        saveLocked()
    }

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
