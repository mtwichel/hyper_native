package dev.hypernative.core

import androidx.compose.ui.text.LinkAnnotation
import androidx.compose.ui.text.font.FontStyle
import androidx.compose.ui.text.font.FontWeight
import dev.hypernative.ui.inlineText
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class ElementTest {
    private val markup = """
        <text>
          By <b> continuing</b> you <i>really <b>do</b></i> <link get="/terms">Ter<i>ms</i></link> &lt;b&gt;.
        </text>
    """.trim()

    private fun parse(xml: String) = Element.parse(xml.toByteArray())

    /** Shows the parts of an element, with every space. */
    private fun outline(element: Element): String = when {
        element.tag == Element.WORDS -> element.text
        element.children.isEmpty() -> "[${element.tag} ${element.text}]"
        else -> "[${element.tag} ${element.children.joinToString("") { outline(it) }}]"
    }

    @Test
    fun `markup in text keeps its order and spaces`() =
        assertEquals("[text By [b  continuing] you [i really [b do]] [link Ter[i ms]] <b>.]", outline(parse(markup)))

    @Test
    fun `anything else is trimmed as before`() {
        val text = parse("<text> a  b\n</text>")
        assertEquals("a  b", text.text)
        assertTrue(text.children.isEmpty())
        val column = parse("<column>\n <badge> New </badge> loose <divider/></column>")
        assertEquals("[column [badge New][divider ]]", outline(column))
        assertEquals("loose", column.text)
    }

    @Test
    fun `a link in text is a control, and markup from users is not`() {
        val tapped = mutableListOf<String?>()
        val text = inlineText(parse(markup)) { tapped += it["get"] }
        assertEquals("By  continuing you really do Terms <b>.", text.text)
        val link = text.getLinkAnnotations(0, text.length).single()
        assertEquals("Terms", text.text.substring(link.start, link.end))
        (link.item as LinkAnnotation.Clickable).let { it.linkInteractionListener!!.onClick(it) }
        assertEquals(listOf("/terms"), tapped)
        assertEquals(listOf(" continuing", "do"), text.spanStyles.filter { it.item.fontWeight == FontWeight.Bold }.map { text.text.substring(it.start, it.end) })
        assertEquals(2, text.spanStyles.count { it.item.fontStyle == FontStyle.Italic })
    }
}
