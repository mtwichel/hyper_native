package dev.hypernative.core

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/** The same as ListPartTests.swift. */
class ListPartTest {
    private fun parse(xml: String) = Element.parse(xml.toByteArray())

    private fun summary(screen: Element) = listParts(screen.children).map { part ->
        when (part) {
            is ListPart.Content -> "content ${part.key}"
            is ListPart.Group -> "rows ${part.rows.joinToString(" ") { it.first }}"
        }
    }

    @Test
    fun `what is around a list is not a row`() {
        val screen = parse(
            """<screen><toolbar/><column id="header"/><text/>
                <list><item/><item/><section id="a"><item/></section><item/></list>
                <text/></screen>""",
        )
        assertEquals(
            listOf(
                "content #header", "content text/2", "rows list/3/item/0 list/3/item/1", "rows list/3/#a/item/0",
                "rows list/3/item/3", "content text/4",
            ),
            summary(screen),
        )
    }

    @Test
    fun `a form or slot around a list is taken apart`() {
        val screen = parse("<screen><form id='f' get='/a' trigger='every 5s'><text/><slot id='s'><list id='l'><item/></list></slot></form><form><text/></form></screen>")
        assertEquals(listOf("content #f/text/0", "rows #f/#l/item/0", "content form/1"), summary(screen))
        assertEquals(listOf("f", "l"), takenApart(screen.children).map { it.id })
    }

    @Test
    fun `a list in a column does not count`() {
        assertFalse(parse("<column><list/></column>").holdsList)
        assertTrue(parse("<slot><form><list/></form></slot>").holdsList)
    }
}
