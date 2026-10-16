package com.naryzach.weighin.core

import java.util.UUID

/**
 * Protocol for Xiaomi Mi Smart Scale 1 and Mi Body Composition Scale 2.
 * Xiaomi scales broadcast their readings continuously via BLE advertisements (and can also be connected via GATT).
 */
object XiaomiScaleProtocol {
    val SERVICE_MI_SCALE_1: UUID = UUID.fromString("0000181d-0000-1000-8000-00805f9b34fb")
    val SERVICE_MI_SCALE_2: UUID = UUID.fromString("0000181b-0000-1000-8000-00805f9b34fb")

    /**
     * Parses the 13-byte broadcast payload from Xiaomi scales.
     * Service 0x181B = Mi Body Composition Scale 2 (weight in 1/200 kg + impedance)
     * Service 0x181D = Mi Smart Scale 1 (weight in 1/100 kg or 1/200 kg)
     */
    fun parse(bytes: ByteArray, isScale2: Boolean = true): ScaleReading? {
        if (bytes.size < 13) return null
        val flags = bytes[0].toInt() and 0xFF
        val isLbs = (flags and 0x01) != 0
        val isCatty = (flags and 0x02) != 0
        val isStabilized = (flags and (1 shl 5)) != 0
        val isRemoved = (flags and (1 shl 7)) != 0

        val rawWeight = (bytes[11].toInt() and 0xFF) or ((bytes[12].toInt() and 0xFF) shl 8)

        val kg = when {
            isCatty -> rawWeight / 200.0 * 0.5
            isLbs -> (rawWeight / 100.0) / Units.LB_PER_KG
            isScale2 -> rawWeight / 200.0
            else -> rawWeight / 100.0
        }

        if (kg < 2.0 || kg > 300.0) return null

        val rawOhm = (bytes[9].toInt() and 0xFF) or ((bytes[10].toInt() and 0xFF) shl 8)
        val ohm = if (rawOhm in 100..2000) rawOhm else null

        return if (isStabilized || isRemoved) {
            ScaleReading.Complete(kg, ohm)
        } else {
            ScaleReading.Weight(kg, stable = false)
        }
    }
}
