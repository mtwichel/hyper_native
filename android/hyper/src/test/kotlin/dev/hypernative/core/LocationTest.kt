package dev.hypernative.core

import java.net.URI
import java.util.Locale
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** The same tests as LocationTests.swift. */
class LocationTest {
    private val server = FakeServer()
    private val headers = mutableListOf<Map<String, String>>()
    private lateinit var app: HyperApp
    private var answer: Location = Location.Granted(52.3702157, 4.8951679, 12.4)

    /** Whether each question was for the exact place. */
    private val asked = mutableListOf<Boolean>()
    private var during: suspend () -> Unit = {}

    private fun test(block: suspend CoroutineScope.() -> Unit) = runBlocking {
        server.on("GET /", """<app href="/home"/>""")
        server.on(
            "GET /home",
            """<screen title="Home"><form id="f"><text-field name="q" value="tea"/></form><text id="shops" get="/shops" ask="location" trigger="appear" target="this"/></screen>""",
        )
        server.on("GET /other", """<screen title="Other"/>""")
        server.on("POST /near", "")
        server.on("GET /shops", "<text>Here</text>")
        app = HyperApp(
            home = URI("http://shop.test/"), inputs = mapOf("text-field" to { "" }), catalogs = listOf("core/1"), scope = this,
            transport = { headers += it.headers; server.send(it) }, cache = ScreenCache(MemoryStorage()),
            locate = {
                asked += it
                during()
                answer
            },
        )
        app.start()
        block()
    }

    private suspend fun perform(xml: String) = app.perform(Element.parse(xml.toByteArray()), app.visibleScreen!!)
    private val sent get() = headers.last()["Hyper-Location"]

    @Test fun thePlaceGoesAlongInAHeaderToAboutAKilometer() = test {
        during = { assertEquals(1, app.visibleScreen!!.busy.size) }
        perform("""<button post="/near" ask="location" submit="f"/>""")
        assertEquals(listOf(false), asked)
        assertEquals("granted; latitude=52.37; longitude=4.90; accuracy=812", sent)
        // Not in the address or the form.
        assertEquals("POST /near q=tea", server.requests.last())
        assertTrue(app.visibleScreen!!.busy.isEmpty())
        // Only that request has it.
        perform("""<button post="/near"/>""")
        assertNull(sent)
    }

    @Test fun anAppCanAskForTheExactPlace() = test {
        val language = Locale.getDefault()
        // Where a comma would come before the decimals.
        Locale.setDefault(Locale.GERMANY)
        perform("""<button get="/shops" target="#shops" ask="precise-location"/>""")
        Locale.setDefault(language)
        assertEquals(listOf(true), asked)
        assertEquals("granted; latitude=52.370216; longitude=4.895168; accuracy=12", sent)
        assertEquals("GET /shops", server.requests.last())
    }

    @Test fun theServerHearsThatTheUserRefusedOrThatTheDeviceCantTell() = test {
        for ((why, text) in listOf(Location.Denied to "denied", Location.Unavailable to "unavailable")) {
            answer = why
            perform("""<button post="/near" ask="location"/>""")
            assertEquals(text, sent)
        }
    }

    @Test fun nothingAsksButWhatTheUserDoes() = test {
        val count = server.requests.size
        val screen = app.visibleScreen!!
        app.perform(screen.content!!.first { it.id == "shops" }!!, screen)
        for (trigger in listOf("appear", "every 5s", "after 5s")) perform("""<text post="/near" ask="location" trigger="$trigger"/>""")
        // The position would have to be in the address of the screen.
        perform("""<button get="/other" ask="location"/>""")
        assertEquals(emptyList<Boolean>(), asked)
        assertEquals(count, server.requests.size)
    }

    @Test fun nothingIsSentOnceTheScreenHasClosed() = test {
        perform("""<button get="/other"/>""")
        during = { app.setPath(emptyList(), app.single!!).join() }
        perform("""<button post="/near" ask="location"/>""")
        assertEquals(listOf(false), asked)
        assertFalse("POST /near" in server.requests)
    }
}
