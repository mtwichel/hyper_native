package dev.hypernative.map

import dev.hypernative.ui.Node
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.asinh
import kotlin.math.min
import kotlin.math.pow
import kotlin.math.tan

/** A place that the server named, and where that is on a map whose sides are 1. */
internal class Pin(val key: String, val node: Node, val x: Double, val y: Double) {
    val title = node.string("title") ?: node.words.pin
    val isSelected = node.bool("selected")
}

/** Those of a map, without the ones that have no place on it. */
internal fun pins(map: Node): List<Pin> {
    val seen = mutableSetOf<String>()
    return map.nodes("pin").mapIndexedNotNull { index, node ->
        val latitude = node.string("latitude")?.toDoubleOrNull() ?: return@mapIndexedNotNull null
        val longitude = node.string("longitude")?.toDoubleOrNull() ?: return@mapIndexedNotNull null
        if (!(abs(latitude) <= 90 && abs(longitude) <= 180)) return@mapIndexedNotNull null
        val id = node.element.id?.takeIf(seen::add)
        Pin(if (id == null) "$index" else "#$id", node, (longitude + 180) / 360, mercator(latitude))
    }
}

/** How far down a latitude is, on the maps that every service has. They end at 85 degrees. */
internal fun mercator(latitude: Double): Double =
    (1 - asinh(tan(latitude.coerceIn(-85.05, 85.05) * PI / 180)) / PI) / 2

/** What the map shows: its middle, and how large the whole world is, in dp. */
internal data class Camera(val x: Double, val y: Double, val world: Double)

/** Close enough to find one place, with its streets around it. */
private const val CLOSEST = 15

/** Shows all of the pins, on a map of so many dp. */
internal fun fit(pins: List<Pin>, width: Double, height: Double): Camera {
    val left = pins.minOf { it.x }
    val right = pins.maxOf { it.x }
    val top = pins.minOf { it.y }
    val bottom = pins.maxOf { it.y }
    // With room above, since a pin stands on its place.
    val world = min((width - 64).coerceAtLeast(1.0) / (right - left), (height - 88).coerceAtLeast(1.0) / (bottom - top))
        .coerceAtMost(256 * 2.0.pow(CLOSEST))
    return Camera((left + right) / 2, (top + bottom) / 2 - 12 / world, world)
}
