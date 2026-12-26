package com.naryzach.weighin.core

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class XiaomiScaleProtocolTest {

    // Mi Body Composition Scale 2: unit (kg), status (steady 0x20, impedance 0x02), date and time,
    // 480 ohm (0x01E0), 80.00 kg in steps of 5 g (16000 = 0x3E80)
    private fun scale2(unit: Int = 0x02, status: Int = 0x22, weight: Int = 16_000, ohm: Int = 480) = byteArrayOf(
        unit.toByte(), status.toByte(),
        0xEA.toByte(), 0x07, 0x0A, 0x0E, 0x1E, 0x00, 0x00,
        ohm.toByte(), (ohm shr 8).toByte(),
        weight.toByte(), (weight shr 8).toByte(),
    )

    // Mi Smart Scale: status, weight, date and time
    private fun scale1(status: Int = 0x22, weight: Int = 16_000) =
        byteArrayOf(status.toByte(), weight.toByte(), (weight shr 8).toByte(), 0xEA.toByte(), 0x07, 0x0A, 0x0E, 0x1E, 0x00, 0x00)

    private fun from2(bytes: ByteArray) = mapOf(XiaomiScaleProtocol.SERVICE_MI_SCALE_2 to bytes)
    private fun from1(bytes: ByteArray) = mapOf(XiaomiScaleProtocol.SERVICE_MI_SCALE_1 to bytes)

    @Test fun `mi body composition scale 2 set to kilograms gives the whole weight`() {
        assertEquals(ScaleReading.Complete(80.0, 480), XiaomiScaleProtocol.parse(scale2()))
        assertEquals(ScaleReading.Complete(80.0, 480), ScaleDrivers.parseAdvertisement(from2(scale2()), null))
    }

    @Test fun `mi body composition scale 2 set to pounds`() {
        val c = XiaomiScaleProtocol.parse(scale2(unit = 0x03, weight = 17_637)) as ScaleReading.Complete
        assertEquals(80.0, c.kg, 0.01)
    }

    @Test fun `a weight that still moves is not a result`() {
        assertEquals(ScaleReading.Weight(80.0, stable = false), XiaomiScaleProtocol.parse(scale2(status = 0x00)))
        assertEquals(ScaleReading.Weight(80.0, stable = false), XiaomiScaleProtocol.parse(scale1(status = 0x02), isScale2 = false))
    }

    @Test fun `the steady weight waits for the impedance`() {
        assertEquals(ScaleReading.Weight(80.0, stable = true), XiaomiScaleProtocol.parse(scale2(status = 0x20)))
        assertEquals(ScaleReading.Weight(80.0, stable = true), XiaomiScaleProtocol.parse(scale2(ohm = 0xFFFE)))
    }

    @Test fun `what is repeated after stepping off does not count`() {
        assertNull(XiaomiScaleProtocol.parse(scale2(status = 0xA2)))
        assertNull(XiaomiScaleProtocol.parse(scale1(status = 0xA2), isScale2 = false))
    }

    @Test fun `mi smart scale gives the weight alone`() {
        assertEquals(ScaleReading.Complete(80.0, null), ScaleDrivers.parseAdvertisement(from1(scale1()), null))
        val c = XiaomiScaleProtocol.parse(scale1(status = 0x23, weight = 17_637), isScale2 = false) as ScaleReading.Complete
        assertEquals(80.0, c.kg, 0.01)
    }

    @Test fun `other sizes and silly weights are left alone`() {
        for (size in 0..20) {
            if (size != 13) assertNull(XiaomiScaleProtocol.parse(ByteArray(size) { 0x22 }))
            if (size != 10) assertNull(XiaomiScaleProtocol.parse(ByteArray(size) { 0x22 }, isScale2 = false))
        }
        assertNull(XiaomiScaleProtocol.parse(scale2(weight = 0)))
        assertNull(XiaomiScaleProtocol.parse(scale2(weight = 65_000)))
    }

    @Test fun `a whole weigh-in is read from broadcasts alone`() {
        val reader = BroadcastReader()
        val machine = WeighInMachine()
        val seen = mutableListOf<WeighInMachine.Effect>()
        // Every one is repeated, as the scale does.
        for (bytes in listOf(scale2(status = 0x00, weight = 9_000), scale2(status = 0x00), scale2(status = 0x20, ohm = 0), scale2(), scale2(status = 0xA2))) {
            repeat(3) { n ->
                val step = reader.take(from2(bytes.copyOf()))
                assertTrue("It must not connect", step != BroadcastReader.Step.Connect)
                if (n > 0) assertEquals(BroadcastReader.Step.Ignore, step)
                if (step is BroadcastReader.Step.Read) seen += machine.onReading(step.reading, 0, XiaomiScaleDriver)
            }
        }
        assertEquals(
            listOf(
                WeighInMachine.Effect.Live(45.0, false),
                WeighInMachine.Effect.Live(80.0, false),
                WeighInMachine.Effect.Live(80.0, true), WeighInMachine.Effect.Measuring(80.0),
                WeighInMachine.Effect.Live(80.0, true), WeighInMachine.Effect.Done(WeighInResult(80.0, 480)),
            ),
            seen,
        )
    }

    @Test fun `without impedance the weight is kept after a while`() {
        val machine = WeighInMachine()
        machine.onReading(XiaomiScaleProtocol.parse(scale2(status = 0x20, ohm = 0))!!, 1_000, XiaomiScaleDriver)
        assertEquals(listOf(WeighInMachine.Effect.Done(WeighInResult(80.0, null))), machine.onTick(17_000))
    }

    @Test fun `scales that do not broadcast are connected to`() {
        assertEquals(BroadcastReader.Step.Connect, BroadcastReader().take(emptyMap()))
        assertEquals(BroadcastReader.Step.Connect, BroadcastReader().take(from1(byteArrayOf(0x02, 0x22, 0x3E))))
        assertEquals(BroadcastReader.Step.Connect, BroadcastReader().take(mapOf(RenphoProtocol.SERVICE_FFE0 to ByteArray(13) { 0x11 })))
    }

    @Test fun `brand detection recognizes Xiaomi and Mi Scale names`() {
        assertEquals("Xiaomi Mi Scale", ScaleDrivers.detectBrand("MI SCALE2", emptyList()))
        assertEquals("Xiaomi Mi Scale", ScaleDrivers.detectBrand("MIBFS", emptyList()))
        assertEquals("Xiaomi Mi Scale", ScaleDrivers.detectBrand("Xiaomi Scale", emptyList()))
    }
}
