package com.naryzach.weighin.core

import org.junit.Assert.assertEquals
import org.junit.Test
import java.util.Locale

class UnitsTest {
    @Test fun `pounds and back`() {
        assertEquals(176.4, Units.toDisplay(80.0, UnitSystem.IMPERIAL), 0.05)
        assertEquals(80.0, Units.fromDisplay(Units.toDisplay(80.0, UnitSystem.IMPERIAL), UnitSystem.IMPERIAL), 1e-9)
        assertEquals(80.0, Units.toDisplay(80.0, UnitSystem.METRIC), 0.0)
    }

    @Test fun `formatting`() {
        assertEquals("80.0 kg", Units.weight(80.0, UnitSystem.METRIC))
        assertEquals("176.4 lb", Units.weight(80.0, UnitSystem.IMPERIAL))
        assertEquals("80.25", Units.weightNumber(80.25, UnitSystem.METRIC, 2))
    }

    @Test fun `deltas carry a sign except when they round to nothing`() {
        assertEquals("+0.4 kg", Units.delta(0.4, UnitSystem.METRIC))
        assertEquals("-0.4 kg", Units.delta(-0.4, UnitSystem.METRIC))
        assertEquals("0.0 kg", Units.delta(0.01, UnitSystem.METRIC))
        assertEquals("0.0 kg", Units.delta(-0.01, UnitSystem.METRIC))
        assertEquals("-0.9 lb", Units.delta(-0.4, UnitSystem.IMPERIAL))
    }

    @Test fun `height`() {
        assertEquals(5 to 11, Units.feetInches(180.0))
        assertEquals(182.88, Units.cmFromFeetInches(6, 0), 1e-9)
        assertEquals("5'11\"", Units.height(180.0, UnitSystem.IMPERIAL))
        assertEquals("180 cm", Units.height(180.0, UnitSystem.METRIC))
    }

    @Test fun `unit system by locale`() {
        assertEquals(UnitSystem.IMPERIAL, UnitSystem.forLocale(Locale.US))
        assertEquals(UnitSystem.METRIC, UnitSystem.forLocale(Locale.UK))
        assertEquals(UnitSystem.METRIC, UnitSystem.forLocale(Locale.GERMANY))
    }
}
