package dev.hypernative.core

import dev.hypernative.ui.phoneText
import java.io.File
import org.json.JSONArray
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Test

/** PhoneTests.swift, phone_test.dart and phone.test.ts have the same, with the same cases. */
class PhoneTest {
    private val cases = JSONObject(File("../../web/test/phone-cases.json").readText())
    private fun rows(name: String) = cases.getJSONArray(name).run {
        (0 until length()).map { row -> (get(row) as JSONArray).let { each -> (0 until each.length()).map(each::getString) } }
    }

    @Test fun aNumberIsFormattedForItsCountryAndSentInOneForm() {
        for ((country, marked, looks, sent) in rows("typed")) {
            val text = marked.replace("|", "")
            val (shown, cursor) = Phone.format(text, marked.indexOf("|"), country)
            assertEquals(looks, shown.take(cursor) + "|" + shown.drop(cursor))
            assertEquals("$country $marked", sent, Phone.sent(text, country))
            assertEquals(sent, Phone.sent(sent, country))
        }
    }

    @Test fun aNumberFromTheServerLooksAsPeopleInTheCountryWriteIt() {
        for ((country, value, looks) in rows("shown")) {
            assertEquals(looks, Phone.shown(value, country))
            assertEquals(value, Phone.sent(looks, country))
        }
    }

    @Test fun noEditLosesOrMovesADigit() {
        var seed = 7L
        fun random(below: Int): Int {
            seed = seed * 48271 % 2147483647
            return (seed % below).toInt()
        }
        val pieces = listOf("0", "1", "2", "5", "7", "9", "44", "+", "+1", " ", "-", "(0)", "a", "555-0123", "\u0665")
        for (country in listOf("US", "GB", "DE", "BR", "JP", "AU", "XX", "")) {
            var text = ""
            var cursor = 0
            // What was typed, never formatted.
            var plain = ""
            repeat(500) {
                // Mostly at the cursor, as when typing fast.
                var start = if (random(4) > 0) cursor else random(text.length + 1)
                var end = start
                if (random(3) == 0) {
                    if (random(2) > 0) start = maxOf(0, start - 1) else end = minOf(text.length, start + random(6))
                }
                val added = if (random(4) > 0) pieces[random(pieces.size)] else ""
                val from = Phone.digits(text.take(start)).length
                val to = Phone.digits(text.take(end)).length
                plain = Phone.digits(plain.take(from) + added + plain.drop(to))
                val typed = text.take(start) + added + text.drop(end)
                val result = Phone.format(typed, start + added.length, country)
                assertEquals("$country $typed", plain, Phone.digits(result.first))
                assertEquals(Phone.digits(typed.take(start + added.length)), Phone.digits(result.first.take(result.second)))
                assertEquals(result.first, Phone.format(result.first, result.second, country).first)
                text = if (plain.length > 18) "" else result.first
                cursor = if (plain.length > 18) 0 else result.second
                if (text.isEmpty()) plain = ""
            }
        }
    }

    /** The field holds the digits, and Compose asks where the cursor is in what it draws. */
    @Test fun theCursorStaysAtItsDigit() {
        val phone = phoneText("2125550123", "US")
        assertEquals("(212) 555-0123", phone.text.text)
        assertEquals(listOf(0, 2, 3, 4, 7, 8, 9, 11, 12, 13, 14), (0..10).map { phone.offsetMapping.originalToTransformed(it) })
        for (digits in listOf("", "+", "2125550123", "+442079460958", "07400123456")) {
            val each = phoneText(digits, "GB")
            for (at in 0..digits.length) assertEquals(at, each.offsetMapping.transformedToOriginal(each.offsetMapping.originalToTransformed(at)))
            for (at in 0..each.text.length) assert(each.offsetMapping.transformedToOriginal(at) in 0..digits.length)
        }
    }
}
