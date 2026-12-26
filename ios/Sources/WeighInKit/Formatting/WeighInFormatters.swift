import Foundation

public enum WeighInFormatters {
    private static let dateFmt = styled { $0.dateStyle = .medium }
    private static let timeFmt = styled { $0.timeStyle = .short }
    private static let dayFmt = pattern("EEE, MMM d")
    private static let dayYearFmt = pattern("EEE, MMM d, yyyy")
    private static let monthFmt = pattern("MMMM yyyy")
    private static let shortFmt = pattern("MMM d")
    private static let shortYearFmt = pattern("MMM d, yyyy")
    private static let monthYearFmt = pattern("MMM yyyy")

    private static func styled(_ change: (DateFormatter) -> Void) -> DateFormatter {
        let df = DateFormatter()
        df.dateStyle = .none
        df.timeStyle = .none
        change(df)
        return df
    }

    private static func pattern(_ format: String) -> DateFormatter {
        styled { $0.dateFormat = format }
    }

    public static func date(from ms: Int64) -> Date {
        Date(timeIntervalSince1970: Double(ms) / 1000.0)
    }

    public static func formatDate(_ ms: Int64) -> String { dateFmt.string(from: date(from: ms)) }
    public static func formatTime(_ ms: Int64) -> String { timeFmt.string(from: date(from: ms)) }
    public static func formatDay(_ ms: Int64) -> String { dayFmt.string(from: date(from: ms)) }
    public static func formatDayWithYear(_ ms: Int64) -> String { dayYearFmt.string(from: date(from: ms)) }
    public static func formatMonth(_ ms: Int64) -> String { monthFmt.string(from: date(from: ms)) }
    public static func formatMonthYear(_ ms: Int64) -> String { monthYearFmt.string(from: date(from: ms)) }

    public static func formatShort(_ ms: Int64, withYear: Bool = false) -> String {
        (withYear ? shortYearFmt : shortFmt).string(from: date(from: ms))
    }

    public static func relativeTime(_ ms: Int64, nowMs: Int64 = Int64(Date().timeIntervalSince1970 * 1000), calendar: Calendar = .current) -> String {
        let minutes = (nowMs - ms) / 60_000
        if minutes < 1 { return "just now" }
        if minutes < 60 { return "\(minutes) min ago" }
        let d = date(from: ms)
        let now = date(from: nowMs)
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: d), to: calendar.startOfDay(for: now)).day ?? 0
        if days <= 0 { return "\(minutes / 60) h ago" }
        if days == 1 { return "yesterday" }
        if days < 7 { return "\(days) days ago" }
        let sameYear = calendar.component(.year, from: d) == calendar.component(.year, from: now)
        return formatShort(ms, withYear: !sameYear)
    }

    /// Takes a decimal comma as well as a point.
    public static func parseDecimal(_ text: String) -> Double? {
        let value = Double(text.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: ",", with: "."))
        return value.flatMap { $0.isFinite ? $0 : nil }
    }

    /// "80" for 80.0 and "80.25" for 80.25: how a number is shown in a field.
    public static func plain(_ value: Double, decimals: Int) -> String {
        var out = String(format: "%.\(decimals)f", locale: Locale(identifier: "en_US_POSIX"), value)
        guard out.contains(".") else { return out }
        while out.hasSuffix("0") { out.removeLast() }
        if out.hasSuffix(".") { out.removeLast() }
        return out
    }

    /// The number of decimals the labels of an axis need so that no two of them, and no label and its line, disagree.
    public static func axisDecimals(step: Double) -> Int {
        for decimals in 0..<3 {
            let scaled = step * pow(10.0, Double(decimals))
            if abs(scaled - scaled.rounded()) < 1e-6 { return decimals }
        }
        return 3
    }
}
