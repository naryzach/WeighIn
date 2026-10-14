package com.ryang.weighin.core

/**
 * The state machine of one weigh-in: step on, the weight settles, the phone acknowledges it, the scale measures
 * impedance, done. Pure (frames and a clock in, effects out) so it is tested without a scale.
 */
class WeighInMachine(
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

    fun onConnected(): List<Effect> = VitafitProtocol.hello().map { Effect.Send(it) }

    fun onFrame(frame: VitafitProtocol.Frame, nowMs: Long): List<Effect> {
        if (phase == Phase.DONE) return emptyList()
        return when (frame) {
            is VitafitProtocol.Frame.Weight -> onWeight(frame, nowMs)
            is VitafitProtocol.Frame.Impedance -> onImpedance(frame)
            is VitafitProtocol.Frame.Other -> emptyList()
        }
    }

    /** Call now and then; ends a weigh-in whose impedance never arrived. */
    fun onTick(nowMs: Long): List<Effect> {
        if (phase != Phase.MEASURING || nowMs - latchedAt < impedanceWaitMs) return emptyList()
        phase = Phase.DONE
        return listOf(Effect.Done(WeighInResult(latchedKg, null)))
    }

    private fun onWeight(f: VitafitProtocol.Frame.Weight, nowMs: Long): List<Effect> {
        if (phase == Phase.MEASURING) return emptyList()
        if (f.kg < MIN_KG || f.kg > MAX_KG) return emptyList()
        if (!f.stable) return listOf(Effect.Live(f.kg, false))
        phase = Phase.MEASURING
        latchedKg = f.kg
        latchedAt = nowMs
        return listOf(Effect.Live(f.kg, true), Effect.Send(VitafitProtocol.ackWeight()), Effect.Measuring(f.kg))
    }

    private fun onImpedance(f: VitafitProtocol.Frame.Impedance): List<Effect> {
        if (phase != Phase.MEASURING) return emptyList()
        phase = Phase.DONE
        val ohm = f.ohm.takeIf { it > 0 }
        return listOf(Effect.Send(VitafitProtocol.ackImpedance()), Effect.Done(WeighInResult(latchedKg, ohm)))
    }

    companion object {
        const val MIN_KG = 2.0
        const val MAX_KG = 400.0
    }
}

/** What the scale itself reported; everything else is derived from it. */
data class WeighInResult(val kg: Double, val impedanceOhm: Int?)
