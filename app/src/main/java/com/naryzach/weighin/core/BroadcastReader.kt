package com.naryzach.weighin.core

import java.util.UUID

/** Decides what an advertisement of the paired scale is good for: it can carry a reading, or be a reason to connect. */
class BroadcastReader {
    sealed interface Step {
        /** The scale doesn't broadcast its weight. */
        data object Connect : Step

        /** The scale broadcasts, but there is nothing new in it. */
        data object Ignore : Step
        data class Read(val reading: ScaleReading) : Step
    }

    /** The last one that was read. The scale repeats each of them, also for a while after the weigh-in. */
    private var last: List<Byte>? = null

    fun take(serviceData: Map<UUID, ByteArray>): Step {
        if (!XiaomiScaleProtocol.isBroadcast(serviceData)) return Step.Connect
        val reading = ScaleDrivers.parseAdvertisement(serviceData, null) ?: return Step.Ignore
        val bytes = (serviceData[XiaomiScaleProtocol.SERVICE_MI_SCALE_2] ?: serviceData[XiaomiScaleProtocol.SERVICE_MI_SCALE_1])?.toList()
        if (bytes == last) return Step.Ignore
        last = bytes
        return Step.Read(reading)
    }
}
