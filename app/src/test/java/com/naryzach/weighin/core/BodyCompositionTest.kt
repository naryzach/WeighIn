package com.naryzach.weighin.core

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class BodyCompositionTest {
    private val man = BodyProfile(Sex.MALE, 35, 180.0)
    private val woman = BodyProfile(Sex.FEMALE, 35, 165.0)

    @Test fun `typical man`() {
        // by hand: H^2/R = 64.8; FFM = -10.68 + 0.65*64.8 + 0.26*80 + 0.02*500 = 62.24 kg
        val c = BodyComposition.estimate(80.0, 500, man)!!
        assertEquals(62.24, c.leanMassKg, 0.01)
        assertEquals(22.2, c.fatPercent, 0.1)
        assertEquals(80.0 - 62.24, c.fatMassKg, 0.01)
        assertEquals(370 + 21.6 * 62.24, c.bmrKcal, 0.5)
    }

    @Test fun `typical woman`() {
        // H^2/R = 27225/560 = 48.62; FFM = -9.53 + 0.69*48.62 + 0.17*62 + 0.02*560 = 45.77 kg
        val c = BodyComposition.estimate(62.0, 560, woman)!!
        assertEquals(45.77, c.leanMassKg, 0.02)
        assertEquals(26.2, c.fatPercent, 0.2)
    }

    @Test fun `water follows Sun equation`() {
        // man 180 cm 80 kg 500 ohm: 1.20 + 0.45*64.8 + 0.18*80 = 44.76 L -> 44.54 kg -> 55.7 %
        val c = BodyComposition.estimate(80.0, 500, man)!!
        assertEquals(44.54, c.waterKg, 0.02)
        assertEquals(55.7, c.waterPercent, 0.1)
    }

    @Test fun `higher impedance at the same weight means more fat`() {
        val low = BodyComposition.estimate(80.0, 420, man)!!.fatPercent
        val high = BodyComposition.estimate(80.0, 560, man)!!.fatPercent
        assertTrue("$low vs $high", high > low)
    }

    @Test fun `no impedance or a silly one gives nothing`() {
        assertNull(BodyComposition.estimate(80.0, null, man))
        assertNull(BodyComposition.estimate(80.0, 20, man))
        assertNull(BodyComposition.estimate(80.0, 5000, man))
    }

    @Test fun `inputs that cannot be a person give nothing`() {
        assertNull(BodyComposition.estimate(0.0, 500, man))
        assertNull(BodyComposition.estimate(80.0, 500, BodyProfile(Sex.MALE, 35, 60.0)))
        assertNull(BodyComposition.estimate(80.0, 500, BodyProfile(Sex.MALE, 3, 180.0)))
        // an impedance this low on a light person would predict negative fat
        assertNull(BodyComposition.estimate(50.0, 160, man))
    }

    @Test fun `bmi`() {
        assertEquals(24.7, BodyComposition.bmi(80.0, 180.0)!!, 0.05)
        assertNull(BodyComposition.bmi(80.0, 0.0))
        assertNotNull(BodyComposition.bmi(1.0, 1.0))
    }
}
