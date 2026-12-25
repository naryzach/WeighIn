import Foundation

public struct WeighInPayload: Codable, Sendable {
    public var profile: BodyProfile
    public var goalWeightKg: Double?
    public var unitSystem: UnitSystem
    public var measurements: [Measurement]

    public init(
        profile: BodyProfile = BodyProfile(),
        goalWeightKg: Double? = 75.0,
        unitSystem: UnitSystem = .imperial,
        measurements: [Measurement] = []
    ) {
        self.profile = profile
        self.goalWeightKg = goalWeightKg
        self.unitSystem = unitSystem
        self.measurements = measurements
    }
}

public final class WeighInRepository: @unchecked Sendable {
    public let baseDirectory: URL
    private let dbFile: URL
    private let lock = NSLock()

    public private(set) var profile: BodyProfile = BodyProfile()
    public private(set) var goalWeightKg: Double? = 75.0
    public private(set) var unitSystem: UnitSystem = .imperial
    public private(set) var measurements: [Measurement] = []

    public init(baseDirectory: URL) {
        self.baseDirectory = baseDirectory
        self.dbFile = baseDirectory.appendingPathComponent("weigh_in.json")
        try? FileManager.default.createDirectory(at: baseDirectory, withIntermediateDirectories: true)
        load()
    }

    public static func defaultLocation() -> URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        return docs.appendingPathComponent("WeighIn", isDirectory: true)
    }

    public func load() {
        lock.lock()
        defer { lock.unlock() }

        guard let data = try? Data(contentsOf: dbFile) else {
            self.profile = BodyProfile(sex: .male, ageYears: 32, heightCm: 180.0)
            self.unitSystem = UnitSystem.localeDefault
            self.goalWeightKg = self.unitSystem == .imperial ? (170.0 / Units.lbPerKg) : 75.0
            self.measurements = Self.seedMeasurements(profile: self.profile)
            saveLocked()
            return
        }

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        if let payload = try? decoder.decode(WeighInPayload.self, from: data) {
            self.profile = payload.profile
            self.goalWeightKg = payload.goalWeightKg
            self.unitSystem = payload.unitSystem
            self.measurements = payload.measurements.isEmpty ? Self.seedMeasurements(profile: payload.profile) : payload.measurements
        } else {
            self.profile = BodyProfile()
            self.measurements = Self.seedMeasurements(profile: self.profile)
        }
    }

    public func save() {
        lock.lock()
        defer { lock.unlock() }
        saveLocked()
    }

    private func saveLocked() {
        let payload = WeighInPayload(
            profile: self.profile,
            goalWeightKg: self.goalWeightKg,
            unitSystem: self.unitSystem,
            measurements: self.measurements
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        if let data = try? encoder.encode(payload) {
            try? data.write(to: dbFile, options: .atomic)
        }
    }

    public func addMeasurement(_ measurement: Measurement) {
        lock.lock()
        defer { lock.unlock() }
        var m = measurement
        if m.fatPercent == nil, let imp = m.impedanceOhm {
            if let est = BodyComposition.estimate(weightKg: m.weightKg, impedanceOhm: imp, profile: profile) {
                m.fatPercent = est.fatPercent
                m.leanKg = est.leanMassKg
                m.waterKg = est.waterKg
                m.bmrKcal = est.bmrKcal
            }
        }
        measurements.append(m)
        measurements.sort { $0.timeMs < $1.timeMs }
        saveLocked()
    }

    public func deleteMeasurement(id: UUID) {
        lock.lock()
        defer { lock.unlock() }
        measurements.removeAll { $0.id == id }
        saveLocked()
    }

    public func updateProfile(_ newProfile: BodyProfile) {
        lock.lock()
        defer { lock.unlock() }
        self.profile = newProfile
        saveLocked()
    }

    public func updateGoalWeight(_ goalKg: Double?) {
        lock.lock()
        defer { lock.unlock() }
        self.goalWeightKg = goalKg
        saveLocked()
    }

    public func updateUnitSystem(_ unit: UnitSystem) {
        lock.lock()
        defer { lock.unlock() }
        self.unitSystem = unit
        saveLocked()
    }

    public func resetToDefaults() {
        lock.lock()
        defer { lock.unlock() }
        self.profile = BodyProfile(sex: .male, ageYears: 32, heightCm: 180.0)
        self.unitSystem = UnitSystem.localeDefault
        self.goalWeightKg = self.unitSystem == .imperial ? (170.0 / Units.lbPerKg) : 75.0
        self.measurements = Self.seedMeasurements(profile: self.profile)
        saveLocked()
    }

    // MARK: - Seed Measurements (60 Days of Realistic Progress)

    public static func seedMeasurements(profile: BodyProfile) -> [Measurement] {
        var list = [Measurement]()
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        let dayMs: Int64 = 86_400_000

        // Starting at ~84.5 kg (~186 lb) 60 days ago, trending down to ~78.2 kg (~172 lb) today
        let startWeight = 84.5
        let endWeight = 78.2
        let totalDays = 60

        for i in 0..<totalDays {
            // Natural weekly weight noise (+/- 0.6 kg fluid/food cycle)
            let progress = Double(i) / Double(totalDays)
            let base = startWeight - (startWeight - endWeight) * progress
            let noise = sin(Double(i) * 0.7) * 0.45 + cos(Double(i) * 1.3) * 0.25
            let weight = base + noise

            let time = nowMs - Int64(totalDays - i) * dayMs
            let impedance = 510 + Int(sin(Double(i)) * 25.0)

            let comp = BodyComposition.estimate(weightKg: weight, impedanceOhm: impedance, profile: profile)

            let m = Measurement(
                id: UUID(),
                timeMs: time,
                weightKg: (weight * 10).rounded() / 10.0,
                impedanceOhm: impedance,
                fatPercent: comp?.fatPercent,
                leanKg: comp?.leanMassKg,
                waterKg: comp?.waterKg,
                bmrKcal: comp?.bmrKcal,
                source: "scale"
            )
            list.append(m)
        }
        return list
    }
}
