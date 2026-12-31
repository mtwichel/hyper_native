package dev.hypernative.ui

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertSame
import org.junit.Test

/** The web client's icons.test.ts compares the names with those of the others. */
class IconTest {
    @Test fun everyBuiltInIconCanBeMade() {
        val icons = Registry().icons
        for (name in coreIcons.keys + iconPaths.keys) assertNotNull(name, icons[name])
        assertSame(icons["play"], icons["play"])
        assertEquals(emptySet<String>(), coreIcons.keys intersect iconPaths.keys)
    }

    @Test fun anIconOfTheAppWins() {
        val own = pathIcon("own", "M0,0h24v24z")
        val icons = Registry { icon("play", own); icon("heart", own) }.icons
        assertSame(own, icons["play"])
        assertSame(own, icons["heart"])
    }
}
