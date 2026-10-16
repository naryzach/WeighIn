package com.naryzach.weighin.core

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class StandardScaleProtocolTest {

    @Test fun `metric SI weight measurement parses correctly`() {
        // Flags: 0x00 (SI units, kg, resolution 0.005 kg). 80.00 kg = 16000 = 0x3E80
        val payload = byteArrayOf(0x00, 0x80.toByte(), 0x3E)
        val w = StandardScaleProtocol.parseWeight(payload)
        assertNotNull(w)
        assertEquals(80.00, w!!.kg, 1e-6)
        assertTrue(w.stable)
    }

    @Test fun `imperial weight measurement parses correctly`() {
        // Flags: 0x01 (Imperial units, lb, resolution 0.01 lb). 176.37 lb = 17637 = 0x44E5
        val payload = byteArrayOf(0x01, 0xE5.toByte(), 0x44)
        val w = StandardScaleProtocol.parseWeight(payload)
        assertNotNull(w)
        assertEquals(176.37 / Units.LB_PER_KG, w!!.kg, 1e-3)
        assertTrue(w.stable)
    }

    @Test fun `body composition with impedance parses correctly`() {
        // Flags: bit 9 set (has impedance = 1 shl 9 = 0x0200). Fat: 22.5% = 225 = 0x00E1. Impedance: 465.0 ohm = 4650 = 0x122A
        val payload = byteArrayOf(
            0x00, 0x02, // flags: bit 9 (impedance present)
            0xE1.toByte(), 0x00, // body fat %: 22.5
            0x2A, 0x12, // impedance: 4650 (0.1 ohm) = 465 ohm
        )
        val reading = StandardScaleProtocol.parseBodyComposition(payload)
        assertNotNull(reading)
        assertTrue(reading is ScaleReading.Impedance)
        assertEquals(465, (reading as ScaleReading.Impedance).ohm)
    }

    @Test fun `brand detection recognizes standard scale brands`() {
        assertEquals("Beurer / Sanitas Scale", ScaleDrivers.detectBrand("Beurer BF700", emptyList()))
        assertEquals("Beurer / Sanitas Scale", ScaleDrivers.detectBrand("SBF70", emptyList()))
        assertEquals("Omron Scale", ScaleDrivers.detectBrand("Omron Scale 1", emptyList()))
        assertEquals("A&D Medical Scale", ScaleDrivers.detectBrand("UC-352BLE", emptyList()))
        assertEquals("Bluetooth SIG Scale", ScaleDrivers.detectBrand("Scale", listOf(StandardScaleProtocol.SERVICE_WSS)))
    }
}
