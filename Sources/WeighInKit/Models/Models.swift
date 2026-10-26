import Foundation

public enum Sex: String, Codable, CaseIterable, Sendable {
    case male = "Male"
    case female = "Female"
}

public struct BodyProfile: Codable, Equatable, Sendable {
    public var sex: Sex
    public var ageYears: Int
    public var heightCm: Double

    public init(sex: Sex = .male, ageYears: Int = 30, heightCm: Double = 178.0) {
        self.sex = sex
        self.ageYears = ageYears
        self.heightCm = heightCm
    }
}

public enum UnitSystem: String, Codable, CaseIterable, Sendable {
    case imperial = "Imperial"
    case metric = "Metric"

    public static var localeDefault: UnitSystem {
        let region = Locale.current.region?.identifier ?? "US"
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
        String(format: "%.\(decimals)f", toDisplay(kg: kg, system: system))
    }

    public static func weight(kg: Double, system: UnitSystem, decimals: Int = 1) -> String {
        "\(weightNumber(kg: kg, system: system, decimals: decimals)) \(weightUnit(system: system))"
    }

    public static func delta(kg: Double, system: UnitSystem, decimals: Int = 1) -> String {
        let v = toDisplay(kg: kg, system: system)
        let formatted = String(format: "%.\(decimals)f", abs(v))
        let isZero = (Double(formatted) ?? 0.0) == 0.0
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

        // Sun SS et al., Am J Clin Nutr 2003;77:331 (NHANES III BIA equations)
        let ffm: Double = isMale
            ? -10.68 + 0.65 * h2r + 0.26 * weightKg + 0.02 * r
            : -9.53 + 0.69 * h2r + 0.17 * weightKg + 0.02 * r

        let tbwLitres: Double = isMale
            ? 1.20 + 0.45 * h2r + 0.18 * weightKg
            : 3.75 + 0.45 * h2r + 0.11 * weightKg

        let fatPct = (1.0 - ffm / weightKg) * 100.0
        guard fatPct >= 2.0 && fatPct <= 60.0 && ffm > 0 && tbwLitres > 0 else { return nil }

        let waterKg = tbwLitres * 0.99513 // litres to kg at body temperature

        return BodyComp(
            fatPercent: fatPct,
            fatMassKg: weightKg - ffm,
            leanMassKg: ffm,
            waterKg: waterKg,
            waterPercent: (waterKg / weightKg) * 100.0,
            bmrKcal: 370.0 + 21.6 * ffm // Katch-McArdle formula
        )
    }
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

    public init(
        id: UUID = UUID(),
        timeMs: Int64 = Int64(Date().timeIntervalSince1970 * 1000),
        weightKg: Double,
        impedanceOhm: Int? = nil,
        fatPercent: Double? = nil,
        leanKg: Double? = nil,
        waterKg: Double? = nil,
        bmrKcal: Double? = nil,
        source: String = "scale",
        note: String? = nil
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
    }

    public var date: Date {
        Date(timeIntervalSince1970: Double(timeMs) / 1000.0)
    }

    public var fatMassKg: Double? {
        guard let fat = fatPercent else { return nil }
        return weightKg * fat / 100.0
    }

    public var waterPercent: Double? {
        guard let water = waterKg else { return nil }
        return (water / weightKg) * 100.0
    }
}
