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

    @Test fun localDatesAndTimes() {
        fun again(kind: DateKind, text: String) = kind.format(kind.parse(text)!!)
        assertEquals("2028-02-29", again(DateKind.Date, "2028-02-29"))
        assertEquals("08:05", again(DateKind.Time, "08:05:30"))
        assertEquals("2027-01-10T18:00", again(DateKind.DateTime, "2027-01-10T18:00"))
        for (text in listOf("2027-02-30", "10/01/2027", "", "2027-01-10T18:00", null)) assertEquals(null, DateKind.Date.parse(text))
        assertEquals(null, DateKind.Time.parse("24:00"))
        assertEquals(DateKind.Date, DateKind.of("nope"))
        val late = DateKind.Time.parse("19:00")!!
        assertEquals("18:00", DateKind.Time.format(DateKind.Time.clamp(late, "08:00", "18:00")))
    }
}
