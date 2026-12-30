package dev.hypernative.core

import dev.hypernative.ui.HyperController
import java.net.URI
import kotlin.time.Duration.Companion.seconds
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** The same tests as PushTests.swift. */
class PushTest {
    private val server = FakeServer()
    private val headers = mutableListOf<Map<String, String>>()
    private lateinit var app: HyperApp

    /** What the push service has given, and what the user would answer. */
    private var token: String? = null
    private var answer: String? = "abc"
    private var asked = 0

    private fun CoroutineScope.newApp(canPush: Boolean = true): HyperApp {
        val push: suspend (Boolean) -> String? = { mayAsk ->
            if (mayAsk) {
                asked++
                token = answer
            }
            token
        }
        return HyperApp(
            home = URI("http://shop.test/"), inputs = emptyMap(), catalogs = listOf("core/1"), scope = this,
            transport = { headers += it.headers; server.send(it) },
            push = push.takeIf { canPush }, cache = ScreenCache(MemoryStorage()),
        )
    }

    private fun test(block: suspend CoroutineScope.() -> Unit) = runBlocking {
        server.on("GET /", """<app href="/home" push="/devices"/>""")
        server.on("GET /home", """<screen title="Home"><text id="state" tone="secondary"/></screen>""")
        server.on("POST /devices", """<update target="#state" tone="success"/>""")
        app = newApp()
        block()
    }

    private fun parse(xml: String) = Element.parse(xml.toByteArray())
    private suspend fun perform(xml: String) = app.perform(parse(xml), app.visibleScreen!!)
    private suspend fun settled() = delay(20)
    private val posts get() = server.requests.filter { it.startsWith("POST") }

    @Test fun aControlAsksAndTheServerGetsTheToken() = test {
        app.start()
        settled()
        assertEquals(0, asked)
        assertEquals(emptyList<String>(), posts)
        perform("""<button ask="push"/>""")
        assertEquals(1, asked)
        assertEquals(listOf("POST /devices token=abc&permission=granted"), posts)
        assertEquals("success", app.visibleScreen!!.content!!.children.first { it.id == "state" }["tone"])
        assertTrue(app.visibleScreen!!.busy.isEmpty())
        assertTrue(parse("""<button ask="push"/>""").isTappable)
    }

    @Test fun theServerHearsThatTheUserRefused() = test {
        answer = null
        app.start()
        perform("""<button ask="push"/>""")
        assertEquals(listOf("POST /devices permission=denied"), posts)
    }

    @Test fun aResponseCanAsk() = test {
        server.on("POST /orders", "", headers = mapOf("hyper-ask" to "push", "nav-open" to "push /home"))
        app.start()
        perform("""<button post="/orders"/>""")
        assertEquals(1, asked)
        assertEquals(
            listOf("POST /orders", "GET /home", "POST /devices token=abc&permission=granted"), server.requests.drop(2),
        )
    }

    @Test fun aTokenIsSentAtTheStartAndAgainWhenItChanges() = test {
        token = "abc"
        val controller = HyperController()
        controller.attach(app)
        app.start()
        settled()
        controller.pushTokenChanged()
        settled()
        assertEquals(listOf("POST /devices token=abc&permission=granted"), posts)
        token = "def"
        controller.pushTokenChanged()
        settled()
        assertEquals("POST /devices token=def&permission=granted", posts.last())
        // The user has turned them off in the settings.
        token = null
        app.comeBack(1.seconds)
        settled()
        assertEquals("POST /devices token=def&permission=denied", posts.last())
        assertEquals(0, asked)
        assertEquals(3, posts.size)
    }

    @Test fun whatDidNotArriveIsSentAgain() = test {
        token = "abc"
        server.on("POST /devices", "", status = 503)
        app.start()
        settled()
        assertNull(app.visibleScreen!!.errorMessage)
        app.comeBack(1.seconds)
        settled()
        assertEquals(2, posts.size)
        // Whoever asked has to know.
        perform("""<button ask="push"/>""")
        assertNotNull(app.visibleScreen!!.errorMessage)
    }

    @Test fun signingOutTellsTheServerWhichDeviceToForget() = test {
        token = "abc"
        app.start()
        settled()
        server.on("POST /sign-out", """<app href="/home"/>""")
        perform("""<button post="/sign-out"/>""")
        assertEquals("abc", headers[headers.size - 2]["Hyper-Push-Token"])
        perform("""<button post="/other"/>""")
        assertNull(headers.last()["Hyper-Push-Token"])
        settled()
        assertEquals(1, posts.count { "devices" in it })
        // Someone else signs in.
        server.on("POST /sign-in", """<app href="/home" push="/devices"/>""")
        perform("""<button post="/sign-in"/>""")
        settled()
        assertEquals(2, posts.count { "devices" in it })
    }

    @Test fun onlyAnAppWithAPushFunctionSaysThatItCan() = test {
        app.start()
        assertEquals("android; push", headers.first()["Hyper-Client"])
        app = newApp(canPush = false)
        app.start()
        perform("""<button ask="push"/>""")
        assertEquals("android", headers.last()["Hyper-Client"])
        assertEquals(emptyList<String>(), posts)
    }
}
