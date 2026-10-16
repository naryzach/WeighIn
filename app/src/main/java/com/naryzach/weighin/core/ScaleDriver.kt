package com.naryzach.weighin.core

import java.util.UUID

data class DriverEndpoints(
    val serviceUuid: UUID,
    val notifyUuid: UUID,
    val writeUuid: UUID? = null,
    val isIndication: Boolean = false,
    val secondaryNotifyUuid: UUID? = null,
    val secondaryIsIndication: Boolean = false,
)

/**
 * Driver interface for Bluetooth smart scales.
 */
interface ScaleDriver {
    val name: String

    /** Returns endpoints to subscribe to, or null if this driver does not match the scale's services. */
    fun match(serviceUuids: Set<UUID>, charUuids: Set<UUID>): DriverEndpoints?

    /** Commands to send immediately upon connecting and enabling notifications (e.g. unit sync, hello). */
    fun onConnected(units: UnitSystem): List<ByteArray> = emptyList()

    /** Parses a packet from the scale's notification/indication characteristic into scale readings. */
    fun parseData(bytes: ByteArray, units: UnitSystem): List<ScaleReading>

    /** Acknowledgment packet to send after receiving a stable weight (if required by protocol). */
    fun ackWeight(): ByteArray? = null

    /** Acknowledgment packet to send after receiving impedance (if required by protocol). */
    fun ackImpedance(): ByteArray? = null
}
