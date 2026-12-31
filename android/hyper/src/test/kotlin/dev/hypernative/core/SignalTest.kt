package dev.hypernative.core

import java.net.URI
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

/** The same as SignalTests.swift. */
class SignalTest {
    private val url = URI("http://shop.test/")

    private fun signal(vararg headers: Pair<String, String>) = Signal.of(Response(200, url, mapOf(*headers), ByteArray(0)))

    @Test fun anAnswerAsksForAHapticASoundBothOrNeither() {
        assertEquals(Signal(Signal.Haptic.Success, "paid"), signal("hyper-haptic" to "success", "hyper-sound" to "paid"))
        assertEquals(Signal(null, "paid"), signal("hyper-haptic" to "earthquake", "hyper-sound" to "paid"))
        assertNull(signal("hyper-haptic" to "earthquake"))
        assertNull(signal())
    }

    @Test fun onlyTheAnswerToAControlCounts() = runBlocking {
        val server = FakeServer()
        val given = mutableListOf<Signal>()
        server.on("GET /", "<app href=\"/home\"/>")
        server.on("GET /home", "<screen title=\"Home\"/>", headers = mapOf("hyper-haptic" to "error"))
        server.on("POST /pay", "", status = 204, headers = mapOf("hyper-haptic" to "warning", "hyper-sound" to "paid"))
        val app = HyperApp(
            home = url, transport = server, inputs = emptyMap(), catalogs = listOf("core/1"), scope = this,
            cache = ScreenCache(MemoryStorage()), signal = { given += it },
        )
        app.start()
        assertEquals(emptyList<Signal>(), given)
        app.tap(Element.parse("<button post=\"/pay\"/>".toByteArray()), app.visibleScreen!!).join()
        assertEquals(listOf(Signal(Signal.Haptic.Warning, "paid")), given)
    }
}
