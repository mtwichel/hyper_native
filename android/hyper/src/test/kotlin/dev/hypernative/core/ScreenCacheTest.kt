package dev.hypernative.core

import java.io.File
import java.net.URI
import java.nio.file.Files
import kotlin.time.Duration
import kotlin.time.Duration.Companion.milliseconds
import kotlin.time.Duration.Companion.seconds
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

private const val MOST = "max-age=0, stale-while-revalidate=100, stale-if-error=1000"

/** The same tests as ScreenCacheTests.swift, in the same order. */
class ScreenCacheTest {
    private val server = FakeServer()
    private val storage = MemoryStorage()
    private var time = 1_000_000_000L
    private var token: String? = null
    private lateinit var app: HyperApp

    private fun test(block: suspend CoroutineScope.() -> Unit) = runBlocking {
        server.on(
            "GET /",
            """<app><tab id="home" title="Home" href="/home"/><tab id="more" title="More" href="/more"/></app>""",
            headers = mapOf("cache-control" to MOST, "etag" to "\"app\""),
        )
        server.on("GET /more", """<screen title="More"/>""")
        server.on("GET /home", """<screen title="Home"><item id="open" get="/a"/></screen>""")
        page("A1", "max-age=60, stale-while-revalidate=100, stale-if-error=1000")
        restart()
        block()
    }

    /** What `/a` answers from now on. */
    private fun page(title: String, times: String, status: Int = 200) = server.on(
        "GET /a", """<screen title="$title"><text-field name="n"/><text id="t">$title</text></screen>""", status,
        mapOf("cache-control" to times, "etag" to "\"$title\"", "cache-groups" to "\"a\""),
    )

    /** Starts the app as if its process had ended. */
    private suspend fun CoroutineScope.restart(
        saved: String? = null, patience: Duration = 5.seconds, token: (suspend (Boolean) -> String?)? = null,
    ) {
        app = HyperApp(
            home = URI("http://shop.test/"), transport = server, inputs = mapOf("text-field" to { "" }),
            catalogs = listOf("core/1"), scope = this, saved = saved, token = token,
            cache = ScreenCache(storage, now = { time }), patience = patience,
        )
        app.start()
    }

    private val screen get() = app.visibleScreen!!
    private val title get() = screen.title
    private val Screen.field get() = content!!.first { it.tag == "text-field" }!!

    /** How `/a` was asked for so far. */
    private val asked get() = server.requests.filter { it.startsWith("GET /a") }
    private fun pass(seconds: Int) { time += seconds * 1000L }
    private suspend fun open() = app.tap(screen.content!!.first { it.id == "open" }!!, screen).join()
    private suspend fun back() = app.setPath(emptyList(), app.tabs[0].layer).join()
    private suspend fun reopen() {
        back()
        open()
    }
    private suspend fun perform(xml: String) = app.perform(Element.parse(xml.toByteArray()), screen)

    @Test fun aFreshCopyNeedsNoRequest() = test {
        open()
        pass(59)
        reopen()
        assertEquals("A1", title)
        assertEquals(1, asked.size)
        // The user asks for it, so the server is asked too.
        app.load(screen)
        assertEquals(listOf("GET /a", "GET /a 304"), asked)
    }

    @Test fun nothingIsKeptUnlessTheServerSaysSo() = test {
        for (times in listOf("", "no-cache", "no-store, max-age=60", "max-age=0", "private")) {
            page("A1", times)
            val before = asked.size
            reopen()
            reopen()
            assertEquals(times, listOf("GET /a", "GET /a"), asked.drop(before))
        }
    }

    @Test fun anOlderCopyShowsWhileANewOneLoads() = test {
        open()
        page("A2", MOST)
        pass(60)
        var shown: String? = null
        server.during["GET /a"] = { shown = title }
        reopen()
        assertEquals("A1", shown)
        assertEquals("A2", title)
        assertNull(screen.outdatedSince)
    }

    @Test fun typingIntoACopyIsKept() = test {
        open()
        page("A2", MOST)
        pass(60)
        server.during["GET /a"] = { app.enter("typed", screen.field, screen) }
        reopen()
        assertEquals("A2", title)
        assertEquals("typed", app.value(screen.field, screen))
    }

    @Test fun anUnchangedScreenIsNotDrawnAgain() = test {
        open()
        pass(60)
        var uid: Int? = null
        server.during["GET /a"] = { uid = screen.content?.uid }
        reopen()
        assertEquals("GET /a 304", asked.last())
        assertNotNull(uid)
        assertEquals(uid, screen.content?.uid)
        // It counts as new again.
        pass(59)
        reopen()
        assertEquals(2, asked.size)
    }

    @Test fun a304BringsBackWhatTheServerSent() = test {
        open()
        server.on("POST /x", """<update target="#t"><text id="t">Changed</text></update>""")
        perform("""<button post="/x"/>""")
        assertEquals("Changed", screen.content?.first { it.id == "t" }?.text)
        app.load(screen)
        assertEquals("GET /a 304", asked.last())
        assertEquals("A1", screen.content?.first { it.id == "t" }?.text)
    }

    @Test fun withNoConnectionAnOldCopySaysSo() = test {
        open()
        val made = time
        pass(1059)
        server.isDown = true
        reopen()
        assertEquals("A1", title)
        assertEquals(made, screen.outdatedSince)
        // Coming back tries again, however soon.
        server.isDown = false
        page("A2", MOST)
        app.comeBack(after = 1.seconds)?.join()
        assertEquals("A2", title)
        assertNull(screen.outdatedSince)
    }

    @Test fun aCopyThatIsTooOldIsNotShown() = test {
        open()
        pass(1060)
        server.isDown = true
        reopen()
        assertTrue(screen.phase is Screen.Phase.Failed)
        assertNull(screen.content)
    }

    @Test fun aServerInTroubleCountsAsNoConnection() = test {
        open()
        pass(500)
        page("Sorry", "no-store", 503)
        reopen()
        assertEquals("A1", title)
        assertNotNull(screen.outdatedSince)
        // Not when its own answer says that old copies are wrong.
        page("A3", "max-age=1, stale-if-error=1000, must-revalidate")
        app.load(screen)
        pass(5)
        server.isDown = true
        reopen()
        assertNull(screen.content)
    }

    @Test fun aSlowServerIsNotWaitedFor() = test {
        restart(patience = 10.milliseconds)
        open()
        page("A2", MOST)
        pass(500)
        var shown: String? = null
        server.during["GET /a"] = {
            while (screen.content == null) delay(2)
            shown = title
            assertNotNull(screen.outdatedSince)
        }
        reopen()
        assertEquals("A1", shown)
        assertEquals("A2", title)
        assertNull(screen.outdatedSince)
    }

    @Test fun aLiveScreenThatCantBeRefreshedSaysSo() = test {
        page("A1", "no-store")
        open()
        val made = time
        server.isDown = true
        pass(100)
        app.load(screen)
        assertEquals("A1", title)
        assertEquals(made, screen.outdatedSince)
    }

    @Test fun aScreenThatHasGoneReplacesItsCopy() = test {
        open()
        pass(60)
        page("Gone", "no-cache", 404)
        reopen()
        assertEquals("Gone", title)
        server.isDown = true
        reopen()
        assertNull(screen.content)
    }

    @Test fun aChangeDeletesTheCopiesItNames() = test {
        server.on("POST /x", "", 204, mapOf("cache-group-invalidation" to "\"a\""))
        server.on("POST /y", "", 204, mapOf("cache-group-invalidation" to "\"b\""))
        server.on("POST /a", "", 204)
        for ((change, isDeleted) in listOf("/x" to true, "/y" to false, "/a" to true)) {
            reopen()
            back()
            val before = asked.size
            perform("""<button post="$change"/>""")
            open()
            assertEquals(change, isDeleted, asked.size > before)
        }
    }

    @Test fun anAnswerFromBeforeAChangeIsNotKept() = test {
        server.on("POST /x", "", 204, mapOf("cache-group-invalidation" to "\"a\""))
        server.during["GET /a"] = {
            back()
            perform("""<button post="/x"/>""")
        }
        open()
        open()
        assertEquals(listOf("GET /a", "GET /a"), asked)
    }

    @Test fun theAppOpensWithNoConnection() = test {
        server.isDown = true
        pass(500)
        restart()
        assertEquals(listOf("home", "more"), app.tabs.map { it.id })
        assertNull(app.shellError)
        pass(501)
        restart()
        assertNotNull(app.shellError)
    }

    @Test fun newTabsArriveWithoutMovingTheUser() = test {
        open()
        val saved = app.save()
        server.on(
            "GET /",
            """<app><tab id="home" title="Start" badge="1" href="/home"/><tab id="new" title="New" href="/new"/></app>""",
            headers = mapOf("cache-control" to MOST),
        )
        var before = emptyList<String>()
        var path = emptyList<Screen>()
        server.during["GET /"] = {
            before = app.tabs.map { it.id }
            path = app.tabs[0].layer.path
        }
        restart(saved)
        assertEquals(listOf("home", "more"), before)
        assertEquals(listOf("home", "new"), app.tabs.map { it.id })
        assertEquals("Start", app.tabs[0].element["title"])
        assertEquals("1", app.tabs[0].element["badge"])
        assertEquals(path, app.tabs[0].layer.path)
        assertEquals(1, path.size)
        assertEquals("A1", title)
    }

    @Test fun aSelectedTabThatHasGoneLeadsToTheFirst() = test {
        app.select("more").join()
        val saved = app.save()
        server.on("GET /", """<app><tab id="home" title="Home" href="/home"/></app>""")
        restart(saved)
        assertEquals("home", app.selectedTab)
        assertEquals("Home", title)
    }

    @Test fun signingInOrOutEmptiesTheCache() = test {
        server.on("POST /sign-out", """<app href="/sign-in"/>""")
        server.on("GET /sign-in", """<screen title="Sign in"/>""")
        open()
        assertEquals(3, storage.files.size)
        // An answer for the old user that is still on its way.
        val old = screen
        server.during["GET /a"] = { perform("""<button post="/sign-out"/>""") }
        app.load(old)
        assertEquals("Sign in", title)
        assertEquals(setOf("index.json"), storage.files.keys)
        server.isDown = true
        restart()
        assertNotNull(app.shellError)
    }

    @Test fun a401AtTheStartReplacesACopiedShell() = test {
        server.on("GET /sign-in", """<screen title="Sign in"/>""")
        server.accepts = { false }
        restart()
        assertTrue(app.tabs.isEmpty())
        assertEquals("Sign in", title)
        assertEquals(setOf("index.json"), storage.files.keys)
    }

    @Test fun copiesGoWithTheToken() = test {
        token = "one"
        restart { token }
        open()
        server.isDown = true
        restart { token }
        assertNull(app.shellError)
        token = null
        restart { token }
        assertNotNull(app.shellError)
        assertEquals(setOf("index.json"), storage.files.keys)
    }

    @Test fun aTokenThatCantBeRenewedStillHasAUser() = test {
        restart { "one" }
        restart { throw IllegalStateException("No connection") }
        assertEquals(2, app.tabs.size)
    }

    // Keeping

    @Test fun whatWasUsedLongestAgoGoesFirst() = runBlocking {
        val cache = ScreenCache(storage, limit = 100) { time }
        cache.open("1")
        fun url(path: String) = URI("http://shop.test$path")
        fun store(path: String, size: Int, vararg headers: Pair<String, String>) {
            pass(1)
            val response = Response(200, url(path), mapOf("cache-control" to "max-age=60", *headers), ByteArray(size))
            cache.store("screen", url(path), response, cache.clock, withToken = false)
        }
        store("/1", 40)
        store("/2", 40)
        pass(1)
        cache.find("screen", url("/1"))
        store("/3", 40)
        store("/4", 101)
        store("/5", 1, "vary" to "*")
        assertEquals(listOf("/1", "/3"), listOf("/1", "/2", "/3", "/4", "/5").filter { cache.contains("screen", url(it)) })
        assertEquals(3, storage.files.size)
        // The shell and a screen at the same URL are apart, and a part after # is nothing to the server.
        assertFalse(cache.contains("app", url("/1")))
        assertTrue(cache.contains("screen", url("/1#top")))

        // Made earlier than it arrived.
        store("/1", 10, "age" to "59")
        pass(1)
        assertNull(cache.find("screen", url("/1")))
        // The clock was moved back.
        pass(-1000)
        assertNull(cache.find("screen", url("/3")))
        pass(1000)

        val next = ScreenCache(storage) { time }
        next.open("1")
        assertTrue(next.contains("screen", url("/3")))
        assertFalse(next.contains("screen", url("/1")))
        val updated = ScreenCache(storage) { time }
        updated.open("2")
        assertFalse(updated.contains("screen", url("/3")))
        assertEquals(1, storage.files.size)
    }

    @Test fun filesAreReadBack() = runBlocking {
        val folder: File = Files.createTempDirectory("cache").toFile()
        try {
            val files = FileCacheStorage(File(folder, "new"))
            files.write("a", "1".toByteArray())
            files.write("b", "2".toByteArray())
            files.write("a", "3".toByteArray())
            assertArrayEquals("3".toByteArray(), files.read("a"))
            files.delete(listOf("a", "never"))
            files.write("c", ByteArray(0))
            files.keepOnly(setOf("b"))
            assertNull(files.read("a"))
            assertNull(files.read("c"))
            assertArrayEquals("2".toByteArray(), files.read("b"))
        } finally {
            folder.deleteRecursively()
        }
        Unit
    }
}
