import SwiftUI
#if canImport(WeighInKit)
import WeighInKit
#endif

public extension Color {
    init(hex: UInt32, alpha: Double = 1.0) {
        let r = Double((hex >> 16) & 0xFF) / 255.0
        let g = Double((hex >> 8) & 0xFF) / 255.0
        let b = Double(hex & 0xFF) / 255.0
        self.init(.sRGB, red: r, green: g, blue: b, opacity: alpha)
    }
}

public struct ExtraColors: Sendable {
    public let good: Color
    public let warn: Color
    public let trend: Color
    public let dots: Color
    public let goal: Color
}

public struct WeighInPalette: Sendable {
    public let primary: Color
    public let onPrimary: Color
    public let primaryContainer: Color
    public let onPrimaryContainer: Color
    public let secondary: Color
    public let onSecondary: Color
    public let secondaryContainer: Color
    public let onSecondaryContainer: Color
    public let tertiary: Color
    public let onTertiary: Color
    public let tertiaryContainer: Color
    public let onTertiaryContainer: Color
    public let background: Color
    public let onBackground: Color
    public let surface: Color
    public let onSurface: Color
    public let surfaceVariant: Color
    public let onSurfaceVariant: Color
    public let surfaceContainerLowest: Color
    public let surfaceContainerLow: Color
    public let surfaceContainer: Color
    public let surfaceContainerHigh: Color
    public let surfaceContainerHighest: Color
    public let outline: Color
    public let outlineVariant: Color
    public let error: Color
    public let errorContainer: Color
    public let onErrorContainer: Color
    public let inverseSurface: Color
    public let inverseOnSurface: Color
    public let extra: ExtraColors

    public static let light = WeighInPalette(
        primary: Color(hex: 0x00796B),
        onPrimary: .white,
        primaryContainer: Color(hex: 0xC8EFE8),
        onPrimaryContainer: Color(hex: 0x00201C),
        secondary: Color(hex: 0x3F6B8F),
        onSecondary: .white,
        secondaryContainer: Color(hex: 0xD3E6F6),
        onSecondaryContainer: Color(hex: 0x0B2538),
        tertiary: Color(hex: 0xC2570C),
        onTertiary: .white,
        tertiaryContainer: Color(hex: 0xFFE0CC),
        onTertiaryContainer: Color(hex: 0x3A1700),
        background: Color(hex: 0xF4F8F7),
        onBackground: Color(hex: 0x121C1A),
        surface: Color(hex: 0xF4F8F7),
        onSurface: Color(hex: 0x121C1A),
        surfaceVariant: Color(hex: 0xDDE8E5),
        onSurfaceVariant: Color(hex: 0x45524F),
        surfaceContainerLowest: .white,
        surfaceContainerLow: Color(hex: 0xF9FCFB),
        surfaceContainer: Color(hex: 0xEBF2F0),
        surfaceContainerHigh: Color(hex: 0xE4ECEA),
        surfaceContainerHighest: Color(hex: 0xDDE6E3),
        outline: Color(hex: 0x86948F),
        outlineVariant: Color(hex: 0xCFDBD7),
        error: Color(hex: 0xBA1A1A),
        errorContainer: Color(hex: 0xFFDAD6),
        onErrorContainer: Color(hex: 0x410002),
        inverseSurface: Color(hex: 0x24312F),
        inverseOnSurface: Color(hex: 0xEBF2F0),
        extra: ExtraColors(
            good: Color(hex: 0x2E9E5B),
            warn: Color(hex: 0xD97706),
            trend: Color(hex: 0x00796B),
            dots: Color(hex: 0x7A8B99),
            goal: Color(hex: 0xC2570C)
        )
    )

    public static let dark = WeighInPalette(
        primary: Color(hex: 0x58D6C4),
        onPrimary: Color(hex: 0x00382F),
        primaryContainer: Color(hex: 0x005046),
        onPrimaryContainer: Color(hex: 0xC8EFE8),
        secondary: Color(hex: 0x9CC7EA),
        onSecondary: Color(hex: 0x0B2538),
        secondaryContainer: Color(hex: 0x254A68),
        onSecondaryContainer: Color(hex: 0xD3E6F6),
        tertiary: Color(hex: 0xFFA566),
        onTertiary: Color(hex: 0x3A1700),
        tertiaryContainer: Color(hex: 0x7A3500),
        onTertiaryContainer: Color(hex: 0xFFE0CC),
        background: Color(hex: 0x0B1211),
        onBackground: Color(hex: 0xE2EBE8),
        surface: Color(hex: 0x0B1211),
        onSurface: Color(hex: 0xE2EBE8),
        surfaceVariant: Color(hex: 0x1D2A27),
        onSurfaceVariant: Color(hex: 0xA9BAB5),
        surfaceContainerLowest: Color(hex: 0x070D0C),
        surfaceContainerLow: Color(hex: 0x0F1716),
        surfaceContainer: Color(hex: 0x131D1B),
        surfaceContainerHigh: Color(hex: 0x192523),
        surfaceContainerHighest: Color(hex: 0x20302D),
        outline: Color(hex: 0x6E807B),
        outlineVariant: Color(hex: 0x273733),
        error: Color(hex: 0xFFB4AB),
        errorContainer: Color(hex: 0x93000A),
        onErrorContainer: Color(hex: 0xFFDAD6),
        inverseSurface: Color(hex: 0xE2EBE8),
        inverseOnSurface: Color(hex: 0x121C1A),
        extra: ExtraColors(
            good: Color(hex: 0x55C987),
            warn: Color(hex: 0xF2A33C),
            trend: Color(hex: 0x58D6C4),
            dots: Color(hex: 0x8DA19B),
            goal: Color(hex: 0xFFA566)
        )
    )

    public static func palette(for colorScheme: ColorScheme) -> WeighInPalette {
        colorScheme == .dark ? .dark : .light
    }
}

private struct WeighInPaletteKey: EnvironmentKey {
    static let defaultValue: WeighInPalette = .light
}

public extension EnvironmentValues {
    var weighInPalette: WeighInPalette {
        get { self[WeighInPaletteKey.self] }
        set { self[WeighInPaletteKey.self] = newValue }
    }
}

public extension ThemeMode {
    var preferredColorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }
}

public struct WeighInTheme<Content: View>: View {
    @Environment(\.colorScheme) private var systemScheme
    let mode: ThemeMode
    @ViewBuilder let content: () -> Content

    public init(mode: ThemeMode, @ViewBuilder content: @escaping () -> Content) {
        self.mode = mode
        self.content = content
    }

    private var effectiveScheme: ColorScheme {
        mode.preferredColorScheme ?? systemScheme
    }

    private var palette: WeighInPalette {
        WeighInPalette.palette(for: effectiveScheme)
    }

    public var body: some View {
        content()
            .environment(\.weighInPalette, palette)
            .tint(palette.primary)
            .preferredColorScheme(mode.preferredColorScheme)
    }
}

// MARK: - Reusable Cards & Tiles

public struct SectionCard<Content: View>: View {
    @Environment(\.weighInPalette) private var palette
    let title: String?
    @ViewBuilder let content: () -> Content

    public init(title: String? = nil, @ViewBuilder content: @escaping () -> Content) {
        self.title = title
        self.content = content
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let title {
                Text(title)
                    .font(.headline)
                    .fontWeight(.semibold)
                    .foregroundColor(palette.onSurface)
            }
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(palette.surfaceContainerLow)
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(palette.outlineVariant.opacity(0.6), lineWidth: 0.75)
        )
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

public struct StatTile: View {
    @Environment(\.weighInPalette) private var palette
    let label: String
    let value: String
    let hint: String?

    public init(label: String, value: String, hint: String? = nil) {
        self.label = label
        self.value = value
        self.hint = hint
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.caption)
                .fontWeight(.medium)
                .foregroundColor(palette.onSurfaceVariant)
            Text(value)
                .font(.title3)
                .fontWeight(.semibold)
                .foregroundColor(palette.onSurface)
                .minimumScaleFactor(0.75)
                .lineLimit(1)
            if let hint {
                Text(hint)
                    .font(.caption2)
                    .foregroundColor(palette.onSurfaceVariant)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - Formatting Helpers

public enum WeighInFormatters {
    private static let dateFmt: DateFormatter = {
        let df = DateFormatter()
        df.dateStyle = .medium
        df.timeStyle = .none
        return df
    }()

    private static let timeFmt: DateFormatter = {
        let df = DateFormatter()
        df.dateStyle = .none
        df.timeStyle = .short
        return df
    }()

    private static let dayFmt: DateFormatter = {
        let df = DateFormatter()
        df.dateFormat = "EEE, MMM d"
        return df
    }()

    private static let monthFmt: DateFormatter = {
        let df = DateFormatter()
        df.dateFormat = "MMMM yyyy"
        return df
    }()

    private static let shortFmt: DateFormatter = {
        let df = DateFormatter()
        df.dateFormat = "MMM d"
        return df
    }()

    private static let shortYearFmt: DateFormatter = {
        let df = DateFormatter()
        df.dateFormat = "MMM d, yy"
        return df
    }()

    public static func date(from ms: Int64) -> Date {
        Date(timeIntervalSince1970: Double(ms) / 1000.0)
    }

    public static func formatDate(_ ms: Int64) -> String {
        dateFmt.string(from: date(from: ms))
    }

    public static func formatTime(_ ms: Int64) -> String {
        timeFmt.string(from: date(from: ms))
    }

    public static func formatDay(_ ms: Int64) -> String {
        dayFmt.string(from: date(from: ms))
    }

    public static func formatMonth(_ ms: Int64) -> String {
        monthFmt.string(from: date(from: ms))
    }

    public static func formatShort(_ ms: Int64, withYear: Bool = false) -> String {
        (withYear ? shortYearFmt : shortFmt).string(from: date(from: ms))
    }

    public static func relativeTime(_ ms: Int64, nowMs: Int64 = Int64(Date().timeIntervalSince1970 * 1000)) -> String {
        let minutes = (nowMs - ms) / 60_000
        let d = date(from: ms)
        let now = date(from: nowMs)
        let cal = Calendar.current
        if minutes < 1 { return "just now" }
        if minutes < 60 { return "\(minutes) min ago" }
        if cal.isDate(d, inSameDayAs: now) { return "\(minutes / 60) h ago" }
        if let yesterday = cal.date(byAdding: .day, value: -1, to: now), cal.isDate(d, inSameDayAs: yesterday) {
            return "yesterday"
        }
        if minutes < 60 * 24 * 7 { return "\(minutes / (60 * 24)) days ago" }
        let sameYear = cal.component(.year, from: d) == cal.component(.year, from: now)
        return formatShort(ms, withYear: !sameYear)
    }

    public static func parseDecimal(_ text: String) -> Double? {
        Double(text.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: ",", with: "."))
    }
}
