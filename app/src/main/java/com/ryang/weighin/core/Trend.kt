package com.ryang.weighin.core

import kotlin.math.pow

data class Sample(val timeMs: Long, val value: Double)

/**
 * Body weight jumps by a kilo or two with water and food, so single readings mislead. The trend is an exponentially
 * weighted average (the idea behind "The Hacker's Diet"): each reading pulls it a fraction of the way, scaled by the
 * time since the last one, so two readings in a day and a week-long gap both behave.
 */
object Trend {
    private const val DAY_MS = 86_400_000.0

    /** [samples] must be sorted by time. Returns one trend value per sample. */
    fun smooth(samples: List<Sample>, alphaPerDay: Double = 0.1): List<Double> {
        if (samples.isEmpty()) return emptyList()
        val out = ArrayList<Double>(samples.size)
        var t = samples[0].value
        out += t
        for (i in 1 until samples.size) {
            val days = (samples[i].timeMs - samples[i - 1].timeMs) / DAY_MS
            val a = 1.0 - (1.0 - alphaPerDay).pow(days.coerceAtLeast(0.0))
            t += a * (samples[i].value - t)
            out += t
        }
        return out
    }

    /** Value of the trend at [timeMs], interpolated; null when [timeMs] is before the first sample. */
    fun valueAt(samples: List<Sample>, trend: List<Double>, timeMs: Long): Double? {
        if (samples.isEmpty() || timeMs < samples.first().timeMs) return null
        if (timeMs >= samples.last().timeMs) return trend.last()
        val hi = samples.indexOfFirst { it.timeMs >= timeMs }
        if (hi <= 0) return trend[0]
        val a = samples[hi - 1]; val b = samples[hi]
        val f = if (b.timeMs == a.timeMs) 1.0 else (timeMs - a.timeMs).toDouble() / (b.timeMs - a.timeMs)
        return trend[hi - 1] + f * (trend[hi] - trend[hi - 1])
    }

    /**
     * Change of the trend over the last [days]. Null when there is less than about 60% of that span of history,
     * because a "30 day change" computed from 5 days of data would be a lie.
     */
    fun changeOver(samples: List<Sample>, trend: List<Double>, days: Int, nowMs: Long): Double? {
        if (samples.size < 2) return null
        val start = nowMs - (days * DAY_MS).toLong()
        val history = (nowMs - samples.first().timeMs) / DAY_MS
        if (history < days * 0.6) return null
        val from = valueAt(samples, trend, start) ?: trend.first()
        return trend.last() - from
    }

    /**
     * Pace over the last [windowDays], in units per week: the least-squares slope through the readings themselves.
     * (The trend line lags a steady change by days and starts off at the first reading, so it understates the pace
     * for a new user; a regression through the raw points does not, and averages the noise out.) Null with too
     * little data.
     */
    fun slopePerWeek(samples: List<Sample>, windowDays: Int = 28): Double? {
        if (samples.size < 3) return null
        val end = samples.last().timeMs
        val from = end - (windowDays * DAY_MS).toLong()
        val window = samples.filter { it.timeMs >= from }
        if (window.size < 3) return null
        val spanDays = (window.last().timeMs - window.first().timeMs) / DAY_MS
        if (spanDays < 5) return null
        val xs = window.map { (it.timeMs - window.first().timeMs) / DAY_MS }
        val ys = window.map { it.value }
        val mx = xs.average(); val my = ys.average()
        var num = 0.0; var den = 0.0
        for (i in xs.indices) { num += (xs[i] - mx) * (ys[i] - my); den += (xs[i] - mx) * (xs[i] - mx) }
        if (den == 0.0) return null
        return num / den * 7.0
    }

    /** When the trend reaches [goal] at the current pace; null if it is flat, going the wrong way or too far off. */
    fun goalEtaMs(currentTrend: Double, goal: Double, slopePerWeek: Double?, nowMs: Long): Long? {
        if (slopePerWeek == null || slopePerWeek == 0.0) return null
        val remaining = goal - currentTrend
        if (remaining * slopePerWeek <= 0) return null
        val weeks = remaining / slopePerWeek
        if (weeks > 520) return null
        return nowMs + (weeks * 7 * DAY_MS).toLong()
    }
}
