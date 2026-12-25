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
        let lines = normalized
            .split(separator: "\n", omittingEmptySubsequences: false)
            .map(String.init)
            .filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

        guard lines.count >= 2 else {
            return Parsed(rows: [], skipped: 0, problem: "The file has no rows.")
        }

        let candidates: [Character] = [",", ";", "\t"]
        let delimiter = candidates.max { a, b in
            lines[0].filter { $0 == a }.count < lines[0].filter { $0 == b }.count
        } ?? ","

        let headerCols = splitLine(lines[0], delimiter: delimiter)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }

        func col(_ words: String...) -> Int? {
            headerCols.firstIndex { h in words.contains { h.contains($0) } }
        }

        let timeCol = col("time", "date")
        let weightCol = headerCols.firstIndex {
            $0.contains("weight") && !$0.contains("target") && !$0.contains("goal")
        } ?? col("kg", "lb")

        guard let tCol = timeCol, let wCol = weightCol else {
            return Parsed(rows: [], skipped: 0, problem: "Could not find a date and a weight column in the header.")
        }

        let fatCol: Int? = col("fat").flatMap { idx in
            headerCols[idx].contains("free") ? nil : idx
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

        var rows: [Measurement] = []
        var skipped = 0

        for line in lines.dropFirst() {
            let cells = splitLine(line, delimiter: delimiter)
            func cell(_ idx: Int?) -> String? {
                guard let i = idx, i >= 0, i < cells.count else { return nil }
                let trimmed = cells[i].trimmingCharacters(in: .whitespacesAndNewlines)
                return trimmed.isEmpty ? nil : trimmed
            }

            guard let timeStr = cell(tCol),
                  let timeMs = parseTime(timeStr, timeZone: timeZone),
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

            let imp: Int? = cell(impCol).flatMap(parseNumber).map(Int.init).flatMap { $0 > 0 ? $0 : nil }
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

    private static let localFormatPatterns: [String] = [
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
        "MM/dd/yyyy HH:mm:ss",
        "MM/dd/yyyy HH:mm",
        "dd.MM.yyyy HH:mm:ss",
        "dd.MM.yyyy HH:mm",
    ]

    private static let dateOnlyPatterns: [String] = [
        "yyyy-MM-dd",
        "yyyy/MM/dd",
        "M/d/yyyy",
        "MM/dd/yyyy",
        "dd.MM.yyyy",
    ]

    public static func parseTime(_ text: String, timeZone: TimeZone = .current) -> Int64? {
        let s = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { return nil }

        if s.allSatisfy({ $0.isASCII && $0.isNumber }) && (10...13).contains(s.count), let n = Int64(s) {
            return s.count >= 13 ? n : n * 1000
        }

        // ISO-8601 with fractional seconds and/or timezone offset
        let isoFrac = ISO8601DateFormatter()
        isoFrac.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = isoFrac.date(from: s) {
            return Int64((d.timeIntervalSince1970 * 1000.0).rounded())
        }

        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime]
        if let d = iso.date(from: s) {
            return Int64((d.timeIntervalSince1970 * 1000.0).rounded())
        }

        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        df.timeZone = timeZone

        for pattern in localFormatPatterns {
            df.dateFormat = pattern
            if let d = df.date(from: s) {
                return Int64((d.timeIntervalSince1970 * 1000.0).rounded())
            }
        }

        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = timeZone
        for pattern in dateOnlyPatterns {
            df.dateFormat = pattern
            if let d = df.date(from: s) {
                // Date-only row: default to 08:00 local morning
                var comps = cal.dateComponents([.year, .month, .day], from: d)
                comps.hour = 8
                comps.minute = 0
                comps.second = 0
                if let morning = cal.date(from: comps) {
                    return Int64((morning.timeIntervalSince1970 * 1000.0).rounded())
                }
            }
        }

        return nil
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

    private static func splitLine(_ line: String, delimiter: Character) -> [String] {
        var out: [String] = []
        var cur = ""
        var inQuotes = false
        let chars = Array(line)
        var i = 0
        while i < chars.count {
            let ch = chars[i]
            if inQuotes && ch == "\"" && i + 1 < chars.count && chars[i + 1] == "\"" {
                cur.append("\"")
                i += 2
                continue
            } else if ch == "\"" {
                inQuotes.toggle()
            } else if ch == delimiter && !inQuotes {
                out.append(cur)
                cur = ""
            } else {
                cur.append(ch)
            }
            i += 1
        }
        out.append(cur)
        return out
    }
}
