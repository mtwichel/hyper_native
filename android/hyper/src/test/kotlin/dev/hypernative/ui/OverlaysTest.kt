package dev.hypernative.ui

import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.luminance
import dev.hypernative.core.Corner
import dev.hypernative.core.Element
import dev.hypernative.core.badges
import dev.hypernative.core.pictureLabel
import dev.hypernative.core.progressBar
import dev.hypernative.core.progressValue
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** What is on top of an image. OverlayTests.swift, overlays_test.dart and overlays.test.ts have the same. */
class OverlaysTest {
    private fun image(xml: String, attributes: String = "") = Element.parse("<image src='/a.png' $attributes>$xml</image>".toByteArray())

    @Test fun aBadgeIsInTheCornerItNames() {
        val element = image(
            "<badge>a</badge><badge corner='top-leading'>b</badge><slot id='s'><badge corner='top-leading'>c</badge></slot><badge corner='middle'>d</badge>",
        )
        assertEquals(
            listOf(listOf("b", "c"), emptyList(), emptyList(), listOf("a", "d")),
            Corner.entries.map { corner -> element.badges(corner).map { it.text } },
        )
    }

    @Test fun aProgressBarNeedsAValueAndALowerEdge() {
        assertEquals(1f, image("<progress/><progress value='1.5'/>").progressBar?.progressValue)
        assertNull(image("<progress/>").progressBar)
        assertNull(image("<progress value='0.5'/>", "shape='circle'").progressBar)
    }

    @Test fun allOfItIsReadAsOneThing() {
        val overlays = "<badge>12:34</badge><progress value='0.404'/>"
        assertEquals("Lisbon, 12:34, 40%", image(overlays, "label='Lisbon'").pictureLabel)
        assertEquals("12:34, 40%", image(overlays).pictureLabel)
        assertEquals("Lisbon", image("", "label='Lisbon'").pictureLabel)
        assertNull(image("").pictureLabel)
    }

    @Test fun textOnAToneCanBeRead() {
        val grays = (0..255).map { Color(it, it, it) }
        for (color in grays + listOf(Color.Red, Color.Green, Color.Blue, Color(0xFF2E7D32), Color(0xFFB26A00))) {
            val (text, behind) = color.contrast().luminance() to color.luminance()
            assertTrue("$color", (maxOf(text, behind) + 0.05) / (minOf(text, behind) + 0.05) >= 4.5)
        }
    }
}
