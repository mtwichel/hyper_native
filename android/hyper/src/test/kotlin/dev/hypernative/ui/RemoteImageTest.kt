package dev.hypernative.ui

import androidx.compose.ui.unit.IntSize
import org.junit.Assert.assertEquals
import org.junit.Test

class RemoteImageTest {
    @Test fun anImageIsNoSmallerThanItIsShown() {
        val shown = IntSize(400, 300)
        assertEquals(1, sampleSize(IntSize(200, 100), shown))
        assertEquals(1, sampleSize(IntSize(799, 600), shown))
        assertEquals(2, sampleSize(IntSize(800, 600), shown))
        assertEquals(8, sampleSize(IntSize(4000, 3000), shown))
        assertEquals("the short side counts", 1, sampleSize(IntSize(4000, 400), shown))
    }
}
