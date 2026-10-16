package com.naryzach.weighin.core

import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * The sample frames are from a Bluetooth capture of two real VT701 weigh-ins (published by the openScale project),
 * where the scale's display read 85.00 kg and 84.95 kg.
 */
class VitafitProtocolTest {
    private fun hex(s: String) = VitafitProtocol.fromHex(s)

    @Test fun `stable weight frame reads 85 kg`() {
        val f = VitafitProtocol.parse(hex("5a 0a 26 10 02 00 00 21 21 34 0a aa")) as VitafitProtocol.Frame.Weight
        assertEquals(85.00, f.kg, 1e-9)
        assertTrue(f.stable)
    }

    @Test fun `settling frame is live but not stable`() {
        val f = VitafitProtocol.parse(hex("5a 0a 26 10 01 00 00 21 21 43 7e aa")) as VitafitProtocol.Frame.Weight
        assertEquals(85.15, f.kg, 1e-9)
        assertFalse(f.stable)
    }

    @Test fun `impedance frames of both weigh-ins`() {
        val a = VitafitProtocol.parse(hex("5a 0b 26 11 00 00 00 00 00 01 89 b4 aa")) as VitafitProtocol.Frame.Impedance
        val b = VitafitProtocol.parse(hex("5a 0b 26 11 00 00 00 00 00 01 85 b8 aa")) as VitafitProtocol.Frame.Impedance
        assertEquals(393, a.ohm)
        assertEquals(389, b.ohm)
    }

    @Test fun `bad checksum, wrong header and truncation are rejected`() {
        assertNull(VitafitProtocol.parse(hex("5a 0a 26 10 02 00 00 21 21 34 ff aa")))
        assertNull(VitafitProtocol.parse(hex("a5 0a 26 10 02 00 00 21 21 34 0a aa")))
        assertNull(VitafitProtocol.parse(ByteArray(5)))
        assertNull(VitafitProtocol.parse(hex("5a 0a 26 10 02 00 00 21 21 34 0a")))
    }

    @Test fun `unknown frame types survive as Other`() {
        val f = VitafitProtocol.scaleFrame(0x77, byteArrayOf(1, 2, 3))
        val parsed = VitafitProtocol.parse(f)
        assertTrue(parsed is VitafitProtocol.Frame.Other)
        assertEquals(0x77, (parsed as VitafitProtocol.Frame.Other).type)
    }

    @Test fun `commands match the vendor app's hello sequence`() {
        assertArrayEquals(hex("a5 05 26 33 00 10 aa"), VitafitProtocol.hello()[0])
        assertArrayEquals(hex("a5 04 26 44 66 aa"), VitafitProtocol.hello()[1])
        assertArrayEquals(hex("a5 05 26 17 01 35 aa"), VitafitProtocol.hello(UnitSystem.METRIC)[2])
        assertArrayEquals(hex("a5 05 26 17 02 36 aa"), VitafitProtocol.hello(UnitSystem.IMPERIAL)[2])
    }

    @Test fun `scaleFrame round trips through parse`() {
        val raw = 8495
        val frame = VitafitProtocol.scaleFrame(0x10, byteArrayOf(2, 0, 0, 0x21, (raw shr 8).toByte(), raw.toByte()))
        assertEquals(84.95, (VitafitProtocol.parse(frame) as VitafitProtocol.Frame.Weight).kg, 1e-9)
    }

    @Test fun `assembler puts split notifications back together`() {
        val a = VitafitProtocol.Assembler()
        val whole = hex("5a 0a 26 10 02 00 00 21 21 34 0a aa")
        assertTrue(a.feed(whole.copyOfRange(0, 5)).isEmpty())
        val out = a.feed(whole.copyOfRange(5, whole.size))
        assertEquals(1, out.size)
        assertArrayEquals(whole, out[0])
    }

    @Test fun `assembler splits glued notifications and skips noise`() {
        val a = VitafitProtocol.Assembler()
        val w = hex("5a 0a 26 10 02 00 00 21 21 34 0a aa")
        val z = hex("5a 0b 26 11 00 00 00 00 00 01 89 b4 aa")
        val out = a.feed(byteArrayOf(0x01, 0x02) + w + z)
        assertEquals(2, out.size)
        assertNotNull(VitafitProtocol.parse(out[0]))
        assertTrue(VitafitProtocol.parse(out[1]) is VitafitProtocol.Frame.Impedance)
    }

    @Test fun `assembler recovers after a corrupt frame`() {
        val a = VitafitProtocol.Assembler()
        val bad = hex("5a 0a 26 10 02 00 00 21 21 34 ff aa")
        val good = hex("5a 0b 26 11 00 00 00 00 00 01 89 b4 aa")
        val out = a.feed(bad + good)
        assertEquals(1, out.size)
        assertArrayEquals(good, out[0])
    }

    @Test fun `hex helpers`() {
        assertEquals("5a 0a", VitafitProtocol.hex(byteArrayOf(0x5a, 0x0a)))
        assertArrayEquals(byteArrayOf(0x5a, 0x0a), VitafitProtocol.fromHex(" 5a  0A "))
    }
}
