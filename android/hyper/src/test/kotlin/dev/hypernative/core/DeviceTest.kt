package dev.hypernative.core

import java.net.URI
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Test

/** The same tests as DeviceTests.swift. */
class DeviceTest {
    private var device = Device("2.1.0", "45", "Europe/Paris", listOf("fr-CA", "en"))
    private val server = FakeServer()
    private val storage = MemoryStorage()
    private val headers = mutableListOf<Map<String, String>>()

    private suspend fun CoroutineScope.start(): HyperApp {
        val app = HyperApp(
            home = URI("http://shop.test/"), inputs = emptyMap(), catalogs = listOf("core/1"), scope = this,
            transport = { headers += it.headers; server.send(it) },
            cache = ScreenCache(storage), device = { device },
        )
        app.start()
        return app
    }

    @Test fun everyRequestSaysWhatItComesFrom() = runBlocking {
        server.on("GET /", "<app href=\"/home\"/>")
        server.on("GET /home", "<screen title=\"Home\"/>")
        val app = start()
        app.perform(Element.parse("<button post=\"/x\"/>".toByteArray()), app.visibleScreen!!)
        assertEquals(3, headers.size)
        for (sent in headers) {
            assertEquals("android; version=\"2.1.0\"; build=\"45\"", sent["Hyper-Client"])
            assertEquals("Europe/Paris", sent["Hyper-Time-Zone"])
            assertEquals("fr-CA, en;q=0.9", sent["Accept-Language"])
        }
    }

    @Test fun nothingUnsafeGetsIntoAHeader() {
        assertEquals(mapOf("Hyper-Client" to "android; version=\"1\""), Device("1\"\n\\é", "").headers("android"))
    }

    @Test fun aCopyForAnotherTimeZoneOrLanguageIsNotShown() = runBlocking {
        val times = mapOf("cache-control" to "max-age=60")
        server.on("GET /", "<app href=\"/home\"/>", headers = times)
        server.on("GET /home", "<screen title=\"Home\"/>", headers = times)
        start()
        start()
        assertEquals(2, server.requests.size)
        device = device.copy(timeZone = "Asia/Tokyo")
        start()
        assertEquals(4, server.requests.size)
        device = device.copy(languages = listOf("en"))
        val app = start()
        assertEquals(6, server.requests.size)
        // Also while the app runs.
        device = device.copy(timeZone = "Europe/Paris")
        app.perform(Element.parse("<item get=\"/home\"/>".toByteArray()), app.visibleScreen!!)
        assertEquals(7, server.requests.size)
    }
}
