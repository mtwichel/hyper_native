package dev.hypernative.core

import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class OpenSectionsTest {
    private val sections = OpenSections()
    private fun section(attributes: String, content: String = "") =
        Element.parse("<section collapsible='true' $attributes>$content</section>".toByteArray())

    @Test
    fun `the server says how a section starts`() {
        assertFalse(sections.isOpen(section("header='A'")))
        assertTrue(sections.isOpen(section("header='A' expanded='true'")))
        assertTrue(sections.isOpen(section("")))
        assertTrue(sections.isOpen(Element.parse("<section header='A'/>".toByteArray())))
    }

    @Test
    fun `the user's choice holds for the same section, by its id or header`() {
        sections.toggle(section("header='A'"))
        assertTrue(sections.isOpen(section("header='A'")))
        assertFalse(sections.isOpen(section("header='B'")))
        sections.toggle(section("id='s' header='C' expanded='true'"))
        assertFalse(sections.isOpen(section("id='s' header='New name' expanded='true'")))
    }

    @Test
    fun `an error opens a section, which then stays open`() {
        fun field(error: String) = section("header='A'", "<column><text-field name='a' $error/></column>")
        val first = field("error='Too short'")
        assertTrue(sections.isOpen(first))
        sections.toggle(first)
        assertFalse(sections.isOpen(first))
        assertTrue(sections.isOpen(field("error='Too short'")))
        assertTrue(sections.isOpen(field("")))
    }
}
