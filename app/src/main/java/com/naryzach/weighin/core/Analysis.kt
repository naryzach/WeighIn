package com.naryzach.weighin.core

import com.naryzach.weighin.data.Measurement

/** A measurement over time together with its smoothed trend (one trend value per sample). */
data class Series(val samples: List<Sample>, val trend: List<Double>) {
    val isEmpty: Boolean get() = samples.isEmpty()
    val lastValue: Double? get() = samples.lastOrNull()?.value
    val lastTrend: Double? get() = trend.lastOrNull()

    /** The same series with every value passed through [f] (kg to lb, say). */
    fun convert(f: (Double) -> Double) = Series(samples.map { Sample(it.timeMs, f(it.value)) }, trend.map(f))

    fun between(fromMs: Long, toMs: Long): Series {
        val idx = samples.indices.filter { samples[it].timeMs in fromMs..toMs }
        return Series(idx.map { samples[it] }, idx.map { trend[it] })
    }
}

/** The thing the charts can show. */
enum class Metric(val label: String) {
    WEIGHT("Weight"), BODY_FAT("Body fat"), LEAN("Lean mass"), WATER("Water"), BMI("BMI");

    /** The value in kilograms / percent / index, before any unit conversion. */
    fun value(m: Measurement, heightCm: Double): Double? = when (this) {
        WEIGHT -> m.weightKg
        BODY_FAT -> m.fatPercent
        LEAN -> m.leanKg
        WATER -> m.waterPercent
        BMI -> BodyComposition.bmi(m.weightKg, heightCm)
    }

    val isMass: Boolean get() = this == WEIGHT || this == LEAN
}

class Analysis(val rows: List<Measurement>) {
    val latest: Measurement? get() = rows.lastOrNull()
    val previous: Measurement? get() = rows.getOrNull(rows.size - 2)

    val weight: Series by lazy { series { it.weightKg } }

    fun series(select: (Measurement) -> Double?): Series {
        val pts = rows.mapNotNull { m -> select(m)?.let { Sample(m.timeMs, it) } }
        return Series(pts, Trend.smooth(pts))
    }

    fun series(metric: Metric, heightCm: Double): Series = series { metric.value(it, heightCm) }

    companion object { val EMPTY = Analysis(emptyList()) }
}
