package dev.hypernative.core

/** Tags that are part of their parent rather than something to draw. */
internal val parts = setOf("fallback", "option", "swipe-actions", "toolbar", "search", "hidden")

/**
 * What to draw, in order, with a key that keeps each one's identity across swaps. A slot gives way to
 * what is in it, without changing the keys of what comes after.
 */
internal fun List<Element>.keyed(): List<Pair<String, Element>> = buildList {
    val seen = mutableSetOf<String>()
    fun add(prefix: String, elements: List<Element>): Unit = elements.forEachIndexed { index, element ->
        if (element.tag in parts) return@forEachIndexed
        val id = element.id
        val key = if (id != null && seen.add(id)) "#$id" else "$prefix${element.tag}/$index"
        if (element.tag == "slot") add("$key/", element.children) else add(key to element)
    }
    add("", this@keyed)
}

internal fun List<Element>.drawn(): List<Element> = keyed().map { it.second }

/** A section with nothing to show takes no space. */
internal val Element.isEmptySection: Boolean
    get() = tag == "section" && this["header"] == null && this["footer"] == null && children.keyed().isEmpty()
