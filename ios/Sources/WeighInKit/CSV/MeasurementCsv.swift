import Foundation

/// CSV export and vendor-agnostic CSV import matching the Android WeighIn layout.
public enum MeasurementCsv {
    public static let header = "time,weight_kg,impedance_ohm,body_fat_pct,lean_kg,water_kg,bmr_kcal,source,note"

    public struct Parsed: Equatable, Sendable {
        public let rows: [Measurement]
        public let skipped: Int
        public let problem: String?

        public init(rows: [Measurement], skipped: Int, problem: String? = nil) {
            self.rows = rows
            self.skipped = skipped
            self.problem = problem
        }
    }

    public static func export(_ list: [Measurement], timeZone: TimeZone = .current) -> String {
        let iso = ISO8601DateFormatter()
        iso.timeZone = timeZone
        iso.formatOptions = [.withInternetDateTime]

        var out = header + "\n"
        for m in list {
            let t = iso.string(from: m.date)
            let w = num(m.weightKg, decimals: 3)
            let imp = m.impedanceOhm.map { String($0) } ?? ""
            let fat = m.fatPercent.map { num($0, decimals: 2) } ?? ""
            let lean = m.leanKg.map { num($0, decimals: 3) } ?? ""
            let water = m.waterKg.map { num($0, decimals: 3) } ?? ""
            let bmr = m.bmrKcal.map { num($0, decimals: 0) } ?? ""
            let note = quote(m.note ?? "")
            out += "\(t),\(w),\(imp),\(fat),\(lean),\(water),\(bmr),\(m.source),\(note)\n"
        }
        return out
    }

    public static func parse(_ text: String, defaultUnits: UnitSystem, timeZone: TimeZone = .current) -> Parsed {
        let stripped: String
        if text.hasPrefix("\u{FEFF}") {
            stripped = String(text.dropFirst())
        } else {
            stripped = text
        }
        let normalized = stripped
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        let header = normalized.split(separator: "\n", omittingEmptySubsequences: true)
            .first { !$0.allSatisfy(\.isWhitespace) } ?? ""
        let candidates: [Character] = [",", ";", "\t"]
        let delimiter = candidates.max { a, b in
            header.filter { $0 == a }.count < header.filter { $0 == b }.count
        } ?? ","
        let lines = splitRows(normalized, delimiter: delimiter)
            .filter { row in row.contains { !$0.allSatisfy(\.isWhitespace) } }

        guard lines.count >= 2 else {
            return Parsed(rows: [], skipped: 0, problem: "The file has no rows.")
        }

        let headerCols = lines[0].map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }

        func col(_ words: String...) -> Int? {
            headerCols.firstIndex { h in words.contains { h.contains($0) } }
        }

        let timeCol = col("time", "date")
        let weightCol = headerCols.firstIndex { h in
            h.contains("weight") && !["target", "goal", "free", "lean"].contains { h.contains($0) }
        } ?? col("kg", "lb")

        guard let tCol = timeCol, let wCol = weightCol else {
            return Parsed(rows: [], skipped: 0, problem: "Could not find a date and a weight column in the header.")
        }

        // Not the fat-free mass, and not the fat of only a part of the body.
        let fatCol = headerCols.firstIndex { h in
            h.contains("fat") && !["free", "visceral", "subcutaneous", "mass"].contains { h.contains($0) }
        }
        let impCol = col("imped", "resist")
        let leanCol = col("lean", "ffm", "fat free", "fat-free", "fat_free")
        let waterCol = headerCols.firstIndex { $0.contains("water") && $0.contains("kg") }
        let bmrCol = col("bmr", "kcal")
        let noteCol = col("note", "remark", "comment")

        let wh = headerCols[wCol]
        let weightUnits: UnitSystem
        if wh.range(of: #"\b(lb|lbs|pound|pounds)\b"#, options: .regularExpression) != nil
            || wh.hasSuffix("lb")
            || wh.hasSuffix("lbs")
        {
            weightUnits = .imperial
        } else if wh.contains("kg") {
            weightUnits = .metric
        } else {
            weightUnits = defaultUnits
        }

        let times = TimeParser(timeZone: timeZone)
        var rows: [Measurement] = []
        var skipped = 0

        for line in lines.dropFirst() {
            func cell(_ idx: Int?) -> String? {
                guard let i = idx, i < line.count else { return nil }
                let trimmed = line[i].trimmingCharacters(in: .whitespacesAndNewlines)
                return trimmed.isEmpty ? nil : trimmed
            }

            guard let timeStr = cell(tCol),
                  let timeMs = times.parse(timeStr),
                  let weightStr = cell(wCol),
                  let rawWeight = parseNumber(weightStr)
            else {
                skipped += 1
                continue
            }

            let weightKg = Units.fromDisplay(value: rawWeight, system: weightUnits)
            guard weightKg >= 2.0 && weightKg <= 400.0 else {
                skipped += 1
                continue
            }

            let imp: Int? = cell(impCol).flatMap(parseNumber).flatMap { (1.0...3000.0).contains($0) ? Int($0.rounded()) : nil }
            let fat: Double? = cell(fatCol).flatMap(parseNumber).flatMap { ($0 >= 2.0 && $0 <= 70.0) ? $0 : nil }
            let lean: Double? = cell(leanCol).flatMap(parseNumber).map { v in
                if let lc = leanCol, weightUnits == .imperial && !headerCols[lc].contains("kg") {
                    return v / Units.lbPerKg
                }
                return v
            }
            let water: Double? = cell(waterCol).flatMap(parseNumber)
            let bmr: Double? = cell(bmrCol).flatMap(parseNumber)
            let note = cell(noteCol)

            rows.append(Measurement(
                timeMs: timeMs,
                weightKg: weightKg,
                impedanceOhm: imp,
                fatPercent: fat,
                leanKg: lean,
                waterKg: water,
                bmrKcal: bmr,
                source: MeasurementSource.imported,
                note: note
            ))
        }

        rows.sort { $0.timeMs < $1.timeMs }
        return Parsed(rows: rows, skipped: skipped, problem: nil)
    }

    public static func parseTime(_ text: String, timeZone: TimeZone = .current) -> Int64? {
        TimeParser(timeZone: timeZone).parse(text)
    }

    /// Reads dates in many notations. Making a formatter is slow, so one is kept per notation, and the notation that fitted
    /// the last row is tried first.
    private final class TimeParser {
        private static let patterns = [
            "yyyy-MM-dd HH:mm:ss",
            "yyyy-MM-dd HH:mm",
            "yyyy-MM-dd'T'HH:mm:ss",
            "yyyy-MM-dd'T'HH:mm",
            "yyyy/MM/dd HH:mm:ss",
            "yyyy/MM/dd HH:mm",
            "M/d/yyyy h:mm:ss a",
            "M/d/yyyy h:mm a",
            "M/d/yyyy H:mm:ss",
            "M/d/yyyy H:mm",
            "dd.MM.yyyy HH:mm:ss",
            "dd.MM.yyyy HH:mm",
        ]
        private static let dateOnlyPatterns = [
            "yyyy-MM-dd",
            "yyyy/MM/dd",
            "M/d/yyyy",
            "dd.MM.yyyy",
        ]

        private let calendar: Calendar
        private var attempts: [(String) -> Date?] = []
        private var last = 0

        init(timeZone: TimeZone) {
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = timeZone
            self.calendar = calendar

            for options: ISO8601DateFormatter.Options in [[.withInternetDateTime], [.withInternetDateTime, .withFractionalSeconds]] {
                let iso = ISO8601DateFormatter()
                iso.formatOptions = options
                attempts.append { iso.date(from: $0) }
            }
            func formatter(_ pattern: String) -> DateFormatter {
                let df = DateFormatter()
                df.locale = Locale(identifier: "en_US_POSIX")
                df.timeZone = timeZone
                df.dateFormat = pattern
                return df
            }
            for pattern in Self.patterns {
                let df = formatter(pattern)
                attempts.append { df.date(from: $0) }
            }
            for pattern in Self.dateOnlyPatterns {
                let df = formatter(pattern)
                // Without a time it counts as the morning.
                attempts.append { df.date(from: $0).flatMap { calendar.date(bySettingHour: 8, minute: 0, second: 0, of: $0) } }
            }
        }

        func parse(_ text: String) -> Int64? {
            let s = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !s.isEmpty else { return nil }
            if s.allSatisfy({ $0.isASCII && $0.isNumber }) && (10...13).contains(s.count), let n = Int64(s) {
                return s.count >= 13 ? n : n * 1000
            }
            for i in [last] + attempts.indices.filter({ $0 != last }) {
                // A year with two digits would be read as one from the time of the Romans.
                guard let date = attempts[i](s), calendar.component(.year, from: date) >= 1900 else { continue }
                last = i
                return Int64((date.timeIntervalSince1970 * 1000.0).rounded())
            }
            return nil
        }
    }

    private static func parseNumber(_ text: String) -> Double? {
        let filtered = text.filter { $0.isNumber || $0 == "." || $0 == "," || $0 == "-" }
        guard !filtered.isEmpty else { return nil }
        return Double(filtered.replacingOccurrences(of: ",", with: "."))
    }

    private static func num(_ value: Double, decimals: Int) -> String {
        String(format: "%.\(decimals)f", locale: Locale(identifier: "en_US_POSIX"), value)
    }

    private static func quote(_ text: String) -> String {
        if text.contains(",") || text.contains("\"") || text.contains("\n") || text.contains("\r") {
            return "\"" + text.replacingOccurrences(of: "\"", with: "\"\"") + "\""
        }
        return text
    }

    /// Splits the text into rows of cells. A line break inside quotes belongs to the cell. Quotes only count when they
    /// open the cell, so that a lone inch mark in a note does not swallow the rows after it.
    private static func splitRows(_ text: String, delimiter: Character) -> [[String]] {
        var rows: [[String]] = []
        var row: [String] = []
        var cell = ""
        var inQuotes = false
        var chars = text.makeIterator()
        var next = chars.next()
        while let ch = next {
            next = chars.next()
            if ch == "\"" && (inQuotes || cell.allSatisfy(\.isWhitespace)) {
                if inQuotes && next == "\"" {
                    cell.append(ch)
                    next = chars.next()
                } else {
                    inQuotes.toggle()
                }
            } else if ch == delimiter && !inQuotes {
                row.append(cell)
                cell = ""
            } else if ch == "\n" && !inQuotes {
                row.append(cell)
                rows.append(row)
                row = []
                cell = ""
            } else {
                cell.append(ch)
            }
        }
        row.append(cell)
        rows.append(row)
        return rows
    }
}
