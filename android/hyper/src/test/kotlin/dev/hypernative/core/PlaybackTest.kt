package dev.hypernative.core

import dev.hypernative.core.Playback.Action
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

/** PlaybackTests.swift and playback_test.dart have the same tests. */
class PlaybackTest {
    @Test fun `one that starts by itself plays only in view`() {
        val playback = Playback(isAutomatic = true)
        assertNull(playback.follow(isVisible = false, isPlaying = false))
        assertEquals(Action.Play, playback.follow(isVisible = true, isPlaying = false))
        assertNull(playback.follow(isVisible = true, isPlaying = true))
        assertEquals(Action.Pause, playback.follow(isVisible = false, isPlaying = true))
        assertEquals(Action.Play, playback.follow(isVisible = true, isPlaying = false))
    }

    @Test fun `one that the user paused stays so`() {
        val playback = Playback(isAutomatic = true)
        playback.follow(isVisible = true, isPlaying = false)
        assertNull(playback.follow(isVisible = false, isPlaying = false))
        assertNull(playback.follow(isVisible = true, isPlaying = false))
    }

    @Test fun `one that the user started pauses out of view and waits`() {
        val playback = Playback(isAutomatic = false)
        assertNull(playback.follow(isVisible = true, isPlaying = false))
        assertEquals(Action.Pause, playback.follow(isVisible = false, isPlaying = true))
        assertNull(playback.follow(isVisible = true, isPlaying = false))
    }

    @Test fun `nothing starts by itself with less motion`() {
        assertNull(Playback(isAutomatic = true, movesLess = true).follow(isVisible = true, isPlaying = false))
    }

    @Test fun `a time has hours only when it needs them`() {
        assertEquals(listOf("0:00", "0:09", "1:05", "1:01:01"), listOf(-1L, 9_999L, 65_000L, 3_661_000L).map(::clock))
    }

    @Test fun `a video keeps its shape`() {
        assertEquals(1f to 0.5f, stretch(video = 2f, box = 1f, covers = false))
        assertEquals(2f to 1f, stretch(video = 2f, box = 1f, covers = true))
        assertEquals(0.5f to 1f, stretch(video = 1f, box = 2f, covers = false))
        assertEquals(1f to 2f, stretch(video = 1f, box = 2f, covers = true))
        assertEquals(1f to 1f, stretch(video = 0f, box = 2f, covers = true))
    }
}
