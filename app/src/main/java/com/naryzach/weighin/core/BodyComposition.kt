package com.naryzach.weighin.core

enum class Sex { MALE, FEMALE }

/** What the equations need to know about the person on the scale. */
data class BodyProfile(val sex: Sex, val ageYears: Int, val heightCm: Double)

data class BodyComp(
    val fatPercent: Double,
    val fatMassKg: Double,
    val leanMassKg: Double,
    val waterKg: Double,
    val waterPercent: Double,
    val bmrKcal: Double,
)

/**
 * Body composition from weight and whole-body impedance, using published prediction equations rather than the
 * vendor's secret ones:
 *
 *  - fat-free mass and total body water: Sun SS et al., Am J Clin Nutr 2003;77:331 (BIA equations built on NHANES III)
 *  - basal metabolic rate: Katch-McArdle, 370 + 21.6 x fat-free mass
 *
 * Every consumer scale is only a rough guide here (the SEE of the fat-free mass equation is 3-4 kg), and impedance
 * moves with hydration, food and exercise, so the absolute numbers will not match the vendor app. They are
 * consistent from day to day, which is what a trend needs. Weigh at similar times and conditions.
 */
object BodyComposition {
    /** Whole-body impedance outside this range is a bad contact (dry feet, one foot), not a person. */
    val VALID_OHMS = 150..1500

    fun bmi(weightKg: Double, heightCm: Double): Double? =
        if (weightKg > 0 && heightCm > 0) weightKg / ((heightCm / 100.0) * (heightCm / 100.0)) else null

    fun estimate(weightKg: Double, impedanceOhm: Int?, p: BodyProfile): BodyComp? {
        if (impedanceOhm == null || impedanceOhm !in VALID_OHMS) return null
        if (weightKg <= 0 || p.heightCm < 100 || p.heightCm > 250 || p.ageYears < 8) return null
        val r = impedanceOhm.toDouble()
        val h2r = p.heightCm * p.heightCm / r
        val male = p.sex == Sex.MALE
        val ffm = if (male) -10.68 + 0.65 * h2r + 0.26 * weightKg + 0.02 * r
        else -9.53 + 0.69 * h2r + 0.17 * weightKg + 0.02 * r
        val tbwLitres = if (male) 1.20 + 0.45 * h2r + 0.18 * weightKg else 3.75 + 0.45 * h2r + 0.11 * weightKg
        val fatPct = (1.0 - ffm / weightKg) * 100.0
        // an equation that lands outside human range means the inputs were off; show nothing rather than nonsense
        if (fatPct !in 2.0..60.0 || ffm <= 0 || tbwLitres <= 0) return null
        val water = tbwLitres * 0.99513 // litres to kg at body temperature
        return BodyComp(
            fatPercent = fatPct,
            fatMassKg = weightKg - ffm,
            leanMassKg = ffm,
            waterKg = water,
            waterPercent = water / weightKg * 100.0,
            bmrKcal = 370.0 + 21.6 * ffm,
        )
    }
}
