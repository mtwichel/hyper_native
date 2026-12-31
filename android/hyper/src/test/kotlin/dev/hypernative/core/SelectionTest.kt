package dev.hypernative.core

import java.net.URI
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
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
}
