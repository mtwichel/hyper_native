package dev.hypernative.core

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.setValue

/** Whether a tap on its header opens and closes a section. It needs one for that. */
internal val Element.isCollapsible: Boolean
    get() = tag == "section" && this["collapsible"] == "true" && !this["header"].isNullOrEmpty()

/** Which collapsible sections of a screen are open. A section that comes back with the same `id` or header is the same one. */
internal class OpenSections {
    private data class State(val isOpen: Boolean, val errors: String)

    private val states = mutableMapOf<String, State>()
    private var toggles by mutableIntStateOf(0)

    fun isOpen(section: Element): Boolean {
        // For Compose, so that a tap draws again whatever asked.
        toggles
        if (!section.isCollapsible) return true
        val errors = section.errors
        val state = states[section.key]
        // An error that is new has to be seen. The section then stays open once it is gone.
        if (errors.isNotEmpty() && errors != state?.errors) states[section.key] = State(isOpen = true, errors)
        else if (state != null) states[section.key] = state.copy(errors = errors)
        return states[section.key]?.isOpen ?: (section["expanded"] == "true")
    }

    fun toggle(section: Element) {
        states[section.key] = State(!isOpen(section), section.errors)
        toggles++
    }

    private val Element.key get() = id?.takeIf { it.isNotEmpty() }?.let { "#$it" } ?: this["header"].orEmpty()

    /** Different for every error the server sends. */
    private val Element.errors: String
        get() = (this["error"]?.takeIf { it.isNotEmpty() }?.let { "$uid:$it;" }.orEmpty()) + children.joinToString("") { it.errors }
}
