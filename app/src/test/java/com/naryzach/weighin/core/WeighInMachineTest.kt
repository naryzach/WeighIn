package com.naryzach.weighin.core

import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class WeighInMachineTest {
    private fun weight(kg: Double, stable: Boolean) = VitafitProtocol.Frame.Weight(kg, stable, if (stable) 2 else 1)

    private fun List<WeighInMachine.Effect>.done() = filterIsInstance<WeighInMachine.Effect.Done>().singleOrNull()?.result
    private fun List<WeighInMachine.Effect>.sent() = filterIsInstance<WeighInMachine.Effect.Send>().map { it.bytes }

    @Test fun `connecting sends the hello sequence`() {
        val sent = WeighInMachine().onConnected().sent()
        assertEquals(3, sent.size)
        assertArrayEquals(VitafitProtocol.hello()[0], sent[0])
    }

    @Test fun `connecting in imperial mode sends imperial hello sequence`() {
        val sent = WeighInMachine(units = UnitSystem.IMPERIAL).onConnected().sent()
        assertEquals(3, sent.size)
        assertArrayEquals(VitafitProtocol.hello(UnitSystem.IMPERIAL)[2], sent[2])
    }

    @Test fun `full weigh-in ends with weight and impedance`() {
        val m = WeighInMachine()
        val live = m.onFrame(weight(80.2, false), 0)
        assertEquals(WeighInMachine.Effect.Live(80.2, false), live.single())

        val settled = m.onFrame(weight(72.4, true), 1_000)
        assertArrayEquals(VitafitProtocol.ackWeight(), settled.sent().single())
        assertTrue(settled.any { it is WeighInMachine.Effect.Measuring })

        val end = m.onFrame(VitafitProtocol.Frame.Impedance(468), 2_500)
        assertArrayEquals(VitafitProtocol.ackImpedance(), end.sent().single())
        assertEquals(WeighInResult(72.4, 468), end.done())
        assertTrue(m.isDone)
    }

    @Test fun `a second stable frame does not restart or acknowledge twice`() {
        val m = WeighInMachine()
        m.onFrame(weight(72.4, true), 0)
        assertTrue(m.onFrame(weight(72.4, true), 100).isEmpty())
        assertTrue(m.onFrame(weight(99.0, false), 200).isEmpty())
    }

    @Test fun `no impedance in time gives weight only`() {
        val m = WeighInMachine(impedanceWaitMs = 6_000)
        m.onFrame(weight(72.4, true), 1_000)
        assertTrue(m.onTick(5_000).isEmpty())
        assertEquals(WeighInResult(72.4, null), m.onTick(7_100).done())
        assertTrue(m.onTick(9_000).isEmpty())
    }

    @Test fun `tick before anything stable does nothing`() {
        val m = WeighInMachine()
        m.onFrame(weight(70.0, false), 0)
        assertTrue(m.onTick(60_000).isEmpty())
        assertFalse(m.isDone)
    }

    @Test fun `zero impedance counts as none`() {
        val m = WeighInMachine()
        m.onFrame(weight(72.4, true), 0)
        assertEquals(WeighInResult(72.4, null), m.onFrame(VitafitProtocol.Frame.Impedance(0), 100).done())
    }

    @Test fun `impedance before a stable weight is ignored`() {
        val m = WeighInMachine()
        assertTrue(m.onFrame(VitafitProtocol.Frame.Impedance(400), 0).isEmpty())
    }

    @Test fun `silly weights are ignored`() {
        val m = WeighInMachine()
        assertTrue(m.onFrame(weight(0.0, true), 0).isEmpty())
        assertTrue(m.onFrame(weight(900.0, true), 0).isEmpty())
        assertFalse(m.isDone)
    }

    @Test fun `nothing happens after the end`() {
        val m = WeighInMachine()
        m.onFrame(weight(72.4, true), 0)
        m.onFrame(VitafitProtocol.Frame.Impedance(468), 100)
        assertTrue(m.onFrame(weight(60.0, true), 200).isEmpty())
    }
}
