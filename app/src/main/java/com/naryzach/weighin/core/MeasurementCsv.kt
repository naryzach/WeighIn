package com.naryzach.weighin.core

import com.naryzach.weighin.data.Measurement
import com.naryzach.weighin.data.SOURCE_IMPORT
import java.time.Instant
import java.time.LocalDate
import java.time.LocalDateTime
import java.time.OffsetDateTime
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.time.format.DateTimeParseException
import java.util.Locale

/**
 * CSV in and out. Export is this app's own layout; import also reads the spreadsheets other weight apps and scale
 * vendors produce, finding columns by what their header says (date/time, weight with kg or lb in the header, body
 * fat, and so on), so moving over old history is a file pick and not a retyping job.
 */
object MeasurementCsv {
    const val HEADER = "time,weight_kg,impedance_ohm,body_fat_pct,lean_kg,water_kg,bmr_kcal,source,note"

    fun export(list: List<Measurement>, zone: ZoneId = ZoneId.systemDefault()): String = buildString {
        append(HEADER).append('\n')
        for (m in list) {
            val t = OffsetDateTime.ofInstant(Instant.ofEpochMilli(m.timeMs), zone).format(DateTimeFormatter.ISO_OFFSET_DATE_TIME)
            append(t).append(',')
            append(num(m.weightKg, 3)).append(',')
            append(m.impedanceOhm?.toString().orEmpty()).append(',')
            append(m.fatPercent?.let { num(it, 2) }.orEmpty()).append(',')
            append(m.leanKg?.let { num(it, 3) }.orEmpty()).append(',')
            append(m.waterKg?.let { num(it, 3) }.orEmpty()).append(',')
            append(m.bmrKcal?.let { num(it, 0) }.orEmpty()).append(',')
            append(m.source).append(',')
            append(quote(m.note.orEmpty())).append('\n')
        }
    }

    data class Parsed(val rows: List<Measurement>, val skipped: Int, val problem: String? = null)

    fun parse(text: String, defaultUnits: UnitSystem, zone: ZoneId = ZoneId.systemDefault()): Parsed {
        val lines = text.removePrefix("\uFEFF").lines().filter { it.isNotBlank() }
        if (lines.size < 2) return Parsed(emptyList(), 0, "The file has no rows.")
        val delimiter = listOf(',', ';', '\t').maxByOrNull { d -> lines[0].count { it == d } } ?: ','
        val header = splitLine(lines[0], delimiter).map { it.trim().lowercase(Locale.ROOT) }

        fun col(vararg words: String) = header.indexOfFirst { h -> words.any { h.contains(it) } }
        val timeCol = col("time", "date")
        val weightCol = header.indexOfFirst { it.contains("weight") && !it.contains("target") && !it.contains("goal") }
            .takeIf { it >= 0 } ?: col("kg", "lb")
        if (timeCol < 0 || weightCol < 0) return Parsed(emptyList(), 0, "Could not find a date and a weight column in the header.")
        val fatCol = col("fat").let { c -> if (c >= 0 && header[c].contains("free")) -1 else c }
        val impCol = col("imped", "resist")
        val leanCol = col("lean", "ffm", "fat free", "fat-free", "fat_free")
        val waterCol = header.indexOfFirst { it.contains("water") && it.contains("kg") }
        val bmrCol = col("bmr", "kcal")
        val noteCol = col("note", "remark", "comment")

        val wh = header[weightCol]
        val weightUnits = when {
            Regex("\\b(lb|lbs|pound|pounds)\\b").containsMatchIn(wh) || wh.endsWith("lb") || wh.endsWith("lbs") -> UnitSystem.IMPERIAL
            wh.contains("kg") -> UnitSystem.METRIC
            else -> defaultUnits
        }
        val rows = ArrayList<Measurement>()
        var skipped = 0
        for (line in lines.drop(1)) {
            val c = splitLine(line, delimiter)
            fun cell(i: Int) = if (i in c.indices) c[i].trim().takeIf { it.isNotEmpty() } else null
            val time = cell(timeCol)?.let { parseTime(it, zone) }
            val w = cell(weightCol)?.let { number(it) }?.let { Units.fromDisplay(it, weightUnits) }
            if (time == null || w == null || w < 2 || w > 400) { skipped++; continue }
            rows += Measurement(
                timeMs = time,
                weightKg = w,
                impedanceOhm = cell(impCol)?.let { number(it) }?.toInt()?.takeIf { it > 0 },
                fatPercent = cell(fatCol)?.let { number(it) }?.takeIf { it in 2.0..70.0 },
                leanKg = cell(leanCol)?.let { number(it) }?.let { v -> if (weightUnits == UnitSystem.IMPERIAL && !header[leanCol].contains("kg")) v / Units.LB_PER_KG else v },
                waterKg = cell(waterCol)?.let { number(it) },
                bmrKcal = cell(bmrCol)?.let { number(it) },
                source = SOURCE_IMPORT,
                note = cell(noteCol),
            )
        }
        return Parsed(rows.sortedBy { it.timeMs }, skipped)
    }

    private val localFormats = listOf(
        "yyyy-MM-dd HH:mm:ss", "yyyy-MM-dd HH:mm", "yyyy-MM-dd'T'HH:mm:ss", "yyyy-MM-dd'T'HH:mm",
        "yyyy/MM/dd HH:mm:ss", "yyyy/MM/dd HH:mm", "M/d/yyyy H:mm:ss", "M/d/yyyy H:mm", "M/d/yyyy h:mm a", "M/d/yyyy h:mm:ss a",
        "MM/dd/yyyy HH:mm:ss", "MM/dd/yyyy HH:mm", "dd.MM.yyyy HH:mm:ss", "dd.MM.yyyy HH:mm",
    ).map { DateTimeFormatter.ofPattern(it, Locale.US) }
    private val dateFormats = listOf("yyyy-MM-dd", "yyyy/MM/dd", "M/d/yyyy", "MM/dd/yyyy", "dd.MM.yyyy")
        .map { DateTimeFormatter.ofPattern(it, Locale.US) }

    fun parseTime(text: String, zone: ZoneId): Long? {
        val s = text.trim()
        if (s.all { it.isDigit() } && s.length in 10..13) {
            val n = s.toLong()
            return if (s.length >= 13) n else n * 1000
        }
        try { return OffsetDateTime.parse(s).toInstant().toEpochMilli() } catch (_: DateTimeParseException) {}
        try { return Instant.parse(s).toEpochMilli() } catch (_: DateTimeParseException) {}
        for (f in localFormats) {
            try { return LocalDateTime.parse(s, f).atZone(zone).toInstant().toEpochMilli() } catch (_: DateTimeParseException) {}
        }
        for (f in dateFormats) {
            // a day with no time of day: morning, when most people weigh themselves
            try { return LocalDate.parse(s, f).atTime(8, 0).atZone(zone).toInstant().toEpochMilli() } catch (_: DateTimeParseException) {}
        }
        return null
    }

    private fun number(text: String): Double? =
        text.filter { it.isDigit() || it == '.' || it == ',' || it == '-' }.replace(',', '.').toDoubleOrNull()

    private fun num(v: Double, decimals: Int) = String.format(Locale.US, "%.${decimals}f", v)

    private fun quote(s: String) = if (s.any { it == ',' || it == '"' || it == '\n' }) "\"" + s.replace("\"", "\"\"") + "\"" else s

    private fun splitLine(line: String, delimiter: Char): List<String> {
        val out = ArrayList<String>()
        val cur = StringBuilder()
        var inQuotes = false
        var i = 0
        while (i < line.length) {
            val ch = line[i]
            when {
                inQuotes && ch == '"' && i + 1 < line.length && line[i + 1] == '"' -> { cur.append('"'); i++ }
                ch == '"' -> inQuotes = !inQuotes
                ch == delimiter && !inQuotes -> { out += cur.toString(); cur.clear() }
                else -> cur.append(ch)
            }
            i++
        }
        out += cur.toString()
        return out
    }
}
