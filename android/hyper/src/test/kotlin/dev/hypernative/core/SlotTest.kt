package dev.hypernative.core

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** The same as SlotTests.swift. */
class SlotTest {
    private fun parse(xml: String) = Element.parse(xml.toByteArray())
    private val Element.keys get() = children.keyed().map { it.first }

    @Test
    fun `a slot gives way to what is in it`() {
        var list = parse("<list><item/><slot id='s'/><item/></list>")
        assertEquals(listOf("item/0", "item/2"), list.keys)

        list = list.apply(parse("<update target='#s' swap='inner'><text/><section id='x'/></update>"))!!
        assertEquals(listOf("item/0", "#s/text/0", "#x", "item/2"), list.keys)
        list = list.apply(parse("<update target='#s' swap='append'><slot><text/></slot></update>"))!!
        assertEquals(listOf("item/0", "#s/text/0", "#x", "#s/slot/2/text/0", "item/2"), list.keys)

        list = list.apply(parse("<update target='#s' swap='inner'/>"))!!
        assertEquals(listOf("item/0", "item/2"), list.keys)
    }

    @Test
    fun `the default swap replaces the slot itself`() {
        val list = parse("<list><slot id='s'/></list>").apply(parse("<update target='#s'><text/></update>"))!!
        assertNull(list.apply(parse("<update target='#s' swap='inner'/>")))
    }

    @Test
    fun `a section with nothing to show is left out`() {
        assertTrue(parse("<section><slot id='s'/></section>").isEmptySection)
        assertFalse(parse("<section header='A'><slot id='s'/></section>").isEmptySection)
        assertFalse(parse("<section><slot id='s'><text/></slot></section>").isEmptySection)
    }
}
