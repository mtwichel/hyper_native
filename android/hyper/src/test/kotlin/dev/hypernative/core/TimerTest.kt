package dev.hypernative.core

import java.net.URI
import kotlin.time.Duration.Companion.seconds
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Test

/** The same tests as TimerTests.swift. */
class TimerTest {
    private val server = FakeServer()
    private lateinit var app: HyperApp
    private var time = 1_000_000_000L

    private fun test(block: suspend CoroutineScope.() -> Unit) = runBlocking {
        server.on("GET /", """<app href="/home"/>""")
        server.on("GET /home", """<screen title="Home"><text id="t" post="/late" trigger="after 20s">Soon</text></screen>""")
        server.on("GET /other", """<screen title="Other"/>""")
        server.on("POST /late", "")
        server.on("POST /new", """<update target="#t"><text id="t" post="/late" trigger="after 20s">New</text></update>""")
        server.on("POST /gone", """<update target="#t" swap="delete"/>""")
        app = HyperApp(
            home = URI("http://shop.test/"), inputs = emptyMap(), catalogs = listOf("core/1"), scope = this,
            transport = server, cache = ScreenCache(MemoryStorage(), now = { time }),
        )
        app.components = setOf("known")
        app.start()
        block()
    }

    private val screen get() = app.visibleScreen!!
    private val posts get() = server.requests.filter { it.startsWith("POST") }
    private fun later(seconds: Int) { time += seconds * 1000 }
    private suspend fun due() {
        app.runDue(screen)
        delay(10)
    }
    private fun parse(xml: String) = Element.parse(xml.toByteArray())
    private suspend fun perform(xml: String) = app.perform(parse(xml), screen)

    @Test fun itFiresOnceThatLongAfterItArrived() = test {
        assertEquals(20.seconds, app.untilDue(screen))
        later(19)
        due()
        assertEquals(emptyList<String>(), posts)
        assertEquals(1.seconds, app.untilDue(screen))
        later(1)
        due()
        due()
        assertEquals(listOf("POST /late"), posts)
        assertNull(app.untilDue(screen))
    }

    @Test fun aNewElementWithTheSameIdStartsAgain() = test {
        later(15)
        perform("""<button post="/new"/>""")
        later(15)
        due()
        assertEquals(listOf("POST /new"), posts)
        later(5)
        due()
        assertEquals(listOf("POST /new", "POST /late"), posts)
    }

    @Test fun oneThatHasGoneDoesNothing() = test {
        perform("""<button post="/gone"/>""")
        assertNull(app.untilDue(screen))
        later(30)
        due()
        assertEquals(listOf("POST /gone"), posts)
    }

    @Test fun oneOnAClosedScreenDoesNothingAndOneUnderAnotherScreenWaits() = test {
        val home = screen
        perform("""<button get="/other"/>""")
        later(30)
        assertNull(app.untilDue(home))
        app.runDue(home)
        delay(10)
        assertEquals(emptyList<String>(), posts)
        app.setPath(emptyList(), app.single!!).join()
        assertEquals(0.seconds, app.untilDue(home))
        due()
        assertEquals(listOf("POST /late"), posts)

        server.on("GET /other", """<screen title="Other"><text post="/late" trigger="after 20s"/></screen>""")
        perform("""<button get="/other"/>""")
        val other = screen
        app.setPath(emptyList(), app.single!!).join()
        later(30)
        app.runDue(other)
        delay(10)
        assertEquals(1, posts.size)
    }

    @Test fun aFallbackCountsOnlyWhereItIsDrawn() = test {
        server.on(
            "GET /other",
            """<screen><known><fallback><text post="/a" trigger="after 5s"/></fallback></known><odd><fallback><text post="/b" trigger="after 5s"/></fallback></odd></screen>""",
        )
        perform("""<button get="/other"/>""")
        later(5)
        due()
        assertEquals(listOf("POST /b"), posts)
    }

    @Test fun theWordsOfTheTrigger() {
        fun element(trigger: String) = parse("""<text get="/a" trigger="$trigger"/>""")
        assertEquals(Trigger.After(20.0), element("after 20s").trigger)
        assertFalse(element("after 1.5s").isTappable)
        for (odd in listOf("after", "after 20", "after 0.1s", "after -5s")) assertNull(element(odd).trigger)
    }

    @Test fun aCountdownSendsItsRequestOnceAtZero() = test {
        server.on("GET /other", """<screen><countdown id="c" seconds="90" post="/late"/></screen>""")
        server.on("POST /more", """<update target="#c" seconds="120"/>""")
        perform("""<button get="/other"/>""")
        val countdown = screen.content!!.first { it.tag == "countdown" }!!
        fun left() = TimeLeft(screen.timers[countdown.uid]!!.at - app.now()).seconds
        assertFalse(countdown.isTappable)
        later(60)
        assertEquals(30, left())
        // More time from the server.
        perform("""<button post="/more"/>""")
        later(119)
        due()
        assertEquals(listOf("POST /more"), posts)
        // Also if the app was away far longer.
        later(5000)
        assertEquals(0, left())
        due()
        due()
        assertEquals(listOf("POST /more", "POST /late"), posts)
    }

    @Test fun theWordsOfACountdown() {
        val times = listOf(-3000L, 0, 400, 1000, 59_200, 90_000, 3_723_000).map(::TimeLeft)
        assertEquals(listOf("0:00", "0:00", "0:01", "0:01", "1:00", "1:30", "1:02:03"), times.map { it.clock })
        assertEquals(
            listOf("0 seconds", "0 seconds", "1 second", "1 second", "1 minute", "1 minute 30 seconds", "1 hour 2 minutes"),
            times.map { it.spoken(HyperWords()) },
        )
        for (odd in listOf("", "soon", "-1", "NaN")) assertNull(parse("""<countdown seconds="$odd"/>""").delay)
    }
}
