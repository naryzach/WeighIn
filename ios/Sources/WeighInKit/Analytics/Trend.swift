import Foundation

public struct Sample: Equatable, Sendable {
    public let timeMs: Int64
    public let value: Double

    public init(timeMs: Int64, value: Double) {
        self.timeMs = timeMs
        self.value = value
    }
}

public struct Series: Equatable, Sendable {
    public let samples: [Sample]
    public let trend: [Double]

    public init(samples: [Sample], trend: [Double]) {
        self.samples = samples
        self.trend = trend
    }

    public var isEmpty: Bool { samples.isEmpty }
    public var lastValue: Double? { samples.last?.value }
    public var lastTrend: Double? { trend.last }

    /// The same series with every value passed through `transform` (e.g. kg -> lb).
    public func convert(_ transform: (Double) -> Double) -> Series {
        Series(
            samples: samples.map { Sample(timeMs: $0.timeMs, value: transform($0.value)) },
            trend: trend.map(transform)
        )
    }

    /// Filters samples and corresponding trend points strictly by calendar timestamp range.
    public func between(fromMs: Int64, toMs: Int64) -> Series {
        var outSamples: [Sample] = []
        var outTrend: [Double] = []
        for i in samples.indices {
            let t = samples[i].timeMs
            if t >= fromMs && t <= toMs {
                outSamples.append(samples[i])
                outTrend.append(trend[i])
            }
        }
        return Series(samples: outSamples, trend: outTrend)
    }
}

public enum Metric: String, Codable, CaseIterable, Sendable {
    case weight = "WEIGHT"
    case bodyFat = "BODY_FAT"
    case lean = "LEAN"
    case water = "WATER"
    case bmi = "BMI"

    public var label: String {
        switch self {
        case .weight: return "Weight"
        case .bodyFat: return "Body fat"
        case .lean: return "Lean mass"
        case .water: return "Water"
        case .bmi: return "BMI"
        }
    }

    public var isMass: Bool {
        self == .weight || self == .lean
    }

    public func value(for measurement: Measurement, heightCm: Double) -> Double? {
        switch self {
        case .weight: return measurement.weightKg
        case .bodyFat: return measurement.fatPercent
        case .lean: return measurement.leanKg
        case .water: return measurement.waterPercent
        case .bmi: return BodyComposition.bmi(weightKg: measurement.weightKg, heightCm: heightCm)
        }
    }

    public func unitLabel(system: UnitSystem) -> String {
        switch self {
        case .weight, .lean: return Units.weightUnit(system: system)
        case .bodyFat, .water: return "%"
        case .bmi: return ""
        }
    }

    public func format(value: Double, system: UnitSystem) -> String {
        switch self {
        case .weight, .lean:
            return Units.weight(kg: value, system: system)
        case .bodyFat, .water:
            return String(format: "%.1f%%", locale: Locale(identifier: "en_US_POSIX"), value)
        case .bmi:
            return String(format: "%.1f", locale: Locale(identifier: "en_US_POSIX"), value)
        }
    }

    /// A difference that rounds to zero has no sign.
    private static func signed(_ value: Double) -> String {
        let text = String(format: "%+.1f", locale: Locale(identifier: "en_US_POSIX"), value)
        return text.dropFirst() == "0.0" ? "0.0" : text
    }

    public func formatDelta(value: Double, system: UnitSystem) -> String {
        switch self {
        case .weight, .lean:
            return Units.delta(kg: value, system: system)
        case .bodyFat, .water:
            return Self.signed(value) + " pts"
        case .bmi:
            return Self.signed(value)
        }
    }
}

public enum TrendRange: String, Codable, CaseIterable, Sendable {
    case week = "WEEK"
    case month = "MONTH"
    case quarter = "QUARTER"
    case half = "HALF"
    case year = "YEAR"
    case all = "ALL"

    public var fullLabel: String {
        switch self {
        case .week: return "1 Week"
        case .month: return "1 Month"
        case .quarter: return "3 Months"
        case .half: return "6 Months"
        case .year: return "1 Year"
        case .all: return "All Time"
        }
    }

    public var days: Int? {
        switch self {
        case .week: return 7
        case .month: return 30
        case .quarter: return 90
        case .half: return 182
        case .year: return 365
        case .all: return nil
        }
    }
}

public struct Analysis: Equatable, Sendable {
    public let rows: [Measurement]
    public let weight: Series

    public init(rows: [Measurement]) {
        self.rows = rows
        let pts = rows.map { Sample(timeMs: $0.timeMs, value: $0.weightKg) }
        self.weight = Series(samples: pts, trend: Trend.smooth(samples: pts))
    }

    public static let empty = Analysis(rows: [])

    public var latest: Measurement? { rows.last }
    public var previous: Measurement? { rows.count >= 2 ? rows[rows.count - 2] : nil }

    public func series(select: (Measurement) -> Double?) -> Series {
        let pts = rows.compactMap { m -> Sample? in
            guard let v = select(m) else { return nil }
            return Sample(timeMs: m.timeMs, value: v)
        }
        return Series(samples: pts, trend: Trend.smooth(samples: pts))
    }

    /// Whether there are at least two readings with this metric, so that there is a trend to show.
    public func hasTrend(metric: Metric, heightCm: Double) -> Bool {
        rows.lazy.filter { metric.value(for: $0, heightCm: heightCm) != nil }.prefix(2).count == 2
    }

    public func series(metric: Metric, heightCm: Double) -> Series {
        if metric == .weight { return weight }
        return series { metric.value(for: $0, heightCm: heightCm) }
    }
}

public enum Trend {
    public static let dayMs: Double = 86_400_000.0
    public static let dayMsInt: Int64 = 86_400_000

    /// Smooths weight fluctuations using locally weighted linear regression (Gaussian kernel smoothing with ridge regularization).
    /// The samples have to be in the order of their time.
    public static func smooth(samples: [Sample], sigmaDays: Double = 3.5, lambdaReg: Double = 0.5) -> [Double] {
        guard !samples.isEmpty else { return [] }
        if samples.count == 1 { return [samples[0].value] }

        let n = samples.count
        var out = [Double]()
        out.reserveCapacity(n)
        let cutoffMs = Int64(3.5 * sigmaDays * dayMs)

        var first = 0
        for i in 0..<n {
            let ti = samples[i].timeMs
            let baseV = samples[i].value
            var wSum = 0.0
            var wxSum = 0.0
            var wySum = 0.0
            var wxxSum = 0.0
            var wxySum = 0.0

            while ti - samples[first].timeMs > cutoffMs { first += 1 }
            for j in first..<n {
                let dtMs = samples[j].timeMs - ti
                if dtMs > cutoffMs { break }

                let dtDays = Double(dtMs) / dayMs
                let z = dtDays / sigmaDays
                let w = exp(-0.5 * z * z)
                let dv = samples[j].value - baseV

                wSum += w
                wxSum += w * dtDays
                wySum += w * dv
                wxxSum += w * dtDays * dtDays
                wxySum += w * dtDays * dv
            }

            let denom = wSum * (wxxSum + lambdaReg) - wxSum * wxSum
            let delta: Double
            if denom < 1e-9 {
                delta = wSum > 1e-9 ? wySum / wSum : 0.0
            } else {
                delta = (wySum * (wxxSum + lambdaReg) - wxSum * wxySum) / denom
            }

            out.append(baseV + delta)
        }
        return out
    }

    /// Interpolated value of the trend at `timeMs`; nil when `timeMs` is before the first sample.
    public static func valueAt(samples: [Sample], trend: [Double], timeMs: Int64) -> Double? {
        guard !samples.isEmpty, timeMs >= samples.first!.timeMs else { return nil }
        guard timeMs < samples.last!.timeMs else { return trend.last }

        guard let hi = samples.firstIndex(where: { $0.timeMs >= timeMs }), hi > 0 else {
            return trend.first
        }

        let a = samples[hi - 1]
        let b = samples[hi]
        let f = (b.timeMs == a.timeMs) ? 1.0 : Double(timeMs - a.timeMs) / Double(b.timeMs - a.timeMs)
        return trend[hi - 1] + f * (trend[hi] - trend[hi - 1])
    }

    /// Change of the trend over the last `days`. Nil when there is less than 60% of that span of history.
    public static func changeOver(samples: [Sample], trend: [Double], days: Int, nowMs: Int64) -> Double? {
        guard samples.count >= 2 else { return nil }
        let start = nowMs - Int64(Double(days) * dayMs)
        let history = Double(nowMs - samples.first!.timeMs) / dayMs
        guard history >= Double(days) * 0.6 else { return nil }

        let from = valueAt(samples: samples, trend: trend, timeMs: start) ?? trend.first!
        return trend.last! - from
    }

    /// Weekly pace: least-squares linear slope through raw points over the past `windowDays`.
    public static func slopePerWeek(samples: [Sample], windowDays: Int = 28) -> Double? {
        guard samples.count >= 3 else { return nil }
        let end = samples.last!.timeMs
        let from = end - Int64(Double(windowDays) * dayMs)
        let window = samples.filter { $0.timeMs >= from }
        guard window.count >= 3 else { return nil }

        let spanDays = Double(window.last!.timeMs - window.first!.timeMs) / dayMs
        guard spanDays >= 5.0 else { return nil }

        let xs = window.map { Double($0.timeMs - window.first!.timeMs) / dayMs }
        let ys = window.map { $0.value }
        let mx = xs.reduce(0.0, +) / Double(xs.count)
        let my = ys.reduce(0.0, +) / Double(ys.count)

        var num = 0.0
        var den = 0.0
        for i in xs.indices {
            num += (xs[i] - mx) * (ys[i] - my)
            den += (xs[i] - mx) * (xs[i] - mx)
        }

        guard den > 0.0 else { return nil }
        return (num / den) * 7.0
    }

    /// Estimated timestamp when the trend reaches `goal` at the current pace; nil if flat, moving away, or >10 years off.
    public static func goalEtaMs(currentTrend: Double, goal: Double, slopePerWeek: Double?, nowMs: Int64) -> Int64? {
        guard let slope = slopePerWeek, slope != 0.0 else { return nil }
        let remaining = goal - currentTrend
        guard remaining * slope > 0.0 else { return nil }

        let weeks = remaining / slope
        guard weeks > 0.0 && weeks <= 520.0 else { return nil }
        return nowMs + Int64(weeks * 7.0 * dayMs)
    }
}
