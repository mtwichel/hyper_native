package dev.hypernative.core

import java.net.URI
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Test

class InputTest {
    private val server = FakeServer()
    private lateinit var app: HyperApp
    private val screen get() = app.visibleScreen!!
    private val input get() = screen.content!!.first { it["name"] != null }!!

    /** Opens a screen with these inputs. */
    private fun test(inputs: String, block: suspend CoroutineScope.() -> Unit) = runBlocking {
        app = HyperApp(
            home = URI("http://shop.test/"), transport = server,
            inputs = listOf("text-field", "date-field", "multi-picker").associateWith { { "" } },
            catalogs = listOf("core/1"), scope = this, saved = null, token = null, cache = ScreenCache(MemoryStorage()),
        )
        server.on("GET /", "<app href=\"/form\"/>")
        server.on("GET /form", "<screen title=\"Form\"><form id=\"f\" post=\"/send\">$inputs</form><button submit=\"f\"/></screen>")
        server.on("POST /send", "", 204)
        app.start()
        block()
    }

    private suspend fun send(): String {
        app.tap(screen.content!!.first { it.tag == "button" }!!, screen).join()
        return server.requests.last()
    }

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

    @Test fun suggestionsFromTheMarkup() =
        test("<text-field name=\"r\"><option value=\"dark\" label=\"Dark roast\"/><option value=\"Light\"/></text-field>") {
            assertEquals(listOf("dark"), input.suggestions("ROAST").map { it.value })
            assertEquals(listOf("Light"), input.suggestions("li").map { it.label })
            assertEquals(emptyList<Option>(), input.suggestions(" "))
        }

    @Test fun suggestionsFromTheServer() {
        server.on("GET /cities?city=par", "<response><option value=\"Paris\"/><option value=\"Lutetia\"/></response>")
        server.on("GET /cities?city=parx", "<response/>")
        test("<text-field name=\"city\" get=\"/cities\" target=\"this\" swap=\"inner\"/>") {
            app.enter("par", input, screen)
            delay(50)
            assertEquals(listOf("Paris", "Lutetia"), input.suggestions("par").map { it.value })
            val count = server.requests.size
            app.choose(Option("Paris", "Paris"), input, screen)
            delay(50)
            assertEquals("Paris", app.value(input, screen))
            assertEquals(count, server.requests.size)
            app.enter("parx", input, screen)
            delay(50)
            assertEquals(emptyList<Option>(), input.options)
            assertEquals("POST /send city=parx", send())
        }
    }

    @Test fun severalChoices() =
        test("<multi-picker name=\"x\" value=\"oat&#10;soy\" custom=\"true\"><option value=\"oat\" label=\"Oat milk\"/></multi-picker>") {
            assertEquals("POST /send x=oat&x=soy", send())
            assertEquals("Sugar", input.customValue(" Sugar ", listOf("oat")))
            assertEquals(null, input.customValue("oat MILK", emptyList()))
            assertEquals(null, input.customValue("sugar", listOf("Sugar")))
            app.enter("", input, screen)
            assertEquals("POST /send", send())
        }

    @Test fun aPhoneNumberIsSentInOneForm() = test("<text-field name=\"p\" kind=\"phone\" country=\"GB\" value=\"020 7946 0958\"/>") {
        assertEquals("POST /send p=%2B442079460958", send())
        app.enter("+1 212 555 0123", input, screen)
        assertEquals("+12125550123", app.value(input, screen))
        assertEquals("POST /send p=%2B12125550123", send())
    }
}
