package dev.hypernative.core

/**
 * This text if it may replace [old] in a field with a maximum length, or else what may. Counts as
 * JavaScript's `length` does. What the server sent may be longer, and can still be made shorter.
 */
internal fun String.limited(limit: Int?, old: String): String = when {
    limit == null || length <= limit || length <= old.length -> this
    old.length >= limit -> old
    // Not half of an emoji.
    limit > 0 && this[limit - 1].isHighSurrogate() -> take(limit - 1)
    else -> take(limit)
}
