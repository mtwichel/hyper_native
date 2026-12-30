package dev.hypernative.core

import java.net.URI
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

/** The same as MessageTests.swift. */
class MessageTest {
    private val server = FakeServer()
    private lateinit var app: HyperApp

    private fun test(block: suspend CoroutineScope.() -> Unit) = runBlocking {
        app = HyperApp(
            home = URI("http://shop.test/"), transport = server, inputs = emptyMap(), catalogs = listOf("core/1"),
            scope = this, cache = ScreenCache(MemoryStorage()),
        )
        server.on("GET /", "<app href=\"/home\"/>")
        server.on("GET /home", "<screen title=\"Home\"><button id=\"open\" get=\"/sheet\" open=\"sheet\"/></screen>")
        server.on("GET /sheet", "<screen title=\"Sheet\"><button id=\"send\" post=\"/send\"/></screen>")
        server.on("GET /done", "<screen title=\"Done\"/>")
        app.start()
        block()
    }

    private suspend fun tap(id: String) = app.visibleScreen!!.let { screen ->
        app.tap(screen.content!!.first { it.id == id }!!, screen).join()
    }

    @Test fun aMessageHasTextInAnyScriptAndMaybeATone() {
        fun parts(header: String?) = Message.of(header)?.let { it.text to it.tone }
        assertEquals("Café 🎉\n100%+" to Message.Tone.Success, parts("success Caf%C3%A9%20%F0%9F%8E%89%0A100%25+"))
        assertEquals("Invitation sent" to null, parts("Invitation%20sent"))
        assertEquals("success" to null, parts("success"))
        assertEquals("50% off" to null, parts("50% off"))
        assertNull(parts(null))
        assertNull(parts(" "))
    }

    @Test fun aMessageOutlivesItsSheetAndTheNextScreen() = test {
        val headers = mapOf("nav-close" to "sheet", "nav-open" to "push /done", "nav-message" to "success Invitation%20sent")
        server.on("POST /send", "", status = 204, headers = headers)
        tap("open")
        tap("send")
        assertEquals("Done", app.visibleScreen?.title)
        assertEquals("Invitation sent", app.message?.text)
        app.finish(app.message!!)
        assertNull(app.message)
    }

    @Test fun aRefusalWithoutMarkupShowsItsMessage() = test {
        server.on("POST /send", "", status = 409, headers = mapOf("nav-message" to "danger Already%20invited"))
        tap("open")
        tap("send")
        assertEquals("Already invited", app.message?.text)
        assertEquals(Message.Tone.Danger, app.message?.tone)
        assertNull(app.visibleScreen?.errorMessage)
    }

    @Test fun navigationWorksOnAnErrorStatus() = test {
        server.on("POST /send", "", status = 410, headers = mapOf("nav-close" to "sheet", "nav-open" to "push /done"))
        tap("open")
        tap("send")
        assertEquals("Done", app.visibleScreen?.title)
        assertNull(app.single?.presented)
    }

    @Test fun aMessageGoesAlongWithANewApp() = test {
        server.on("POST /send", "<app href=\"/done\"/>", headers = mapOf("nav-message" to "Welcome"))
        tap("open")
        tap("send")
        assertEquals("Done", app.visibleScreen?.title)
        assertEquals("Welcome", app.message?.text)
    }

    @Test fun aQuestionCanHaveATitleAMessageAndANamedButton() {
        fun question(attributes: String) =
            Element.parse("<button label=\"Remove\" $attributes/>".toByteArray()).question?.let { listOf(it.title, it.message, it.button) }
        assertEquals(
            listOf("Sure?", "It is gone.", "Yes"),
            question("confirm-title=\"Sure?\" confirm=\"It is gone.\" confirm-label=\"Yes\""),
        )
        assertEquals(listOf("Sure?", null, "Remove"), question("confirm=\"Sure?\""))
        assertEquals(listOf("Sure?", null, "Remove"), question("confirm-title=\"Sure?\""))
        assertNull(question(""))
    }
}
