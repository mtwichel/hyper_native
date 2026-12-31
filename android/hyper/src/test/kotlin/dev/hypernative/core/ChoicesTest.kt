package dev.hypernative.core

import org.junit.Assert.assertEquals
import org.junit.Test

/** The same rules as choices.test.ts, ChoicesTests.swift and choices_test.dart. */
class ChoicesTest {
    private fun parse(xml: String) = Element.parse(xml.toByteArray())
    private val options = """<option value="a"/><option value="b"/><option value="c"/><option value="off" disabled="true"/>"""

    @Test fun aTapOnAnOptionChoosesItUnlessItIsDisabledOrThereAreEnough() {
        val one = parse("<picker>$options</picker>")
        assertEquals(listOf("b", null, null), listOf("b", "a", "off").map { one.toggling(it, "a") })
        val many = parse("""<multi-picker max="2">$options</multi-picker>""")
        assertEquals("a\nb", many.toggling("b", "a"))
        assertEquals("b", many.toggling("a", "a\nb"))
        assertEquals(null, many.toggling("c", "a\nb"))
        assertEquals(listOf(true, false, false), listOf("a", "c", "off").map { many.allows(it, "a\noff") })
        val search = parse("""<text-field><option value="Lisbon"/><option value="Lima" disabled="true"/></text-field>""")
        assertEquals(listOf("Lisbon"), search.suggestions("li").map { it.value })
    }
}
