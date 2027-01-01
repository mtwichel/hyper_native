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
            is ListPart.Cards -> "cards ${part.cards.joinToString(" ") { it.first }}"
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
        assertEquals(listOf("content #f/text/0", "rows #f/#l/item/0", "content form/1/text/0"), summary(screen))
        assertEquals(listOf("f", "l", null), takenApart(screen.children).map { it.id })
    }

    @Test
    fun `what is beside a list is the same without one`() {
        fun keys(quiz: String) = summary(parse("<screen><form><text/>$quiz<text/></form><text/></screen>"))
            .filter { it.startsWith("content") && !it.endsWith("#quiz") }
        val list = keys("<list id='quiz'><item/></list>")
        assertEquals(listOf("content form/0/text/0", "content form/0/text/2", "content text/1"), list)
        assertEquals(list, keys("<text id='quiz'/>"))
    }

    @Test
    fun `what polls beside a list is found at any depth`() {
        val screen = parse("<screen><column id='a' get='/a' trigger='every 5s'><text id='b' get='/b' trigger='every 5s'/></column><list><item id='c' get='/c' trigger='every 5s'/></list></screen>")
        assertEquals(listOf("a", "b"), polling(listParts(screen.children)).map { it.id })
    }

    @Test
    fun `a screen is plain if all its lists are`() {
        fun isPlain(xml: String) = isPlain(parse("<screen>$xml</screen>").children)
        assertTrue(isPlain("<text/><form><slot><list style='plain'/></slot></form><list style='plain'/>"))
        assertFalse(isPlain("<list style='plain'/><list/>"))
        assertFalse(isPlain("<text/>"))
    }

    @Test
    fun `a picture reaches the top only if the bar lets it`() {
        fun reachesTop(bar: String, xml: String) = parse("<screen $bar>$xml</screen>").reachesTop
        for (bar in listOf("bar='hidden'", "bar='overlay'")) {
            assertTrue(reachesTop(bar, "<toolbar/><form><slot><image/></slot></form><list/>"))
            assertFalse(reachesTop(bar, "<text/><image/>"))
            assertFalse(reachesTop(bar, "<list><item/></list><image/>"))
        }
        assertFalse(reachesTop("", "<image/>"))
        assertFalse(reachesTop("bar='overlay'", "<search/><image/>"))
    }

    @Test
    fun `a grid has cards of its own`() {
        val screen = parse("<screen><text/><form id='f'><grid id='g'><card/><slot id='s'><card/></slot></grid></form><list><item/></list></screen>")
        assertEquals(listOf("content text/0", "cards #f/#g/card/0 #f/#g/#s/card/0", "rows list/2/item/0"), summary(screen))
        assertEquals(listOf("f", "g", null), takenApart(screen.children).map { it.id })
    }

    @Test
    fun `a grid has as many columns as fit`() {
        val grid = Grid(parse("<grid/>"))
        assertEquals(listOf(1, 1, 2, 4), listOf(0f, 331f, 332f, 700f).map { grid.columns(it, textScale = 1f) })
        assertEquals(2, grid.columns(700f, textScale = 2f))
        assertEquals(7, Grid(parse("<grid min-item-width='100' spacing='0'/>")).columns(700f, textScale = 1f))
        assertEquals(1, Grid(parse("<grid min-item-width='900'/>")).columns(700f, textScale = 1f))
    }

    @Test
    fun `a list in a column does not count`() {
        assertFalse(parse("<column><list/></column>").holdsList())
        assertTrue(parse("<slot><form><list/></form></slot>").holdsList())
    }
}
