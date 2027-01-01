package dev.hypernative.core

import java.net.URI
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.yield
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Test

/** The same as EventTests.swift. */
class EventTest {
    private val server = FakeServer()
    private val storage = MemoryStorage()
    private val events = mutableListOf<HyperEvent>()
    private lateinit var app: HyperApp

    init {
        server.on("GET /", "<app><tab id=\"home\" title=\"Home\" href=\"/home\"/><tab id=\"more\" title=\"More\" href=\"/more\"/></app>")
        server.on(
            "GET /home",
            """
            <screen title="Home">
              <button id="open" get="/item?from=home" open="push"/>
              <form id="find" get="/results" open="push"><text-field name="q"/><button id="go" submit=""/></form>
              <form id="save" post="/save"><text-field name="secret"/></form>
              <button id="send" submit="save"/>
              <button id="copy" copy="K7"/>
              <button id="lost" get="/lost" open="push"/>
              <button id="again" get="/item" open="replace"/>
              <button id="live" get="/live" target="this" trigger="every 5s"/>
              <countdown id="over" seconds="0" get="/over" target="this"/>
            </screen>
            """.trimIndent(),
        )
        server.on("GET /item?from=home", "<screen title=\"Item\"><button id=\"done\" close=\"screen\"/></screen>")
        server.on("GET /item", "<screen title=\"Item\"/>")
        server.on("GET /results?q=hush", "<screen title=\"Results\"/>")
        server.on("GET /more", "<screen title=\"More\"/>")
        server.on("POST /save", "", status = 204)
    }

    private fun newApp(scope: CoroutineScope) = HyperApp(
        home = URI("http://shop.test/"), transport = server, inputs = mapOf("text-field" to { "" }), catalogs = listOf("core/1"),
        scope = scope, cache = ScreenCache(storage), onEvent = { events += it },
    )

    private fun test(block: suspend CoroutineScope.() -> Unit) = runBlocking {
        app = newApp(this)
        app.start()
        block()
    }

    /** What happened since the last time, as short lines. */
    private suspend fun told(): List<String> {
        repeat(5) { yield() }
        return events.map { event ->
            listOfNotNull(event.kind.name.lowercase(), event.method, event.url.toString().removePrefix("http://shop.test"), event.status, event.id)
                .joinToString(" ")
        }.also { events.clear() }
    }

    private fun find(id: String) = app.visibleScreen!!.content!!.first { it.id == id }!!
    private suspend fun tap(id: String) = app.tap(find(id), app.visibleScreen!!).join()

    @Test fun aScreenIsToldAboutWhenItShowsAlsoByGoingBackAndInAnotherTab() = test {
        assertEquals(listOf("screen /home 200"), told())
        tap("open")
        assertEquals(listOf("control GET /item open", "screen /item 200"), told())
        app.setPath(emptyList(), app.tabs[0].layer).join()
        assertEquals(listOf("screen /home 200"), told())
        app.select("more").join()
        app.select("home").join()
        assertEquals(listOf("screen /more 200", "screen /home 200"), told())
        app.load(app.visibleScreen!!)
        assertEquals(emptyList<String>(), told())
        tap("again")
        assertEquals(listOf("control GET /item again", "screen /item 200"), told())
    }

    @Test fun aControlIsToldAboutWhenTheUserUsedIt() = test {
        told()
        tap("copy")
        tap("send")
        assertEquals(listOf("control /home copy", "control POST /save send"), told())
        app.poll(find("live"), app.visibleScreen!!).join()
        assertEquals(listOf("failure GET /live 404"), told())
        app.runDue(app.visibleScreen!!)
        assertEquals(listOf("failure GET /over 404"), told())
        tap("open")
        told()
        tap("done")
        assertEquals(listOf("control /item done", "screen /home 200"), told())
    }

    @Test fun valuesOfFormsAreLeftOut() = test {
        told()
        app.enter("hush", find("find").first { it.tag == "text-field" }!!, app.visibleScreen!!)
        tap("go")
        assertEquals("GET /results?q=hush", server.requests.last())
        assertEquals(listOf("control GET /results go", "screen /results 200"), told())
        app.setPath(emptyList(), app.tabs[0].layer).join()
        server.on("GET /results?q=hush", "", status = 500)
        tap("go")
        val last = events.toList()
        assertEquals(listOf("screen /home 200", "control GET /results go", "failure GET /results 500"), told())
        assertFalse("hush" in last.toString())
    }

    @Test fun aFailedRequestIsToldAboutWithItsStatusIfItGotOne() = test {
        told()
        server.on("POST /save", "", status = 503)
        tap("send")
        assertEquals(listOf("control POST /save send", "failure POST /save 503"), told())
        server.isDown = true
        tap("send")
        assertEquals(listOf("control POST /save send", "failure POST /save"), told())
        server.isDown = false
        server.on("POST /save", "<oops")
        tap("send")
        assertEquals(listOf("control POST /save send", "failure /save 200"), told())
        tap("lost")
        assertEquals(listOf("control GET /lost lost", "failure GET /lost 404"), told())
    }

    // Not on the web, where the browser keeps the copies.

    @Test fun aCopyIsToldAboutWithoutAStatus() = runBlocking {
        server.on("GET /", "<app href=\"/home\"/>", headers = mapOf("cache-control" to "max-age=60"))
        server.on("GET /home", "<screen title=\"Home\"/>", headers = mapOf("cache-control" to "max-age=60"))
        app = newApp(this)
        app.start()
        told()
        app = newApp(this)
        app.start()
        assertEquals(listOf("screen /home"), told())
    }
}
