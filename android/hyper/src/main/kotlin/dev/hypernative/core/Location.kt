package dev.hypernative.core

import java.util.Locale

/** What the device says when a control asks where the user is. */
internal sealed interface Location {
    /** [accuracy] is how far from there the user may be, in meters. */
    data class Granted(val latitude: Double, val longitude: Double, val accuracy: Double) : Location
    data object Denied : Location

    /** The device can't tell, or the app was built without it. */
    data object Unavailable : Location

    /** For `Hyper-Location`. If not [isPrecise], to two decimals, which is about a kilometer. */
    fun header(isPrecise: Boolean): String = when (this) {
        is Granted -> {
            val degrees = if (isPrecise) "%.6f" else "%.2f"
            // What rounding adds.
            val meters = accuracy.coerceAtLeast(0.0) + if (isPrecise) 0 else 800
            String.format(Locale.ROOT, "granted; latitude=$degrees; longitude=$degrees; accuracy=%.0f", latitude, longitude, meters)
        }
        Denied -> "denied"
        Unavailable -> "unavailable"
    }
}

internal val Element.asksForPreciseLocation get() = this["ask"] == "precise-location"
internal val Element.asksForLocation get() = this["ask"] == "location" || asksForPreciseLocation

/** Whether only the user runs it, and never the app by itself. */
internal val Element.isRunByHand
    get() = delay == null && trigger.let { it == null || it == Trigger.Tap || it == Trigger.Change }
