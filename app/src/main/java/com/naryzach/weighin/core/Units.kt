package com.naryzach.weighin.core

import java.util.Locale
import kotlin.math.roundToInt

enum class UnitSystem { METRIC, IMPERIAL;

    companion object {
        /** Imperial for the few places that use it, metric elsewhere. */
        fun forLocale(locale: Locale = Locale.getDefault()): UnitSystem =
            if (locale.country in setOf("US", "LR", "MM")) IMPERIAL else METRIC
    }
}

object Units {
    const val LB_PER_KG = 2.2046226218

    fun toDisplay(kg: Double, u: UnitSystem): Double = if (u == UnitSystem.IMPERIAL) kg * LB_PER_KG else kg
    fun fromDisplay(value: Double, u: UnitSystem): Double = if (u == UnitSystem.IMPERIAL) value / LB_PER_KG else value
    fun weightUnit(u: UnitSystem) = if (u == UnitSystem.IMPERIAL) "lb" else "kg"

    /** "84.9" (no unit); use [weightUnit] beside it. */
    fun weightNumber(kg: Double, u: UnitSystem, decimals: Int = 1): String =
        String.format(Locale.US, "%.${decimals}f", toDisplay(kg, u))

    fun weight(kg: Double, u: UnitSystem, decimals: Int = 1) = "${weightNumber(kg, u, decimals)} ${weightUnit(u)}"

    /** A signed difference such as "-0.4 kg"; a difference that rounds to nothing has no sign. */
    fun delta(kg: Double, u: UnitSystem, decimals: Int = 1): String {
        val v = toDisplay(kg, u)
        val text = String.format(Locale.US, "%.${decimals}f", kotlin.math.abs(v))
        val zero = text.all { it == '0' || it == '.' }
        val sign = if (zero) "" else if (v > 0) "+" else "-"
        return "$sign$text ${weightUnit(u)}"
    }

    fun feetInches(cm: Double): Pair<Int, Int> {
        val totalIn = (cm / 2.54).roundToInt()
        return totalIn / 12 to totalIn % 12
    }

    fun cmFromFeetInches(feet: Int, inches: Int): Double = (feet * 12 + inches) * 2.54

    fun height(cm: Double, u: UnitSystem): String =
        if (u == UnitSystem.IMPERIAL) feetInches(cm).let { "${it.first}'${it.second}\"" }
        else "${cm.roundToInt()} cm"
}
