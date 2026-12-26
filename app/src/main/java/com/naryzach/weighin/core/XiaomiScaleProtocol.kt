package com.naryzach.weighin.core

import java.util.UUID

/**
 * Xiaomi Mi Smart Scale (0x181D) and Mi Body Composition Scale 2 (0x181B). They broadcast their readings, so there is
 * no need to connect to them.
 */
object XiaomiScaleProtocol {
    val SERVICE_MI_SCALE_1: UUID = UUID.fromString("0000181d-0000-1000-8000-00805f9b34fb")
    val SERVICE_MI_SCALE_2: UUID = UUID.fromString("0000181b-0000-1000-8000-00805f9b34fb")

    private const val SIZE_1 = 10
    private const val SIZE_2 = 13

    /**
     * Reads the bytes a Xiaomi scale broadcasts. Null when there is no weight in them that counts, for example the last
     * one that is still repeated after the person has stepped off.
     */
    fun parse(bytes: ByteArray, isScale2: Boolean = true): ScaleReading? =
        if (isScale2) parseScale2(bytes) else parseScale1(bytes)

    /** Whether this comes from a Xiaomi scale that only broadcasts, also when there is no weight in it that counts. */
    fun isBroadcast(serviceData: Map<UUID, ByteArray>): Boolean =
        serviceData[SERVICE_MI_SCALE_1]?.size == SIZE_1 || serviceData[SERVICE_MI_SCALE_2]?.size == SIZE_2

    /** Mi Smart Scale, 10 bytes: status, weight (2), date and time (7). */
    private fun parseScale1(bytes: ByteArray): ScaleReading? {
        if (bytes.size != SIZE_1) return null
        val status = bytes[0].toInt()
        if (status and REMOVED != 0) return null
        val kg = kilograms(number(bytes, 1), pounds = status and POUNDS != 0) ?: return null
        return if (status and STEADY != 0) ScaleReading.Complete(kg, null) else ScaleReading.Weight(kg, stable = false)
    }

    /**
     * Mi Body Composition Scale 2, 13 bytes: unit, status, date and time (7), impedance (2), weight (2).
     * The steady weight comes first, and the impedance a few seconds later.
     */
    private fun parseScale2(bytes: ByteArray): ScaleReading? {
        if (bytes.size != SIZE_2) return null
        val status = bytes[1].toInt()
        if (status and REMOVED != 0) return null
        val kg = kilograms(number(bytes, 11), pounds = bytes[0].toInt() and POUNDS != 0) ?: return null
        if (status and STEADY == 0) return ScaleReading.Weight(kg, stable = false)
        val ohm = number(bytes, 9)
        if (status and IMPEDANCE != 0 && ohm in 100..2999) return ScaleReading.Complete(kg, ohm)
        return ScaleReading.Weight(kg, stable = true)
    }

    /** The number stands for hundredths of a pound, or of half a kilogram. */
    private fun kilograms(raw: Int, pounds: Boolean): Double? {
        val kg = if (pounds) raw / 100.0 / Units.LB_PER_KG else raw / 200.0
        return kg.takeIf { it in 2.0..300.0 }
    }

    private fun number(bytes: ByteArray, at: Int): Int =
        (bytes[at].toInt() and 0xFF) or ((bytes[at + 1].toInt() and 0xFF) shl 8)

    private const val POUNDS = 0x01
    private const val IMPEDANCE = 0x02
    private const val STEADY = 0x20
    private const val REMOVED = 0x80
}
