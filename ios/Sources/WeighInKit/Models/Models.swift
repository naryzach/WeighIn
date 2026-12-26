import Foundation

public enum Sex: String, Codable, CaseIterable, Sendable {
    case male = "Male"
    case female = "Female"
}

public enum ThemeMode: String, Codable, CaseIterable, Sendable {
    case system = "System"
    case light = "Light"
    case dark = "Dark"
}

public struct BodyProfile: Codable, Equatable, Sendable {
    public var sex: Sex
    public var ageYears: Int
    public var heightCm: Double
    public var isAthlete: Bool

    public init(sex: Sex = .male, ageYears: Int = 35, heightCm: Double = 175.0, isAthlete: Bool = false) {
        self.sex = sex
        self.ageYears = ageYears
        self.heightCm = heightCm
        self.isAthlete = isAthlete
    }

    private enum CodingKeys: String, CodingKey {
        case sex, ageYears, heightCm, isAthlete
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.sex = c.value(.sex) ?? .male
        self.ageYears = c.value(.ageYears) ?? 35
        self.heightCm = c.value(.heightCm) ?? 175.0
        self.isAthlete = c.value(.isAthlete) ?? false
    }
}

public enum UnitSystem: String, Codable, CaseIterable, Sendable {
    case metric = "Metric"
    case imperial = "Imperial"

    public static var localeDefault: UnitSystem {
        let region: String
        if #available(iOS 16.0, macOS 13.0, *) {
            region = Locale.current.region?.identifier ?? "US"
        } else {
            region = Locale.current.regionCode ?? "US"
        }
        return (region == "US" || region == "LR" || region == "MM") ? .imperial : .metric
    }
}

public enum Units {
    public static let lbPerKg: Double = 2.2046226218

    public static func toDisplay(kg: Double, system: UnitSystem) -> Double {
        system == .imperial ? kg * lbPerKg : kg
    }

    public static func fromDisplay(value: Double, system: UnitSystem) -> Double {
        system == .imperial ? value / lbPerKg : value
    }

    public static func weightUnit(system: UnitSystem) -> String {
        system == .imperial ? "lb" : "kg"
    }

    public static func weightNumber(kg: Double, system: UnitSystem, decimals: Int = 1) -> String {
        String(format: "%.\(decimals)f", locale: Locale(identifier: "en_US_POSIX"), toDisplay(kg: kg, system: system))
    }

    public static func weight(kg: Double, system: UnitSystem, decimals: Int = 1) -> String {
        "\(weightNumber(kg: kg, system: system, decimals: decimals)) \(weightUnit(system: system))"
    }

    /// A signed difference such as "-0.4 kg"; a difference that rounds to zero has no sign.
    public static func delta(kg: Double, system: UnitSystem, decimals: Int = 1) -> String {
        let v = toDisplay(kg: kg, system: system)
        let formatted = String(format: "%.\(decimals)f", locale: Locale(identifier: "en_US_POSIX"), abs(v))
        let isZero = formatted.allSatisfy { $0 == "0" || $0 == "." }
        let sign = isZero ? "" : (v > 0 ? "+" : "-")
        return "\(sign)\(formatted) \(weightUnit(system: system))"
    }

    public static func feetInches(cm: Double) -> (feet: Int, inches: Int) {
        let totalInches = Int((cm / 2.54).rounded())
        return (totalInches / 12, totalInches % 12)
    }

    public static func cmFromFeetInches(feet: Int, inches: Int) -> Double {
        Double(feet * 12 + inches) * 2.54
    }

    public static func height(cm: Double, system: UnitSystem) -> String {
        if system == .imperial {
            let fi = feetInches(cm: cm)
            return "\(fi.feet)'\(fi.inches)\""
        } else {
            return "\(Int(cm.rounded())) cm"
        }
    }
}

public struct BodyComp: Codable, Equatable, Sendable {
    public var fatPercent: Double
    public var fatMassKg: Double
    public var leanMassKg: Double
    public var waterKg: Double
    public var waterPercent: Double
    public var bmrKcal: Double

    public init(
        fatPercent: Double,
        fatMassKg: Double,
        leanMassKg: Double,
        waterKg: Double,
        waterPercent: Double,
        bmrKcal: Double
    ) {
        self.fatPercent = fatPercent
        self.fatMassKg = fatMassKg
        self.leanMassKg = leanMassKg
        self.waterKg = waterKg
        self.waterPercent = waterPercent
        self.bmrKcal = bmrKcal
    }
}

/// Body composition from weight and whole-body impedance, using published prediction equations:
/// - fat-free mass and total body water: Sun SS et al., Am J Clin Nutr 2003;77:331 (NHANES III)
/// - basal metabolic rate: Katch-McArdle, 370 + 21.6 * fat-free mass
public enum BodyComposition {
    public static let validOhms: ClosedRange<Int> = 150...1500

    public static func bmi(weightKg: Double, heightCm: Double) -> Double? {
        guard weightKg > 0 && heightCm > 0 else { return nil }
        let heightM = heightCm / 100.0
        return weightKg / (heightM * heightM)
    }

    public static func estimate(weightKg: Double, impedanceOhm: Int?, profile: BodyProfile) -> BodyComp? {
        guard let impedance = impedanceOhm, validOhms.contains(impedance) else { return nil }
        guard weightKg > 0, profile.heightCm >= 100, profile.heightCm <= 250, profile.ageYears >= 8 else { return nil }

        let r = Double(impedance)
        let h2r = (profile.heightCm * profile.heightCm) / r
        let isMale = profile.sex == .male

        var ffm: Double = isMale
            ? -10.68 + 0.65 * h2r + 0.26 * weightKg + 0.02 * r
            : -9.53 + 0.69 * h2r + 0.17 * weightKg + 0.02 * r

        let tbwLiters: Double = isMale
            ? 1.20 + 0.45 * h2r + 0.18 * weightKg
            : 3.75 + 0.45 * h2r + 0.11 * weightKg

        var fatPct = (1.0 - ffm / weightKg) * 100.0
        if profile.isAthlete {
            fatPct = max(2.0, fatPct - 2.0)
            ffm = weightKg * (1.0 - fatPct / 100.0)
        }
        guard fatPct >= 2.0 && fatPct <= 60.0 && ffm > 0 && tbwLiters > 0 else { return nil }

        let waterKg = tbwLiters * 0.99513 // liters to kg at body temperature

        return BodyComp(
            fatPercent: fatPct,
            fatMassKg: weightKg - ffm,
            leanMassKg: ffm,
            waterKg: waterKg,
            waterPercent: (waterKg / weightKg) * 100.0,
            bmrKcal: 370.0 + 21.6 * ffm
        )
    }
}

public enum MeasurementSource {
    public static let scale = "scale"
    public static let manual = "manual"
    public static let imported = "import"
}

public struct Measurement: Codable, Identifiable, Equatable, Sendable {
    public var id: UUID
    public var timeMs: Int64
    public var weightKg: Double
    public var impedanceOhm: Int?
    public var fatPercent: Double?
    public var leanKg: Double?
    public var waterKg: Double?
    public var bmrKcal: Double?
    public var source: String
    public var note: String?
    public var rev: Int64
    public var healthSyncedRev: Int64

    public init(
        id: UUID = UUID(),
        timeMs: Int64 = Int64(Date().timeIntervalSince1970 * 1000),
        weightKg: Double,
        impedanceOhm: Int? = nil,
        fatPercent: Double? = nil,
        leanKg: Double? = nil,
        waterKg: Double? = nil,
        bmrKcal: Double? = nil,
        source: String = MeasurementSource.scale,
        note: String? = nil,
        rev: Int64 = 1,
        healthSyncedRev: Int64 = 0
    ) {
        self.id = id
        self.timeMs = timeMs
        self.weightKg = weightKg
        self.impedanceOhm = impedanceOhm
        self.fatPercent = fatPercent
        self.leanKg = leanKg
        self.waterKg = waterKg
        self.bmrKcal = bmrKcal
        self.source = source
        self.note = note
        self.rev = rev
        self.healthSyncedRev = healthSyncedRev
    }

    private enum CodingKeys: String, CodingKey {
        case id, timeMs, weightKg, impedanceOhm, fatPercent, leanKg, waterKg, bmrKcal, source, note, rev, healthSyncedRev
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = c.value(.id) ?? UUID()
        self.timeMs = try c.decode(Int64.self, forKey: .timeMs)
        self.weightKg = try c.decode(Double.self, forKey: .weightKg)
        self.impedanceOhm = c.value(.impedanceOhm)
        self.fatPercent = c.value(.fatPercent)
        self.leanKg = c.value(.leanKg)
        self.waterKg = c.value(.waterKg)
        self.bmrKcal = c.value(.bmrKcal)
        self.source = c.value(.source) ?? MeasurementSource.scale
        self.note = c.value(.note)
        self.rev = c.value(.rev) ?? 1
        self.healthSyncedRev = c.value(.healthSyncedRev) ?? 0
    }

    public var date: Date {
        Date(timeIntervalSince1970: Double(timeMs) / 1000.0)
    }

    public var fatMassKg: Double? {
        guard let fat = fatPercent else { return nil }
        return weightKg * fat / 100.0
    }

    public var waterPercent: Double? {
        guard let water = waterKg, weightKg > 0 else { return nil }
        return (water / weightKg) * 100.0
    }
}

public struct AppSettings: Codable, Equatable, Sendable {
    public var profileSet: Bool
    public var name: String
    public var sex: Sex
    public var ageYears: Int
    public var heightCm: Double
    public var isAthlete: Bool
    public var goalWeightKg: Double?
    public var unitSystem: UnitSystem
    public var scaleIdentifier: String?
    public var scaleName: String?
    public var healthKitEnabled: Bool
    public var healthKitExtras: Bool
    public var themeMode: ThemeMode
    public var trendsMetric: String
    public var trendsRange: String

    public init(
        profileSet: Bool = false,
        name: String = "",
        sex: Sex = .male,
        ageYears: Int = 35,
        heightCm: Double = 175.0,
        isAthlete: Bool = false,
        goalWeightKg: Double? = nil,
        unitSystem: UnitSystem = .localeDefault,
        scaleIdentifier: String? = nil,
        scaleName: String? = nil,
        healthKitEnabled: Bool = false,
        healthKitExtras: Bool = false,
        themeMode: ThemeMode = .system,
        trendsMetric: String = Metric.weight.rawValue,
        trendsRange: String = TrendRange.month.rawValue
    ) {
        self.profileSet = profileSet
        self.name = name
        self.sex = sex
        self.ageYears = ageYears
        self.heightCm = heightCm
        self.isAthlete = isAthlete
        self.goalWeightKg = goalWeightKg
        self.unitSystem = unitSystem
        self.scaleIdentifier = scaleIdentifier
        self.scaleName = scaleName
        self.healthKitEnabled = healthKitEnabled
        self.healthKitExtras = healthKitExtras
        self.themeMode = themeMode
        self.trendsMetric = trendsMetric
        self.trendsRange = trendsRange
    }

    /// A setting that is missing or not known to this version gets its usual value; the rest is kept.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let usual = AppSettings()
        self.init(
            profileSet: c.value(.profileSet) ?? usual.profileSet,
            name: c.value(.name) ?? usual.name,
            sex: c.value(.sex) ?? usual.sex,
            ageYears: c.value(.ageYears) ?? usual.ageYears,
            heightCm: c.value(.heightCm) ?? usual.heightCm,
            isAthlete: c.value(.isAthlete) ?? usual.isAthlete,
            goalWeightKg: c.value(.goalWeightKg),
            unitSystem: c.value(.unitSystem) ?? usual.unitSystem,
            scaleIdentifier: c.value(.scaleIdentifier),
            scaleName: c.value(.scaleName),
            healthKitEnabled: c.value(.healthKitEnabled) ?? usual.healthKitEnabled,
            healthKitExtras: c.value(.healthKitExtras) ?? usual.healthKitExtras,
            themeMode: c.value(.themeMode) ?? usual.themeMode,
            trendsMetric: c.value(.trendsMetric) ?? usual.trendsMetric,
            trendsRange: c.value(.trendsRange) ?? usual.trendsRange
        )
    }

    private enum CodingKeys: String, CodingKey {
        case profileSet, name, sex, ageYears, heightCm, isAthlete, goalWeightKg, unitSystem, scaleIdentifier, scaleName
        case healthKitEnabled, healthKitExtras, themeMode, trendsMetric, trendsRange
    }

    public var profile: BodyProfile {
        BodyProfile(sex: sex, ageYears: ageYears, heightCm: heightCm, isAthlete: isAthlete)
    }

    public var isScalePaired: Bool {
        scaleIdentifier != nil || scaleName != nil
    }
}
