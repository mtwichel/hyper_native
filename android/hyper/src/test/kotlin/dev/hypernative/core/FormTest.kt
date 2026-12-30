package dev.hypernative.core

import java.net.URI
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Test

/** The same rules as forms.test.ts, FormTests.swift and forms_test.dart. */
class FormTest {
    private val server = FakeServer()
    private lateinit var app: HyperApp

    /** An app with one screen. */
    private fun test(screen: String, block: suspend CoroutineScope.() -> Unit) = runBlocking {
        server.on("GET /", "<app href=\"/form\"/>")
        server.on("GET /form", screen)
        app = HyperApp(
            home = URI("http://shop.test/"), transport = server,
            inputs = mapOf("text-field" to { "" }, "toggle" to { "false" }, "hidden" to { "" }),
            catalogs = listOf("core/1"), scope = this, cache = ScreenCache(MemoryStorage()),
        )
        app.start()
        block()
    }

    private val visible get() = app.visibleScreen!!
    private fun find(id: String) = visible.content!!.first { it.id == id }!!
    private fun named(name: String) = visible.content!!.first { it["name"] == name }!!
    private suspend fun tap(id: String) = app.tap(find(id), visible).join()

    @Test fun aHiddenValueIsSentAndAnUpdateCanChangeIt() = test(
        """<screen><form post="/save"><list><hidden id="version" name="version" value="7"/><text-field name="name"/></list>
        <button id="save" submit=""/></form></screen>""",
    ) {
        server.on("POST /save", "<update target=\"#version\" value=\"8\"/>")
        tap("save")
        tap("save")
        assertEquals(listOf("POST /save version=7&name=", "POST /save version=8&name="), server.requests.drop(2))
        assertFalse("version" in app.save()!!)
    }
}
