package dev.hypernative.core

import java.net.URI
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Test

/** The same rules as selection.test.ts, SelectionTests.swift and selection_test.dart. */
class SelectionTest {
    private val server = FakeServer()
    private lateinit var app: HyperApp

    /** An app with one screen. */
    private fun test(content: String, block: suspend CoroutineScope.() -> Unit) = runBlocking {
        server.on("GET /", "<app href=\"/home\"/>")
        server.on("GET /home", "<screen>$content</screen>")
        app = HyperApp(
            home = URI("http://shop.test/"), transport = server, inputs = emptyMap(),
            catalogs = listOf("core/1"), scope = this, cache = ScreenCache(MemoryStorage()),
        )
        app.start()
        block()
    }

    private val visible get() = app.visibleScreen!!
    private fun find(id: String) = visible.content!!.first { it.id == id }!!

    @Test fun anUpdateChangesWhatIsSelected() = test(
        """<chip id="a" selected="true">A</chip><card id="b" selected="false"/><item id="c" title="C"/><button id="flip" post="/flip"/>""",
    ) {
        fun selected() = listOf("a", "b", "c").map { find(it).isSelected }
        assertEquals(listOf(true, false, false), selected())
        server.on(
            "POST /flip",
            """<response><update target="#a" selected="false"/><update target="#b" selected="true"/><update target="#c" selected="true"/></response>""",
        )
        app.tap(find("flip"), visible).join()
        assertEquals(listOf(false, true, true), selected())
    }

    private val sizes =
        """<chip id="a" put="/size/a" select="true" group="size" selected="true">A</chip>
      <chip id="b" put="/size/b" select="true" group="size">B</chip><chip id="c" put="/size/c" select="true" group="size">C</chip>
      <chip id="d" put="/size/d" select="true">D</chip><chip id="n" put="/size/n" selected="false">N</chip>
      <chip id="f" get="/list/f" target="#list" select="true" group="list">F</chip>
      <chip id="g" get="/list/g" target="#list" select="true" group="list">G</chip><text id="list">All</text>"""

    /** Those that look selected. */
    private val selected get() = "abcdnfg".filter { visible.guesses.isSelected(find(it.toString())) }.uppercase()
    private val list get() = find("list").text

    private suspend fun press(id: String) {
        app.tap(find(id), visible)
        delay(5)
    }

    /** Holds the next answer to a request back until it is let go. */
    private fun hold(request: String): suspend () -> Unit {
        val held = CompletableDeferred<Unit>()
        server.during[request] = { held.await() }
        return {
            held.complete(Unit)
            delay(30)
        }
    }

    @Test fun aControlThatSelectsItselfDoesSoAtTheTapAndTheLastOneOfItsGroupNoLongerIs() = test(sizes) {
        val requests = listOf("b", "d", "n").map { "PUT /size/$it" }
        requests.forEach { server.on(it, "", 204) }
        val held = requests.map { hold(it) }
        press("b")
        assertEquals("B", selected)
        press("d")
        press("n")
        assertEquals("BD", selected)
        held.forEach { it() }
        assertEquals("BD", selected)
        press("d")
        assertEquals("B", selected)
    }

    @Test fun aFailureBringsBackWhatWasSelectedAndSaysSo() = test(sizes) {
        server.on("PUT /size/b", "", 500)
        val letGo = hold("PUT /size/b")
        press("b")
        assertEquals("B", selected)
        letGo()
        assertEquals("A", selected)
        assertNotNull(visible.errorMessage)
    }

    @Test fun whatTheServerAnswersWins() = test(sizes) {
        server.on("PUT /size/b", """<response><update target="#b" selected="false"/><update target="#c" selected="true"/></response>""")
        press("b")
        delay(30)
        assertEquals("C", selected)
    }

    @Test fun theLastOfSeveralQuickTapsCountsForTheServerToo() = test(sizes) {
        server.on("PUT /size/b", """<response><update target="#a" selected="false"/><update target="#b" selected="true"/></response>""")
        server.on("PUT /size/c", "", 204)
        val first = hold("PUT /size/b")
        val last = hold("PUT /size/c")
        press("b")
        press("c")
        assertEquals("C", selected)
        assertEquals(listOf("PUT /size/b"), server.requests.drop(2))
        first()
        assertEquals("C", selected)
        assertEquals(listOf("PUT /size/b", "PUT /size/c"), server.requests.drop(2))
        last()
        assertEquals("C", selected)
    }

    @Test fun whenTheLastOfSeveralQuickTapsFailsTheOneBeforeStays() = test(sizes) {
        server.on("PUT /size/b", "", 204)
        server.on("PUT /size/c", "", 500)
        val letGo = hold("PUT /size/b")
        press("b")
        press("c")
        letGo()
        assertEquals("B", selected)
        assertNotNull(visible.errorMessage)
    }

    @Test fun aFailureBeforeTheLastOfSeveralQuickTapsDoesNotMatter() = test(sizes) {
        server.on("PUT /size/b", "", 204)
        server.on("PUT /size/c", "", 500)
        val letGo = hold("PUT /size/c")
        press("c")
        press("b")
        letGo()
        assertEquals("B", selected)
        assertNull(visible.errorMessage)
    }

    @Test fun anAnswerThatComesAfterThatOfALaterTapIsIgnored() = test(sizes) {
        server.on("GET /list/f", """<text id="list">Only F</text>""")
        server.on("GET /list/g", """<text id="list">Only G</text>""")
        val letGo = hold("GET /list/f")
        press("f")
        press("g")
        delay(30)
        assertEquals("AG" to "Only G", selected to list)
        letGo()
        assertEquals("AG" to "Only G", selected to list)
    }
}
