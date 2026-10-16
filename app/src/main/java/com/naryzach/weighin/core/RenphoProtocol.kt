package com.naryzach.weighin.core

import java.util.UUID

/**
 * Protocol for Shenzhen Yolanda / Renpho smart scales (e.g. Renpho Elis 1, Elis Pro, ES-CS20M, ES-26M,
 * QN-Scale, and Yolanda OEM models).
 */
object RenphoProtocol {
    val SERVICE_FFE0: UUID = UUID.fromString("0000ffe0-0000-1000-8000-00805f9b34fb")
    val NOTIFY_FFE1: UUID = UUID.fromString("0000ffe1-0000-1000-8000-00805f9b34fb")
    val WRITE_FFE2: UUID = UUID.fromString("0000ffe2-0000-1000-8000-00805f9b34fb")

    val SERVICE_FAF0: UUID = UUID.fromString("0000faf0-0000-1000-8000-00805f9b34fb")
    val NOTIFY_FAF1: UUID = UUID.fromString("0000faf1-0000-1000-8000-00805f9b34fb")
    val WRITE_FAF2: UUID = UUID.fromString("0000faf2-0000-1000-8000-00805f9b34fb")

    /** Decodes incoming notifications from Renpho/Yolanda scales into ScaleReadings. */
    fun parse(bytes: ByteArray, units: UnitSystem = UnitSystem.METRIC): List<ScaleReading> {
        if (bytes.size < 4) return emptyList()

        // 1. Check for Fitdays/Vitafit frame (used by some Renpho OEM scales)
        if (bytes[0] == 0x5A.toByte()) {
            val f = VitafitProtocol.parse(bytes)
            if (f is VitafitProtocol.Frame.Weight) return listOf(ScaleReading.Weight(f.kg, f.stable))
            if (f is VitafitProtocol.Frame.Impedance) return listOf(ScaleReading.Impedance(f.ohm))
        }

        // 2. Standard Yolanda QN-Scale format (0x0D measuring, 0x0F stabilized, 0x0A, or 0x02)
        val header = bytes[0].toInt() and 0xFF
        val out = mutableListOf<ScaleReading>()

        when (header) {
            0x0D, 0x0F, 0x0A -> {
                if (bytes.size >= 5) {
                    val status = if (bytes.size >= 3) bytes[2].toInt() and 0xFF else 0
                    val stable = header == 0x0F || (status and 0x01 != 0) || (status == 0x02) || (status == 0x03)
                    val rawWeight = ((bytes[3].toInt() and 0xFF) shl 8) or (bytes[4].toInt() and 0xFF)
                    if (rawWeight in 200..30000) {
                        val kg = rawWeight / 100.0
                        out += ScaleReading.Weight(kg, stable)

                        if (bytes.size >= 7 && stable) {
                            val rawImp = ((bytes[5].toInt() and 0xFF) shl 8) or (bytes[6].toInt() and 0xFF)
                            if (rawImp in 100..2000) {
                                out += ScaleReading.Impedance(rawImp)
                            }
                        }
                    }
                }
            }
            0x02, 0x10 -> {
                if (bytes.size >= 5) {
                    val rawWeight = ((bytes[1].toInt() and 0xFF) shl 8) or (bytes[2].toInt() and 0xFF)
                    val status = bytes[3].toInt() and 0xFF
                    val stable = (status and 0x01) != 0 || header == 0x02
                    if (rawWeight in 200..30000) {
                        val kg = rawWeight / 100.0
                        out += ScaleReading.Weight(kg, stable)

                        if (bytes.size >= 6 && stable) {
                            val rawImp = ((bytes[4].toInt() and 0xFF) shl 8) or (bytes[5].toInt() and 0xFF)
                            if (rawImp in 100..2000) {
                                out += ScaleReading.Impedance(rawImp)
                            }
                        }
                    }
                }
            }
        }
        return out
    }

    /** Hello/init sequence for Renpho scales: unit setting command. */
    fun hello(units: UnitSystem): List<ByteArray> {
        val unitByte = if (units == UnitSystem.METRIC) 0x01.toByte() else 0x02.toByte()
        return listOf(
            byteArrayOf(0x02, 0x01, unitByte),
            VitafitProtocol.command(VitafitProtocol.TYPE_UNIT, byteArrayOf(VitafitProtocol.unitByte(units))),
        )
    }

    /** Renpho acknowledgment for stable weight. */
    fun ackWeight(): ByteArray = byteArrayOf(0x0D.toByte(), 0x01.toByte(), 0x01.toByte())

    /** Parses passive BLE advertisement payload broadcast by certain Renpho/Yolanda scales. */
    fun parseAdvertisement(data: ByteArray): ScaleReading? {
        if (data.size < 5) return null
        val status = data[2].toInt() and 0xFF
        val stable = (status and 0x01) != 0 || (status and 0x02) != 0
        val rawWeight = ((data[3].toInt() and 0xFF) shl 8) or (data[4].toInt() and 0xFF)
        if (rawWeight !in 200..30000) return null
        val kg = rawWeight / 100.0
        val ohm = if (data.size >= 7 && stable) {
            val imp = ((data[5].toInt() and 0xFF) shl 8) or (data[6].toInt() and 0xFF)
            imp.takeIf { it in 100..2000 }
        } else null

        return if (stable) ScaleReading.Complete(kg, ohm) else ScaleReading.Weight(kg, false)
    }
}
