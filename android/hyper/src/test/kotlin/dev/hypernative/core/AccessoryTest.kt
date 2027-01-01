package dev.hypernative.core

import java.net.URI
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNotSame
import org.junit.Assert.assertNull
import org.junit.Assert.assertSame
import org.junit.Assert.assertTrue
import org.junit.Test

/** The same as AccessoryTests.swift. */
class AccessoryTest {
    private val server = FakeServer()
    private val storage = MemoryStorage()
    private lateinit var app: HyperApp
    private val player = "<player id=\"player\" song=\"Blue\" get=\"/playing\" open=\"sheet\"/>"

    init {
        server.on("GET /", shell())
        server.on(
            "GET /home",
            """
            <screen title="Home">
              <button id="play" post="/play"/><button id="next" post="/next"/><button id="stop" post="/stop"/>
              <button id="ask" post="/ask"/><button id="item" get="/item" open="push"/><button id="leave" post="/leave"/>
            </screen>
            """.trimIndent(),
        )
        server.on("GET /item", "<screen title=\"Item\"/>")
        server.on("GET /more", "<screen title=\"More\"/>")
        server.on("GET /playing", "<screen title=\"Playing\"><button id=\"pause\" post=\"/next\"/></screen>")
        server.on("POST /play", "<update target=\"#now\" swap=\"inner\">$player</update>")
        server.on("POST /next", "<update target=\"#player\" song=\"Green\"/>")
        server.on("POST /stop", "<update target=\"#now\" swap=\"inner\"/>")
        server.on("POST /ask", "<update target=\"#now\" swap=\"inner\"><button id=\"cancel\" confirm=\"Sure?\" post=\"/lost\"/></update>")
        server.on("POST /leave", "<app href=\"/welcome\"/>")
        server.on("GET /welcome", "<screen title=\"Welcome\"/>")
    }

    private fun shell(inside: String = "") = """
        <app>
          <tab id="home" title="Home" href="/home"/><tab id="more" title="More" href="/more"/>
          <accessory id="now">$inside</accessory>
        </app>
    """.trimIndent()

    private fun test(block: suspend CoroutineScope.() -> Unit) = runBlocking {
        app = HyperApp(
            home = URI("http://shop.test/"), transport = server, inputs = emptyMap(), catalogs = listOf("core/1"),
            scope = this, cache = ScreenCache(storage),
        )
        app.start()
        block()
    }

    private suspend fun tap(id: String) = app.tap(app.visibleScreen!!.content!!.first { it.id == id }!!, app.visibleScreen!!).join()
    private val shown get() = app.accessory?.content?.children.orEmpty()
    private val title get() = app.visibleScreen!!.title

    @Test fun itIsFilledChangedAndEmptied() = test {
        assertEquals(emptyList<Element>(), shown.drawn())
        tap("play")
        assertEquals("Blue", shown.single()["song"])
        tap("next")
        assertEquals("Green", shown.single()["song"])
        tap("stop")
        assertEquals(emptyList<Element>(), shown.drawn())
    }

    @Test fun itStaysTheSameThroughPushesAndChangesOfTab() = test {
        tap("play")
        val (screen, element) = app.accessory to shown.single()
        tap("item")
        assertEquals("Item", title)
        app.select("more").join()
        assertEquals("More", title)
        assertSame(screen, app.accessory)
        assertSame(element, shown.single())
    }

    @Test fun whatItOpensBelongsToTheVisibleScreen() = test {
        tap("play")
        app.select("more").join()
        app.tap(shown.single(), app.accessory!!).join()
        assertEquals("Playing", title)
        assertEquals("Playing", app.tabs[1].layer.presented?.root?.title)
        assertNull(app.tabs[0].layer.presented)
        tap("pause")
        assertEquals("Green", shown.single()["song"])
    }

    @Test fun itsQuestionsAndErrorsShowOnTheVisibleScreen() = test {
        tap("ask")
        tap("item")
        app.tap(shown.single(), app.accessory!!).join()
        val question = app.visibleScreen!!.confirming!!
        assertEquals("Sure?", question.question?.title)
        assertTrue("POST /lost" !in server.requests)
        app.confirm(question, app.visibleScreen!!).join()
        assertTrue("POST /lost" in server.requests)
        assertEquals("Item", title)
        assertNotEquals(null, app.visibleScreen!!.errorMessage)
    }

    @Test fun signingInOrOutClearsIt() = test {
        tap("play")
        tap("leave")
        assertEquals("Welcome", title)
        assertNull(app.accessory)
    }

    @Test fun anotherAppShellHasAnotherOne() = test {
        tap("play")
        val old = app.accessory
        server.on("POST /leave", shell(player))
        tap("leave")
        assertNotSame(old, app.accessory)
        assertEquals("Blue", shown.single()["song"])
    }

    @Test fun aNewerShellThanTheCopySaysWhatIsInIt() {
        server.on("GET /", shell(player), headers = mapOf("cache-control" to "max-age=0, stale-while-revalidate=600"))
        test { assertEquals("Blue", shown.single()["song"]) }
        server.on("GET /", shell(player.replace("Blue", "Red")))
        test { assertEquals("Red", shown.single()["song"]) }
    }
}
