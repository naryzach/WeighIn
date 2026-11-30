package com.naryzach.weighin.core

import com.naryzach.weighin.data.Measurement
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.time.LocalDateTime
import java.time.ZoneId

class MeasurementCsvTest {
    private val zone = ZoneId.of("America/Los_Angeles")
    private fun ms(y: Int, mo: Int, d: Int, h: Int, mi: Int) = LocalDateTime.of(y, mo, d, h, mi).atZone(zone).toInstant().toEpochMilli()

    @Test fun `export then import gives the same readings`() {
        val rows = listOf(
            Measurement(id = 1, timeMs = ms(2026, 10, 1, 7, 30), weightKg = 80.25, impedanceOhm = 480, fatPercent = 21.5, leanKg = 62.99, waterKg = 45.1, bmrKcal = 1730.0, note = "after, a run"),
            Measurement(id = 2, timeMs = ms(2026, 10, 2, 7, 45), weightKg = 79.9),
        )
        val parsed = MeasurementCsv.parse(MeasurementCsv.export(rows, zone), UnitSystem.METRIC, zone)
        assertNull(parsed.problem)
        assertEquals(2, parsed.rows.size)
        val a = parsed.rows[0]
        assertEquals(rows[0].timeMs, a.timeMs)
        assertEquals(80.25, a.weightKg, 1e-6)
        assertEquals(480, a.impedanceOhm)
        assertEquals(21.5, a.fatPercent!!, 1e-6)
        assertEquals("after, a run", a.note)
        assertNull(parsed.rows[1].fatPercent)
    }

    @Test fun `a foreign export with pounds in the header`() {
        val csv = "Date,Weight (lb),Body Fat %\n2026-09-01 07:10,180.4,22.1\n2026-09-02 07:12,179.8,\n"
        val p = MeasurementCsv.parse(csv, UnitSystem.METRIC, zone)
        assertEquals(2, p.rows.size)
        assertEquals(180.4 / Units.LB_PER_KG, p.rows[0].weightKg, 1e-6)
        assertEquals(22.1, p.rows[0].fatPercent!!, 1e-6)
        assertNull(p.rows[1].fatPercent)
    }

    @Test fun `unit-less weight header uses the default units`() {
        val csv = "time;weight\n2026-09-01 07:10;180,4\n"
        val p = MeasurementCsv.parse(csv, UnitSystem.IMPERIAL, zone)
        assertEquals(180.4 / Units.LB_PER_KG, p.rows.single().weightKg, 1e-6)
    }

    @Test fun `us style dates and date-only rows`() {
        val csv = "Date,Weight (kg)\n9/1/2026 7:10 AM,80.0\n09/02/2026,79.5\n"
        val p = MeasurementCsv.parse(csv, UnitSystem.METRIC, zone)
        assertEquals(2, p.rows.size)
        assertEquals(ms(2026, 9, 1, 7, 10), p.rows[0].timeMs)
        assertEquals(ms(2026, 9, 2, 8, 0), p.rows[1].timeMs)
    }

    @Test fun `epoch seconds and milliseconds`() {
        assertEquals(1_700_000_000_000L, MeasurementCsv.parseTime("1700000000", zone))
        assertEquals(1_700_000_000_000L, MeasurementCsv.parseTime("1700000000000", zone))
    }

    @Test fun `bad rows are skipped and counted`() {
        val csv = "date,weight_kg\n2026-09-01 07:10,80\nnot a date,80\n2026-09-03 07:10,abc\n2026-09-04 07:10,5000\n"
        val p = MeasurementCsv.parse(csv, UnitSystem.METRIC, zone)
        assertEquals(1, p.rows.size)
        assertEquals(3, p.skipped)
    }

    @Test fun `missing columns are reported`() {
        val p = MeasurementCsv.parse("foo,bar\n1,2\n", UnitSystem.METRIC, zone)
        assertNotNull(p.problem)
        assertTrue(p.rows.isEmpty())
    }

    @Test fun `byte order mark and quotes are handled`() {
        val csv = "\uFEFFdate,weight_kg,note\n2026-09-01 07:10,80,\"said \"\"hi\"\", ok\"\n"
        val p = MeasurementCsv.parse(csv, UnitSystem.METRIC, zone)
        assertEquals("said \"hi\", ok", p.rows.single().note)
    }

    @Test fun `fat free mass column is not mistaken for body fat`() {
        val csv = "date,weight_kg,fat_free_mass_kg\n2026-09-01 07:10,80,62\n"
        val p = MeasurementCsv.parse(csv, UnitSystem.METRIC, zone)
        assertNull(p.rows.single().fatPercent)
        assertEquals(62.0, p.rows.single().leanKg!!, 1e-9)
    }
}
