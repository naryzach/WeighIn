package com.naryzach.weighin.core

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class RenphoProtocolTest {

    @Test fun `live weight frame parses correctly`() {
        // Yolanda QN frame 0x0D, len 10, status 0x00 (live), weight 75.50 kg (7550 = 0x1D7E)
        val packet = byteArrayOf(0x0D, 10, 0x00, 0x1D, 0x7E.toByte(), 0, 0, 0, 0, 0)
        val readings = RenphoProtocol.parse(packet)
        assertEquals(1, readings.size)
        val r = readings[0] as ScaleReading.Weight
        assertEquals(75.50, r.kg, 1e-6)
        assertFalse(r.stable)
    }

    @Test fun `stabilized weight and impedance frame parses correctly`() {
        // Yolanda QN frame 0x0F (stabilized), weight 82.35 kg (8235 = 0x202B), impedance 450 ohm (0x01C2)
        val packet = byteArrayOf(0x0F, 10, 0x01, 0x20, 0x2B, 0x01, 0xC2.toByte(), 0, 0, 0)
        val readings = RenphoProtocol.parse(packet)
        assertEquals(2, readings.size)
        val w = readings[0] as ScaleReading.Weight
        assertEquals(82.35, w.kg, 1e-6)
        assertTrue(w.stable)
        val imp = readings[1] as ScaleReading.Impedance
        assertEquals(450, imp.ohm)
    }

    @Test fun `fitdays style frame in renpho parses seamlessly`() {
        // Vitafit/Fitdays style frame: 85.00 kg stable
        val frame = VitafitProtocol.fromHex("5a 0a 26 10 02 00 00 21 21 34 0a aa")
        val readings = RenphoProtocol.parse(frame)
        assertEquals(1, readings.size)
        val w = readings[0] as ScaleReading.Weight
        assertEquals(85.00, w.kg, 1e-6)
        assertTrue(w.stable)
    }

    @Test fun `passive advertisement packet parses correctly`() {
        // Advertisement broadcast payload: status 0x01 (stable), weight 78.40 kg (7840 = 0x1EA0), impedance 420 ohm (0x01A4)
        val adv = byteArrayOf(0, 0, 0x01, 0x1E, 0xA0.toByte(), 0x01, 0xA4.toByte())
        val r = RenphoProtocol.parseAdvertisement(adv)
        assertNotNull(r)
        assertTrue(r is ScaleReading.Complete)
        val c = r as ScaleReading.Complete
        assertEquals(78.40, c.kg, 1e-6)
        assertEquals(420, c.ohm)
    }

    @Test fun `brand detection recognizes Renpho and Yolanda names`() {
        assertEquals("Renpho Smart Scale", ScaleDrivers.detectBrand("RENPHO", emptyList()))
        assertEquals("Renpho Smart Scale", ScaleDrivers.detectBrand("ES-260M", emptyList()))
        assertEquals("Renpho Smart Scale", ScaleDrivers.detectBrand("QN-Scale", emptyList()))
        assertEquals("Renpho Smart Scale", ScaleDrivers.detectBrand("Elis 1", emptyList()))
    }
}
