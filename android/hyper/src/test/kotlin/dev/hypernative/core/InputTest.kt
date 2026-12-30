package dev.hypernative.core

import org.junit.Assert.assertEquals
import org.junit.Test

class InputTest {
    @Test fun maximumLength() {
        assertEquals("abcd", "abcd".limited(null, old = ""))
        assertEquals("abc", "abcd".limited(3, old = ""))
        assertEquals("abc", "xabc".limited(3, old = "abc"))
        assertEquals("abcd", "abcd".limited(3, old = "abcde"))
        assertEquals("ab", "ab\uD83D\uDE00".limited(3, old = ""))
    }
}
