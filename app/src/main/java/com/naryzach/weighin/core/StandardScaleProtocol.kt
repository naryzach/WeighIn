package com.naryzach.weighin.core

import java.util.UUID

/**
 * Bluetooth SIG standard Weight Scale Service (WSS, 0x181D) and Body Composition Service (BCS, 0x181B).
 * Implemented by:
 * - Beurer (BF700, BF710, BF800, BF105, etc.)
 * - Sanitas (SBF70)
 * - Omron Bluetooth smart scales
 * - A&D Medical (UC-352BLE)
 * - Medisana
 * - Taylor
 * - Generic Bluetooth SIG compliant scales
 */
object StandardScaleProtocol {
    val SERVICE_WSS: UUID = UUID.fromString("0000181d-0000-1000-8000-00805f9b34fb")
    val CHAR_WEIGHT_MEASUREMENT: UUID = UUID.fromString("00002a9d-0000-1000-8000-00805f9b34fb")

    val SERVICE_BCS: UUID = UUID.fromString("0000181b-0000-1000-8000-00805f9b34fb")
    val CHAR_BODY_COMPOSITION: UUID = UUID.fromString("00002a9c-0000-1000-8000-00805f9b34fb")

    /**
     * Parses standard Bluetooth SIG Weight Measurement (0x2A9D) characteristic.
     * Byte 0: Flags (bit 0: 0=SI kg, 1=Imperial lb)
     * Bytes 1-2: Weight uint16 little-endian (resolution 0.005 kg or 0.01 lb)
     */
    fun parseWeight(bytes: ByteArray): ScaleReading.Weight? {
        if (bytes.size < 3) return null
        val flags = bytes[0].toInt() and 0xFF
        val isImperial = (flags and 0x01) != 0
        val raw = (bytes[1].toInt() and 0xFF) or ((bytes[2].toInt() and 0xFF) shl 8)

        val kg = if (isImperial) {
            (raw * 0.01) / Units.LB_PER_KG
        } else {
            raw * 0.005
        }
        if (kg < 2.0 || kg > 400.0) return null
        return ScaleReading.Weight(kg, stable = true)
    }

    /**
     * Parses standard Bluetooth SIG Body Composition Measurement (0x2A9C) characteristic.
     * Flags determine presence of optional fields:
     * - bit 9: Impedance present
     */
    fun parseBodyComposition(bytes: ByteArray): ScaleReading? {
        if (bytes.size < 4) return null
        val flags = (bytes[0].toInt() and 0xFF) or ((bytes[1].toInt() and 0xFF) shl 8)
        val hasImpedance = (flags and (1 shl 9)) != 0

        if (hasImpedance) {
            // Find impedance offset based on preceding flag bits
            var offset = 4 // after flags (2) + fat percent (2)
            if ((flags and (1 shl 1)) != 0) offset += 7 // timestamp
            if ((flags and (1 shl 2)) != 0) offset += 1 // user ID
            if ((flags and (1 shl 3)) != 0) offset += 2 // basal metabolism
            if ((flags and (1 shl 4)) != 0) offset += 2 // muscle percent
            if ((flags and (1 shl 5)) != 0) offset += 2 // muscle mass
            if ((flags and (1 shl 6)) != 0) offset += 2 // fat free mass
            if ((flags and (1 shl 7)) != 0) offset += 2 // soft lean mass
            if ((flags and (1 shl 8)) != 0) offset += 2 // body water mass

            if (bytes.size >= offset + 2) {
                val rawOhm = (bytes[offset].toInt() and 0xFF) or ((bytes[offset + 1].toInt() and 0xFF) shl 8)
                val ohm = (rawOhm * 0.1).toInt() // resolution 0.1 ohm in standard
                if (ohm in 100..2000) return ScaleReading.Impedance(ohm)
            }
        }
        return null
    }

    fun parse(bytes: ByteArray): List<ScaleReading> {
        val out = mutableListOf<ScaleReading>()
        parseWeight(bytes)?.let { out.add(it) }
        parseBodyComposition(bytes)?.let { out.add(it) }
        return out
    }
}
