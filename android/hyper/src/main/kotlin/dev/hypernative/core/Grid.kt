package dev.hypernative.core

/** How a `<grid>` shares its width. */
internal class Grid(element: Element) {
    val spacing = (element["spacing"]?.toFloatOrNull() ?: 12f).coerceAtLeast(0f)
    private val leastWidth = (element["min-item-width"]?.toFloatOrNull() ?: 160f).coerceAtLeast(1f)

    /** As many as fit. Larger text needs wider cards, and so fewer of them. */
    fun columns(width: Float, textScale: Float): Int =
        ((width + spacing) / (leastWidth * textScale + spacing)).toInt().coerceIn(1, 100)
}
