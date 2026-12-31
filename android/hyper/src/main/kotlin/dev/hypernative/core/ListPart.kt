package dev.hypernative.core

/** A piece of a screen that has a list or grid, all of which scrolls as one. */
internal sealed interface ListPart {
    /** An element beside a list, which is not a row. */
    class Content(val key: String, val element: Element) : ListPart

    /** Rows that belong together. Those outside a [section] form groups of their own. */
    class Group(val key: String, val section: Element?, val rows: List<Pair<String, Element>>) : ListPart

    /** The cards of a [grid], which are not rows either. */
    class Cards(val key: String, val grid: Grid, val cards: List<Pair<String, Element>>) : ListPart
}

/**
 * Whether it is a list or grid that scrolls with the screen, or a form or slot around one. An app with a
 * `grid` of its own ([hasOwnGrid]) draws that as any other component.
 */
internal fun Element.holdsList(hasOwnGrid: Boolean = false): Boolean = tag == "list" || (tag == "grid" && !hasOwnGrid) ||
    ((tag == "form" || tag == "slot") && children.any { it.holdsList(hasOwnGrid) })

internal const val MISPLACED_LIST =
    "A <list> or <grid> scrolls with its screen, and draws only the rows in view, if it is a child of the <screen>, or of a <form> or <slot> that is. This one is somewhere else, so all of it is drawn at once."

internal fun listParts(elements: List<Element>, hasOwnGrid: Boolean = false): List<ListPart> = buildList {
    fun rows(prefix: String, list: Element) {
        var loose = mutableListOf<Pair<String, Element>>()
        var looseCount = 0
        for ((key, element) in list.children.keyed()) {
            when {
                element.isEmptySection -> {}
                element.tag == "section" -> {
                    loose = mutableListOf()
                    add(ListPart.Group(prefix + key, element, element.children.keyed().map { (row, child) -> "$prefix$key/$row" to child }))
                }
                else -> {
                    if (loose.isEmpty()) add(ListPart.Group("${prefix}loose/${++looseCount}", null, loose))
                    loose += prefix + key to element
                }
            }
        }
    }
    fun collect(prefix: String, elements: List<Element>) {
        for ((key, element) in elements.keyed()) {
            when {
                element.tag == "list" -> rows("$prefix$key/", element)
                element.tag == "grid" && !hasOwnGrid ->
                    add(ListPart.Cards(prefix + key, Grid(element), element.children.keyed().map { (card, child) -> "$prefix$key/$card" to child }))
                element.holdsList(hasOwnGrid) -> collect("$prefix$key/", element.children)
                else -> add(ListPart.Content(prefix + key, element))
            }
        }
    }
    collect("", elements)
}

/** The lists and forms that [listParts] takes apart, which may still have a trigger. */
internal fun takenApart(elements: List<Element>, hasOwnGrid: Boolean = false): List<Element> =
    elements.drawn().filter { it.holdsList(hasOwnGrid) }
        .flatMap { listOf(it) + if (it.tag == "form") takenApart(it.children, hasOwnGrid) else emptyList() }
