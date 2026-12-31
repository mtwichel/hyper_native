package dev.hypernative.ui

import dev.hypernative.core.Element
import org.junit.Assert.assertEquals
import org.junit.Test

class NestedTest {
    private fun isControl(xml: String, handlesTaps: Boolean = false) = Element.parse(xml.toByteArray()).isControl(handlesTaps)

    @Test
    fun `a chip is a control only if it has something to do`() {
        assertEquals(false, isControl("<chip>A</chip>", handlesTaps = true))
        assertEquals(true, isControl("<chip get='/a'>A</chip>", handlesTaps = true))
    }

    @Test
    fun `an image that opens is a control`() {
        assertEquals(false, isControl("<image src='/a'/>"))
        assertEquals(true, isControl("<image src='/a' zoom='true'/>"))
        assertEquals(true, isControl("<image src='/a' get='/a'/>"))
    }

    @Test
    fun `a video is a control unless it has none`() {
        assertEquals(true, isControl("<video src='/a'/>"))
        assertEquals(false, isControl("<video src='/a' controls='none'/>"))
        assertEquals(true, isControl("<video src='/a' controls='none' get='/a'/>"))
    }

    @Test
    fun `a component that handles taps is one`() {
        assertEquals(true, isControl("<toggle/>", handlesTaps = true))
        assertEquals(false, isControl("<card/>"))
    }
}
