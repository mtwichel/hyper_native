package dev.hypernative.core

internal data class Option(val value: String, val label: String) {
    operator fun contains(text: String) = listOf(label, value).any { it.contains(text.trim(), ignoreCase = true) }
}

internal val Element.options: List<Option>
    get() = children.filter { it.tag == "option" }.map { Option(it["value"].orEmpty(), it["label"] ?: it["value"].orEmpty()) }

/** Whether a text field asks the server for its options while the user types. */
internal val Element.fetchesSuggestions: Boolean
    get() = tag == "text-field" && request?.first == "GET" && this["target"] == "this"

/** The first few options that fit what was typed. Those from a `get` were chosen by the server. */
internal fun Element.suggestions(text: String): List<Option> = when {
    text.isBlank() -> emptyList()
    fetchesSuggestions -> options
    else -> options.filter { text in it }
}.take(5)
