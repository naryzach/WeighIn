package com.naryzach.weighin.core

import java.util.UUID

object VitafitScaleDriver : ScaleDriver {
    override val name: String = "Vitafit / Fitdays"

    val SERVICE: UUID = UUID.fromString(VitafitProtocol.SERVICE_UUID)
    val NOTIFY: UUID = UUID.fromString(VitafitProtocol.NOTIFY_UUID)
    val WRITE: UUID = UUID.fromString(VitafitProtocol.WRITE_UUID)

    override fun match(serviceUuids: Set<UUID>, charUuids: Set<UUID>): DriverEndpoints? {
        if (SERVICE in serviceUuids && NOTIFY in charUuids) {
            return DriverEndpoints(SERVICE, NOTIFY, WRITE.takeIf { it in charUuids })
        }
        return null
    }

    override fun onConnected(units: UnitSystem): List<ByteArray> = VitafitProtocol.hello(units)

    override fun parseData(bytes: ByteArray, units: UnitSystem): List<ScaleReading> {
        val frame = VitafitProtocol.parse(bytes) ?: return emptyList()
        return when (frame) {
            is VitafitProtocol.Frame.Weight -> listOf(ScaleReading.Weight(frame.kg, frame.stable))
            is VitafitProtocol.Frame.Impedance -> listOf(ScaleReading.Impedance(frame.ohm))
            is VitafitProtocol.Frame.Other -> emptyList()
        }
    }

    override fun ackWeight(): ByteArray = VitafitProtocol.ackWeight()
    override fun ackImpedance(): ByteArray = VitafitProtocol.ackImpedance()
}

object RenphoScaleDriver : ScaleDriver {
    override val name: String = "Renpho / Yolanda"

    override fun match(serviceUuids: Set<UUID>, charUuids: Set<UUID>): DriverEndpoints? {
        if (RenphoProtocol.SERVICE_FFE0 in serviceUuids && RenphoProtocol.NOTIFY_FFE1 in charUuids) {
            return DriverEndpoints(
                RenphoProtocol.SERVICE_FFE0,
                RenphoProtocol.NOTIFY_FFE1,
                RenphoProtocol.WRITE_FFE2.takeIf { it in charUuids },
            )
        }
        if (RenphoProtocol.SERVICE_FAF0 in serviceUuids && RenphoProtocol.NOTIFY_FAF1 in charUuids) {
            return DriverEndpoints(
                RenphoProtocol.SERVICE_FAF0,
                RenphoProtocol.NOTIFY_FAF1,
                RenphoProtocol.WRITE_FAF2.takeIf { it in charUuids },
            )
        }
        return null
    }

    override fun onConnected(units: UnitSystem): List<ByteArray> = RenphoProtocol.hello(units)

    override fun parseData(bytes: ByteArray, units: UnitSystem): List<ScaleReading> =
        RenphoProtocol.parse(bytes, units)

    override fun ackWeight(): ByteArray = RenphoProtocol.ackWeight()
}

object StandardWssScaleDriver : ScaleDriver {
    override val name: String = "Standard Bluetooth Scale"

    override fun match(serviceUuids: Set<UUID>, charUuids: Set<UUID>): DriverEndpoints? {
        if (StandardScaleProtocol.SERVICE_WSS in serviceUuids && StandardScaleProtocol.CHAR_WEIGHT_MEASUREMENT in charUuids) {
            val hasBcs = StandardScaleProtocol.SERVICE_BCS in serviceUuids && StandardScaleProtocol.CHAR_BODY_COMPOSITION in charUuids
            return DriverEndpoints(
                serviceUuid = StandardScaleProtocol.SERVICE_WSS,
                notifyUuid = StandardScaleProtocol.CHAR_WEIGHT_MEASUREMENT,
                isIndication = true,
                secondaryNotifyUuid = if (hasBcs) StandardScaleProtocol.CHAR_BODY_COMPOSITION else null,
                secondaryIsIndication = true,
            )
        }
        return null
    }

    override fun parseData(bytes: ByteArray, units: UnitSystem): List<ScaleReading> =
        StandardScaleProtocol.parse(bytes)
}

object XiaomiScaleDriver : ScaleDriver {
    override val name: String = "Xiaomi Mi Scale"

    override fun match(serviceUuids: Set<UUID>, charUuids: Set<UUID>): DriverEndpoints? {
        val hasScale2 = XiaomiScaleProtocol.SERVICE_MI_SCALE_2 in serviceUuids
        val hasScale1 = XiaomiScaleProtocol.SERVICE_MI_SCALE_1 in serviceUuids
        if ((hasScale1 || hasScale2) && StandardScaleProtocol.CHAR_WEIGHT_MEASUREMENT in charUuids) {
            return DriverEndpoints(
                serviceUuid = if (hasScale2) XiaomiScaleProtocol.SERVICE_MI_SCALE_2 else XiaomiScaleProtocol.SERVICE_MI_SCALE_1,
                notifyUuid = StandardScaleProtocol.CHAR_WEIGHT_MEASUREMENT,
                isIndication = true,
            )
        }
        return null
    }

    override fun parseData(bytes: ByteArray, units: UnitSystem): List<ScaleReading> {
        val r = XiaomiScaleProtocol.parse(bytes)
        return if (r != null) listOf(r) else StandardScaleProtocol.parse(bytes)
    }
}

object ScaleDrivers {
    val ALL: List<ScaleDriver> = listOf(
        VitafitScaleDriver,
        RenphoScaleDriver,
        StandardWssScaleDriver,
        XiaomiScaleDriver,
    )

    fun findDriver(serviceUuids: Set<UUID>, charUuids: Set<UUID>): Pair<ScaleDriver, DriverEndpoints>? {
        for (driver in ALL) {
            val ep = driver.match(serviceUuids, charUuids)
            if (ep != null) return driver to ep
        }
        return null
    }

    /**
     * Checks device name and advertised service UUIDs to identify the brand/type of scale.
     */
    fun detectBrand(name: String?, serviceUuids: List<UUID>): String? {
        val n = name?.trim() ?: ""

        // 1. Explicit brand keywords
        if (n.startsWith("Renpho", ignoreCase = true) || n.contains("QN-Scale", ignoreCase = true) ||
            n.contains("Yolanda", ignoreCase = true) || n.startsWith("ES-", ignoreCase = true) ||
            n.startsWith("Elis", ignoreCase = true) || n.startsWith("R-A", ignoreCase = true)
        ) {
            return "Renpho Smart Scale"
        }

        if (n.startsWith("Vitafit", ignoreCase = true)) return "Vitafit Scale"
        if (n.contains("Fitdays", ignoreCase = true) || n.contains("Senssun", ignoreCase = true) ||
            n.contains("Runstar", ignoreCase = true) || n.contains("Wellue", ignoreCase = true)
        ) {
            return "Fitdays / Vitafit Scale"
        }

        if (n.contains("MI SCALE", ignoreCase = true) || n.contains("MIBFS", ignoreCase = true) ||
            n.contains("Xiaomi", ignoreCase = true)
        ) {
            return "Xiaomi Mi Scale"
        }

        if (n.startsWith("Beurer", ignoreCase = true) || n.startsWith("BF7", ignoreCase = true) ||
            n.startsWith("BF8", ignoreCase = true) || n.startsWith("Sanitas", ignoreCase = true) ||
            n.startsWith("SBF", ignoreCase = true)
        ) {
            return "Beurer / Sanitas Scale"
        }

        if (n.startsWith("Omron", ignoreCase = true)) return "Omron Scale"
        if (n.startsWith("A&D", ignoreCase = true) || n.startsWith("UC-352", ignoreCase = true)) return "A&D Medical Scale"
        if (n.contains("Eufy", ignoreCase = true)) return "Eufy Smart Scale"
        if (n.contains("Yunmai", ignoreCase = true)) return "Yunmai Scale"

        // 2. Advertised standard services
        if (StandardScaleProtocol.SERVICE_WSS in serviceUuids || StandardScaleProtocol.SERVICE_BCS in serviceUuids) {
            return "Bluetooth SIG Scale"
        }
        if (RenphoProtocol.SERVICE_FFE0 in serviceUuids || RenphoProtocol.SERVICE_FAF0 in serviceUuids) {
            return "Renpho / Yolanda Scale"
        }
        if (VitafitScaleDriver.SERVICE in serviceUuids) {
            return "Fitdays / Vitafit Scale"
        }

        // 3. Generic scale keywords in name
        if (n.contains("Scale", ignoreCase = true) || n.contains("Weight", ignoreCase = true) ||
            n.contains("BodyFat", ignoreCase = true) || n.contains("BIA", ignoreCase = true)
        ) {
            return "Smart Scale"
        }

        return null
    }

    /**
     * Attempts to parse passive broadcast readings from scales that broadcast in BLE advertisements (Xiaomi, Renpho).
     */
    fun parseAdvertisement(serviceData: Map<UUID, ByteArray>?, manufacturerData: ByteArray?): ScaleReading? {
        if (serviceData != null) {
            serviceData[XiaomiScaleProtocol.SERVICE_MI_SCALE_2]?.let {
                val r = XiaomiScaleProtocol.parse(it, isScale2 = true)
                if (r != null) return r
            }
            serviceData[XiaomiScaleProtocol.SERVICE_MI_SCALE_1]?.let {
                val r = XiaomiScaleProtocol.parse(it, isScale2 = false)
                if (r != null) return r
            }
            serviceData[RenphoProtocol.SERVICE_FFE0]?.let {
                val r = RenphoProtocol.parseAdvertisement(it)
                if (r != null) return r
            }
        }
        if (manufacturerData != null) {
            val r = RenphoProtocol.parseAdvertisement(manufacturerData)
            if (r != null) return r
        }
        return null
    }
}
