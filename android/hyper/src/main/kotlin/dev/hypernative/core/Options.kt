package dev.hypernative.core

internal data class Option(val value: String, val label: String) {
    operator fun contains(text: String) = listOf(label, value).any { it.contains(text.trim(), ignoreCase = true) }
}

internal val Element.options: List<Option>
    get() = children.filter { it.tag == "option" }.map { it.asOption }
private val Element.asOption get() = Option(this["value"].orEmpty(), this["label"] ?: this["value"].orEmpty())

/** The element of an option, if it has a request. */
internal fun Element.controlOf(option: Option): Element? =
    children.find { it.tag == "option" && it.request != null && it.asOption == option }

/** Whether a text field asks the server for its options while the user types. */
internal val Element.fetchesSuggestions: Boolean
    get() = tag == "text-field" && request?.first == "GET" && this["target"] == "this"

/** The first few options that fit what was typed. Those from a `get` were chosen by the server. */
internal fun Element.suggestions(text: String): List<Option> = when {
    text.isBlank() -> emptyList()
    else -> children.filter { it.tag == "option" && !it.isDisabled }.map { it.asOption }.filter { fetchesSuggestions || text in it }
}.take(5)

/** What an input sends under its name: one value, or for a `multi-picker` any number. It holds one on each line. */
internal fun Element.valuesOf(value: String): List<String> =
    if (tag == "multi-picker") value.split("\n").filter { it.isNotEmpty() } else listOf(value)

/** Whether the user may choose an option of a picker, or take it back, while the picker holds [value]. */
internal fun Element.allows(option: String, value: String): Boolean {
    if (children.find { it.tag == "option" && it["value"] == option }?.isDisabled == true) return false
    val chosen = valuesOf(value)
    return tag != "multi-picker" || option in chosen || chosen.size < (this["max"]?.toIntOrNull() ?: Int.MAX_VALUE)
}

/** What a picker holds after a tap on an option. Null if that changes nothing. */
internal fun Element.toggling(option: String, value: String): String? {
    if (!allows(option, value)) return null
    if (tag != "multi-picker") return option.takeIf { it != value }
    val chosen = valuesOf(value)
    return (if (option in chosen) chosen - option else chosen + option).joinToString("\n")
}

/**
 * The names and values that a request has for an input. With a `marker`, a `multi-picker` says that it was there,
 * even if it is empty.
 */
internal fun Element.sentAs(name: String, value: String): List<Pair<String, String>> {
    val marker = this["marker"].takeIf { tag == "multi-picker" && !it.isNullOrEmpty() }
    return listOfNotNull(marker?.let { it to "true" }) + valuesOf(value).map { name to it }
}

/** What the user typed, if it may be added to a `multi-picker` as a value of their own. */
internal fun Element.customValue(text: String, chosen: List<String>): String? {
    val known = options.flatMap { listOf(it.value, it.label) } + chosen
    return text.trim().takeIf { typed ->
        this["custom"] == "true" && typed.isNotEmpty() && known.none { it.equals(typed, ignoreCase = true) }
    }
}
