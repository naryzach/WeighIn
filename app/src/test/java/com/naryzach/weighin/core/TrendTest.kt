package com.naryzach.weighin.core

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class TrendTest {
    private val day = 86_400_000L

    private fun daily(vararg values: Double) = values.mapIndexed { i, v -> Sample(i * day, v) }

    @Test fun `flat series stays flat`() {
        val s = daily(80.0, 80.0, 80.0, 80.0)
        assertEquals(listOf(80.0, 80.0, 80.0, 80.0), Trend.smooth(s))
    }

    @Test fun `a single spike moves the trend only a little`() {
        val s = daily(80.0, 80.0, 82.0, 80.0)
        val t = Trend.smooth(s)
        assertTrue(t[2] < 81.0)
        assertTrue(t[2] > 80.0)
    }

    @Test fun `a gap pulls the trend further than a day does`() {
        val a = Trend.smooth(listOf(Sample(0, 80.0), Sample(day, 82.0)))[1]
        val b = Trend.smooth(listOf(Sample(0, 80.0), Sample(10 * day, 82.0)))[1]
        assertTrue(b > a)
    }

    @Test fun `two readings in one day count about as one`() {
        val t = Trend.smooth(listOf(Sample(0, 80.0), Sample(1000, 82.0)))
        assertEquals(81.0, t[1], 0.05)
    }

    @Test fun `trend fits through steady change without lagging`() {
        val s = (0..5).map { Sample(it * day, 185.0 - it * 1.0) }
        val t = Trend.smooth(s)
        for (i in s.indices) {
            assertEquals(s[i].value, t[i], 0.3)
        }
    }

    @Test fun `steady loss shows up as a negative slope per week`() {
        val s = (0..30).map { Sample(it * day, 90.0 - it * 0.1) } // 0.7 kg a week
        assertEquals(-0.7, Trend.slopePerWeek(s)!!, 1e-6)
    }

    @Test fun `slope needs enough data`() {
        assertNull(Trend.slopePerWeek(daily(80.0, 79.9)))
        assertNull(Trend.slopePerWeek(daily(80.0, 79.9, 79.8, 79.7))) // under five days of span
    }

    @Test fun `change over a period needs enough history`() {
        val s = daily(80.0, 79.9, 79.8, 79.7)
        val t = Trend.smooth(s)
        assertNull(Trend.changeOver(s, t, 30, 3 * day))
        assertNotNull(Trend.changeOver(s, t, 3, 3 * day))
    }

    @Test fun `change over uses the trend not the raw reading`() {
        // 0.2 kg a day for 120 days: once the trend has settled, its change equals the real change
        val s = (0..120).map { Sample(it * day, 100.0 - it * 0.2) }
        val t = Trend.smooth(s)
        val change = Trend.changeOver(s, t, 14, 120 * day)!!
        assertEquals(-2.8, change, 0.05)
    }

    @Test fun `value at interpolates`() {
        val s = listOf(Sample(0, 1.0), Sample(10 * day, 3.0))
        val t = listOf(1.0, 3.0)
        assertEquals(2.0, Trend.valueAt(s, t, 5 * day)!!, 1e-9)
        assertNull(Trend.valueAt(s, t, -1))
        assertEquals(3.0, Trend.valueAt(s, t, 99 * day)!!, 1e-9)
    }

    @Test fun `goal eta only when heading the right way`() {
        val now = 0L
        val eta = Trend.goalEtaMs(85.0, 80.0, -0.5, now)!!
        assertEquals(10 * 7 * day, eta)
        assertNull(Trend.goalEtaMs(85.0, 80.0, +0.5, now)) // going up, goal is down
        assertNull(Trend.goalEtaMs(85.0, 80.0, 0.0, now))
        assertNull(Trend.goalEtaMs(85.0, 80.0, null, now))
        assertNull(Trend.goalEtaMs(85.0, 80.0, -0.001, now)) // decades away
    }
}
