package dev.hypernative.ui

import dev.hypernative.core.Element
import org.junit.Assert.assertEquals
import org.junit.Test

class EmptyViewTest {
    private fun parts(xml: String) = Element.parse("<empty>$xml</empty>".toByteArray()).emptyParts().toList().map { part -> part.map { it.tag } }

    @Test fun whatComesBeforeTheFirstButtonTakesTheIconsPlace() {
        assertEquals(listOf(listOf("art"), listOf("button", "text", "button")), parts("<art/><button/><text>or</text><button/>"))
        assertEquals(listOf(listOf("image"), emptyList()), parts("<image/>"))
        assertEquals(listOf(emptyList<String>(), emptyList()), parts(""))
    }
}
