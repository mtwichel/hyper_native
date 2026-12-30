package dev.hypernative.ui

import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import org.junit.Assert.assertEquals
import org.junit.Test

class ZoomTest {
    private val screen = Size(100f, 200f)

    @Test fun whatIsUnderTheFingersStaysThere() {
        assertEquals(Zoom(2f, Offset.Zero), Zoom().by(2f, Offset(50f, 100f), Offset.Zero, screen))
        assertEquals(Zoom(2f, Offset(50f, 100f)), Zoom().by(2f, Offset.Zero, Offset.Zero, screen))
    }

    @Test fun thePictureStaysOnTheScreen() {
        assertEquals(Zoom(), Zoom().by(0.5f, Offset(10f, 10f), Offset(30f, 30f), screen))
        assertEquals(Zoom(2f, Offset(50f, -100f)), Zoom(2f).by(1f, Offset.Zero, Offset(900f, -900f), screen))
        assertEquals(5f, Zoom().by(9f, Offset.Zero, Offset.Zero, screen).scale)
    }
}
