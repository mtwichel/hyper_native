package dev.hypernative.core

/** A screen without its bar, where a pushed one has nothing to go back with but the system. */
internal val Element.hidesBar get() = this["bar"] == "hidden"

/**
 * Whether what a screen begins with is a picture that goes up to the top of the display. A search has its place in
 * the bar, which then stays as it is.
 */
internal val Element.reachesTop: Boolean
    get() = (hidesBar || (this["bar"] == "overlay" && children.none { it.tag == "search" })) &&
        (listParts(children).firstOrNull() as? ListPart.Content)?.element?.tag == "image"
