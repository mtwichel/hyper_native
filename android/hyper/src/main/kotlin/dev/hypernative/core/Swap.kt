package dev.hypernative.core

internal enum class SwapStyle {
    Outer, Inner, Append, Prepend, Before, After, Delete, None;

    companion object {
        fun of(name: String?) = entries.find { it.name.lowercase() == name }
    }
}

internal class Target private constructor(val matches: (Element) -> Boolean) {
    companion object {
        /** Reads `#id`, or `this` for the element that carries it. */
        fun of(text: String?, on: Element): Target? = when {
            text == "this" -> Target { it.uid == on.uid }
            text?.startsWith("#") == true -> text.drop(1).let { id -> Target { it.id == id } }
            else -> null
        }
    }
}

/**
 * This tree with content placed at the first match, or null if there was none.
 *
 * The root itself can be filled but not replaced or removed.
 */
internal fun Element.swap(target: Target, style: SwapStyle, content: List<Element>): Element? {
    if (target.matches(this)) return fill(style, content)
    children.forEachIndexed { index, child ->
        val replacement = if (target.matches(child)) {
            when (style) {
                SwapStyle.Outer -> content
                SwapStyle.Before -> content + child
                SwapStyle.After -> listOf(child) + content
                SwapStyle.Delete -> emptyList()
                else -> listOf(child.fill(style, content)!!)
            }
        } else {
            child.swap(target, style, content)?.let { listOf(it) }
        }
        if (replacement != null) return with(children = children.take(index) + replacement + children.drop(index + 1))
    }
    return null
}

private fun Element.fill(style: SwapStyle, content: List<Element>): Element? = when (style) {
    SwapStyle.Inner -> with(children = content, text = "")
    SwapStyle.Append -> with(children = children + content)
    SwapStyle.Prepend -> with(children = content + children)
    SwapStyle.None -> this
    else -> null
}

/** Applies an `<update>` found in a response. Null if its target isn't here. */
internal fun Element.apply(update: Element): Element? {
    val target = Target.of(update["target"], on = update) ?: return null
    val style = SwapStyle.of(update["swap"])
    if (update.children.isEmpty() && style == null) return setAttributes(target, update)
    return swap(target, style ?: SwapStyle.Outer, update.children)
}

private fun Element.setAttributes(target: Target, update: Element): Element? {
    if (target.matches(this)) return withAttributesOf(update)
    children.forEachIndexed { index, child ->
        val changed = child.setAttributes(target, update)
        if (changed != null) return with(children = children.toMutableList().also { it[index] = changed })
    }
    return null
}

/** An empty value removes the attribute. */
internal fun Element.withAttributesOf(update: Element) =
    with(attributes = (attributes + (update.attributes - "target")).filterValues { it.isNotEmpty() })
