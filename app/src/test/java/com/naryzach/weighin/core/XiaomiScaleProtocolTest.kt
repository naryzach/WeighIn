package com.naryzach.weighin.core

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Test

class XiaomiScaleProtocolTest {

    @Test fun `mi body composition scale 2 advertisement payload parses correctly`() {
        // Mi Scale 2: 13 bytes.
        // Flags: bit 5 set (stabilized = 0x20).
        // Impedance: bytes 9-10: 480 ohm = 0x01E0 (low byte 0xE0, high byte 0x01)
        // Weight: bytes 11-12: 80.00 kg = 80 * 200 = 16000 = 0x3E80 (low byte 0x80, high byte 0x3E)
        val payload = byteArrayOf(
            0x20, 0x00, // flags
            0xEA.toByte(), 0x07, 0x0A, 0x0E, 0x1E, 0x00, 0x00, // timestamp
            0xE0.toByte(), 0x01, // impedance: 480 ohm
            0x80.toByte(), 0x3E, // weight: 16000 / 200 = 80.0 kg
        )

        val reading = XiaomiScaleProtocol.parse(payload, isScale2 = true)
        assertNotNull(reading)
        assertTrue(reading is ScaleReading.Complete)
        val c = reading as ScaleReading.Complete
        assertEquals(80.00, c.kg, 1e-6)
        assertEquals(480, c.ohm)
    }

    @Test fun `brand detection recognizes Xiaomi and Mi Scale names`() {
        assertEquals("Xiaomi Mi Scale", ScaleDrivers.detectBrand("MI SCALE2", emptyList()))
        assertEquals("Xiaomi Mi Scale", ScaleDrivers.detectBrand("MIBFS", emptyList()))
        assertEquals("Xiaomi Mi Scale", ScaleDrivers.detectBrand("Xiaomi Scale", emptyList()))
    }
}
