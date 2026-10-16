package com.naryzach.weighin.core

/**
 * The Bluetooth LE conversation of the Vitafit "Body Fat" scale (model VT701; other Vitafit scales built on the
 * same chipset very likely talk the same way).
 *
 * GATT: service 0xFFF0, notifications on 0xFFF1, writes to 0xFFF2. Both directions use one frame layout,
 *
 *     [header][len][0x26][type][data ...][chk][0xAA]
 *
 * header 0x5A (scale to phone) or 0xA5 (phone to scale), `len` counts every byte after itself, `chk` is the XOR of
 * `len` through the last data byte. The scale only measures weight and whole-body impedance; fat, water and the rest
 * are worked out by the phone (see [BodyComposition]).
 *
 * Provenance: the frame layout and the sample frames in the tests come from the openScale project's notes on the
 * VT701 (a Bluetooth snoop of two weigh-ins checked against the scale's display). It is not documented by the maker.
 */
object VitafitProtocol {
    const val SERVICE_UUID = "0000fff0-0000-1000-8000-00805f9b34fb"
    const val NOTIFY_UUID = "0000fff1-0000-1000-8000-00805f9b34fb"
    const val WRITE_UUID = "0000fff2-0000-1000-8000-00805f9b34fb"

    private const val HEADER_SCALE = 0x5A
    private const val HEADER_PHONE = 0xA5
    private const val PRODUCT = 0x26
    private const val TRAILER = 0xAA

    const val TYPE_WEIGHT = 0x10
    const val TYPE_IMPEDANCE = 0x11
    const val TYPE_UNIT = 0x17
    private const val FLAG_STABLE = 0x02

    const val UNIT_KG: Byte = 0x01
    const val UNIT_LB: Byte = 0x02
    const val UNIT_ST: Byte = 0x03

    fun unitByte(units: UnitSystem): Byte = when (units) {
        UnitSystem.METRIC -> UNIT_KG
        UnitSystem.IMPERIAL -> UNIT_LB
    }

    sealed interface Frame {
        /** Live weight; [stable] turns true once the scale has settled on a value. */
        data class Weight(val kg: Double, val stable: Boolean, val flag: Int) : Frame

        /** Whole-body impedance in ohms, sent after the phone has acknowledged the stable weight. */
        data class Impedance(val ohm: Int) : Frame

        /** A well-formed frame of a type this app does not know. */
        data class Other(val type: Int, val data: ByteArray) : Frame
    }

    /** Phone-to-scale frame with correct length and checksum. */
    fun command(type: Int, data: ByteArray = byteArrayOf()): ByteArray = frame(HEADER_PHONE, type, data)

    /** A frame as the scale would send it; for the weigh-in simulation and the tests. */
    fun scaleFrame(type: Int, data: ByteArray): ByteArray = frame(HEADER_SCALE, type, data)

    private fun frame(header: Int, type: Int, data: ByteArray): ByteArray {
        val frame = ByteArray(data.size + 6)
        frame[0] = header.toByte()
        frame[1] = (data.size + 4).toByte()
        frame[2] = PRODUCT.toByte()
        frame[3] = type.toByte()
        data.copyInto(frame, 4)
        frame[frame.size - 2] = checksum(frame, 1, frame.size - 2).toByte()
        frame[frame.size - 1] = TRAILER.toByte()
        return frame
    }

    /** Display unit command (0x01 kg, 0x02 lb, 0x03 st). */
    fun unitCommand(units: UnitSystem): ByteArray = command(TYPE_UNIT, byteArrayOf(unitByte(units)))

    /**
     * What the vendor app sends right after connecting; none of it carries a time or user data.
     * The unit command sets the scale's physical display unit (0x01 kg, 0x02 lb).
     */
    fun hello(units: UnitSystem = UnitSystem.METRIC): List<ByteArray> = listOf(
        command(0x33, byteArrayOf(0x00)),
        command(0x44),
        unitCommand(units),
    )

    /** Acknowledges the stable weight; the scale then runs the impedance measurement. */
    fun ackWeight(): ByteArray = command(TYPE_WEIGHT, byteArrayOf(FLAG_STABLE.toByte()))

    fun ackImpedance(): ByteArray = command(TYPE_IMPEDANCE, byteArrayOf(0x00))

    /** Null when [bytes] is not exactly one valid scale frame. */
    fun parse(bytes: ByteArray): Frame? {
        if (!isValid(bytes)) return null
        val type = bytes[3].toInt() and 0xFF
        val data = bytes.copyOfRange(4, bytes.size - 2)
        return when {
            type == TYPE_WEIGHT && bytes.size >= 12 -> {
                val flag = bytes[4].toInt() and 0xFF
                val raw = ((bytes[8].toInt() and 0xFF) shl 8) or (bytes[9].toInt() and 0xFF)
                Frame.Weight(raw / 100.0, flag == FLAG_STABLE, flag)
            }
            type == TYPE_IMPEDANCE && bytes.size >= 13 -> {
                val ohm = ((bytes[9].toInt() and 0xFF) shl 8) or (bytes[10].toInt() and 0xFF)
                Frame.Impedance(ohm)
            }
            else -> Frame.Other(type, data)
        }
    }

    fun isValid(bytes: ByteArray): Boolean {
        if (bytes.size < 6) return false
        if ((bytes[0].toInt() and 0xFF) != HEADER_SCALE) return false
        if ((bytes[2].toInt() and 0xFF) != PRODUCT) return false
        if ((bytes.last().toInt() and 0xFF) != TRAILER) return false
        if ((bytes[1].toInt() and 0xFF) != bytes.size - 2) return false
        return checksum(bytes, 1, bytes.size - 2) == (bytes[bytes.size - 2].toInt() and 0xFF)
    }

    private fun checksum(frame: ByteArray, from: Int, toExclusive: Int): Int {
        var acc = 0
        for (i in from until toExclusive) acc = acc xor (frame[i].toInt() and 0xFF)
        return acc and 0xFF
    }

    /**
     * Notifications can arrive split or glued together; this puts them back into whole frames. Bytes before a
     * header are dropped, and a frame that fails its checksum is skipped one byte at a time.
     */
    class Assembler {
        private var buffer = ByteArray(0)

        fun feed(chunk: ByteArray): List<ByteArray> {
            buffer += chunk
            val out = ArrayList<ByteArray>()
            while (true) {
                val start = buffer.indexOfFirst { (it.toInt() and 0xFF) == HEADER_SCALE }
                if (start < 0) { buffer = ByteArray(0); break }
                if (start > 0) buffer = buffer.copyOfRange(start, buffer.size)
                if (buffer.size < 2) break
                val total = (buffer[1].toInt() and 0xFF) + 2
                if (total < 6 || total > 64) { buffer = buffer.copyOfRange(1, buffer.size); continue }
                if (buffer.size < total) break
                val candidate = buffer.copyOfRange(0, total)
                if (isValid(candidate)) {
                    out += candidate
                    buffer = buffer.copyOfRange(total, buffer.size)
                } else {
                    buffer = buffer.copyOfRange(1, buffer.size)
                }
            }
            return out
        }

        fun reset() { buffer = ByteArray(0) }
    }

    fun hex(bytes: ByteArray): String = bytes.joinToString(" ") { "%02x".format(it.toInt() and 0xFF) }

    fun fromHex(text: String): ByteArray =
        text.trim().split(Regex("\\s+")).filter { it.isNotEmpty() }.map { it.toInt(16).toByte() }.toByteArray()
}
