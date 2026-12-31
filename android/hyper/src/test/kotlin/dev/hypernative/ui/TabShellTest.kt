package dev.hypernative.ui

import androidx.compose.ui.unit.dp
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class TabShellTest {
    @Test fun theTabsAreAtTheSideOfALargeWindow() {
        assertFalse("a phone", hasRail(411.dp, 891.dp))
        assertFalse("a phone on its side", hasRail(891.dp, 411.dp))
        assertFalse("a folded phone", hasRail(360.dp, 748.dp))
        assertTrue("an unfolded phone", hasRail(673.dp, 841.dp))
        assertTrue("a tablet", hasRail(1280.dp, 800.dp))
        assertTrue("half of a large tablet", hasRail(640.dp, 800.dp))
    }
}
