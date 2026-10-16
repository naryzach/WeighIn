package com.naryzach.weighin.core

/**
 * Universal scale events produced by any supported smart scale protocol.
 */
sealed interface ScaleReading {
    /** Live weight reading; [stable] is true once the scale locks in the final weight. */
    data class Weight(val kg: Double, val stable: Boolean) : ScaleReading

    /** Body impedance in ohms (from BIA bio-impedance electrodes). */
    data class Impedance(val ohm: Int) : ScaleReading

    /** A scale that reports weight and impedance together (e.g. standard Bluetooth SIG or broadcast scales). */
    data class Complete(val kg: Double, val ohm: Int?) : ScaleReading
}
