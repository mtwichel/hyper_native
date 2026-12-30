package dev.hypernative.ui

import org.junit.Assert.assertEquals
import org.junit.Test

class InitialsTest {
    @Test fun initialsComeFromTheFirstAndLastWord() {
        val expected = mapOf(
            "Ada Lovelace" to "AL", "Ada King  Lovelace" to "AL", " ada " to "A", "Zoë" to "Z", "élodie du Pont" to "ÉP",
            "山田 太郎" to "山太", "👩‍🚀 Sally" to "👩‍🚀S", "" to "", " " to "",
        )
        assertEquals(expected, expected.mapValues { initials(it.key) })
    }
}
