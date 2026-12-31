package dev.hypernative.core

import kotlin.math.roundToInt

/** What can be on top of an `image`: a badge in a corner, and a progress bar along the lower edge. */
internal enum class Corner(val value: String) {
    TopLeading("top-leading"), TopTrailing("top-trailing"), BottomLeading("bottom-leading"), BottomTrailing("bottom-trailing"),
}

internal fun Element.badges(corner: Corner): List<Element> = children.drawn().filter { badge ->
    badge.tag == "badge" && (Corner.entries.find { it.value == badge["corner"] } ?: Corner.BottomTrailing) == corner
}

/** A circle has no lower edge. */
internal val Element.progressBar: Element?
    get() = if (this["shape"] == "circle") null else children.drawn().find { it.tag == "progress" && it.progressValue != null }

/** From 0 to 1. */
internal val Element.progressValue: Float? get() = this["value"]?.toFloatOrNull()?.takeIf { it.isFinite() }?.coerceIn(0f, 1f)

/** What a screen reader says of an `image`, with all that is on it. */
internal val Element.pictureLabel: String?
    get() {
        val badges = children.drawn().filter { it.tag == "badge" }.map { it.text }
        val progress = progressBar?.progressValue?.let { "${(it * 100).roundToInt()}%" }
        return (listOf(this["label"]) + badges + progress).filterNot { it.isNullOrEmpty() }.joinToString().ifEmpty { null }
    }
