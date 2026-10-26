import Foundation

public struct Sample: Equatable, Sendable {
    public let timeMs: Int64
    public let value: Double

    public init(timeMs: Int64, value: Double) {
        self.timeMs = timeMs
        self.value = value
    }
}

public enum Trend {
    private static let dayMs: Double = 86_400_000.0

    /// Smooths weight fluctuations using locally weighted linear regression (Gaussian kernel smoothing with ridge regularization).
    public static func smooth(samples: [Sample], sigmaDays: Double = 3.5, lambdaReg: Double = 0.5) -> [Double] {
        guard !samples.isEmpty else { return [] }
        if samples.count == 1 { return [samples[0].value] }

        let n = samples.count
        var out = [Double]()
        out.reserveCapacity(n)
        let cutoffMs = Int64(3.5 * sigmaDays * dayMs)

        for i in 0..<n {
            let ti = samples[i].timeMs
            let baseV = samples[i].value
            var wSum = 0.0
            var wxSum = 0.0
            var wySum = 0.0
            var wxxSum = 0.0
            var wxySum = 0.0

            for j in 0..<n {
                let dtMs = samples[j].timeMs - ti
                if abs(dtMs) > cutoffMs { continue }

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

    /// Interpolated value of the trend at `timeMs`.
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

    /// Change of the trend over the last `days`.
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

    /// Estimated date when the trend will reach `goal` at current pace.
    public static func goalEtaMs(currentTrend: Double, goal: Double, slopePerWeek: Double?, nowMs: Int64) -> Int64? {
        guard let slope = slopePerWeek, slope != 0.0 else { return nil }
        let remaining = goal - currentTrend
        guard remaining * slope <= 0.0 else { return nil } // moving away from goal

        let weeks = remaining / slope
        guard weeks > 0 && weeks <= 520 else { return nil }
        return nowMs + Int64(weeks * 7.0 * dayMs)
    }
}
