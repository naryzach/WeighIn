package com.naryzach.weighin.core

/**
 * The state machine of one weigh-in: step on, the weight settles, the phone acknowledges it, the scale measures
 * impedance, done. Pure (frames and a clock in, effects out) so it is tested without a scale.
 */
class WeighInMachine(
    private val units: UnitSystem = UnitSystem.METRIC,
    /**
     * How long to wait for the impedance after acknowledging the weight before settling for weight alone. How
     * long the scale takes is not documented (the openScale handler gives up after 6 s), and impedance scales
     * can be slow on dry feet; waiting costs nothing when it arrives sooner.
     */
    private val impedanceWaitMs: Long = 15_000,
) {
    sealed interface Effect {
        data class Send(val bytes: ByteArray) : Effect
        data class Live(val kg: Double, val stable: Boolean) : Effect

        /** The scale has settled and is now measuring impedance. */
        data class Measuring(val kg: Double) : Effect
        data class Done(val result: WeighInResult) : Effect
    }

    private enum class Phase { WEIGHING, MEASURING, DONE }

    private var phase = Phase.WEIGHING
    private var latchedKg = 0.0
    private var latchedAt = 0L

    val isDone: Boolean get() = phase == Phase.DONE

    fun onConnected(driver: ScaleDriver = VitafitScaleDriver): List<Effect> =
        driver.onConnected(units).map { Effect.Send(it) }

    fun onReading(reading: ScaleReading, nowMs: Long, driver: ScaleDriver = VitafitScaleDriver): List<Effect> {
        if (phase == Phase.DONE) return emptyList()
        return when (reading) {
            is ScaleReading.Weight -> onWeight(reading.kg, reading.stable, nowMs, driver.ackWeight())
            is ScaleReading.Impedance -> onImpedance(reading.ohm, driver.ackImpedance())
            is ScaleReading.Complete -> onComplete(reading.kg, reading.ohm)
        }
    }

    fun onFrame(frame: VitafitProtocol.Frame, nowMs: Long): List<Effect> {
        if (phase == Phase.DONE) return emptyList()
        return when (frame) {
            is VitafitProtocol.Frame.Weight -> onWeight(frame.kg, frame.stable, nowMs, VitafitProtocol.ackWeight())
            is VitafitProtocol.Frame.Impedance -> onImpedance(frame.ohm, VitafitProtocol.ackImpedance())
            is VitafitProtocol.Frame.Other -> emptyList()
        }
    }

    /** Call now and then; ends a weigh-in whose impedance never arrived. */
    fun onTick(nowMs: Long): List<Effect> {
        if (phase != Phase.MEASURING || nowMs - latchedAt < impedanceWaitMs) return emptyList()
        phase = Phase.DONE
        return listOf(Effect.Done(WeighInResult(latchedKg, null)))
    }

    private fun onWeight(kg: Double, stable: Boolean, nowMs: Long, ack: ByteArray?): List<Effect> {
        if (phase == Phase.MEASURING) return emptyList()
        if (kg < MIN_KG || kg > MAX_KG) return emptyList()
        if (!stable) return listOf(Effect.Live(kg, false))
        phase = Phase.MEASURING
        latchedKg = kg
        latchedAt = nowMs
        val effects = mutableListOf<Effect>(Effect.Live(kg, true))
        if (ack != null) effects += Effect.Send(ack)
        effects += Effect.Measuring(kg)
        return effects
    }

    private fun onImpedance(ohmRaw: Int, ack: ByteArray?): List<Effect> {
        if (phase != Phase.MEASURING) return emptyList()
        phase = Phase.DONE
        val ohm = ohmRaw.takeIf { it > 0 }
        val effects = mutableListOf<Effect>()
        if (ack != null) effects += Effect.Send(ack)
        effects += Effect.Done(WeighInResult(latchedKg, ohm))
        return effects
    }

    private fun onComplete(kg: Double, ohmRaw: Int?): List<Effect> {
        if (phase == Phase.DONE) return emptyList()
        if (kg < MIN_KG || kg > MAX_KG) return emptyList()
        phase = Phase.DONE
        latchedKg = kg
        val ohm = ohmRaw?.takeIf { it > 0 }
        return listOf(Effect.Live(kg, true), Effect.Done(WeighInResult(kg, ohm)))
    }

    companion object {
        const val MIN_KG = 2.0
        const val MAX_KG = 400.0
    }
}

/** What the scale itself reported; everything else is derived from it. */
data class WeighInResult(val kg: Double, val impedanceOhm: Int?)
