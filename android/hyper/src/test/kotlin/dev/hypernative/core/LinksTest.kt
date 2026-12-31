package dev.hypernative.core

import java.net.URI
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** The same as LinksTests.swift. */
class LinksTest {
    private val server = FakeServer()
    private val base = URI("http://shop.test/menu/")
    private val opened = mutableListOf<String>()
    private val logged = mutableListOf<String>()
    private var canOpen = true

    /** An app whose home screen has these elements. */
    private suspend fun CoroutineScope.start(xml: String, isDebug: Boolean = false): HyperApp {
        server.on("GET /", "<app href=\"/home\"/>")
        server.on("GET /home", "<screen title=\"Home\">$xml</screen>")
        return HyperApp(
            home = URI("http://shop.test/"), transport = server, inputs = emptyMap(), catalogs = emptyList(), scope = this,
            isDebug = isDebug, log = { logged += it }, cache = ScreenCache(MemoryStorage()),
            schemes = setOf("mailto", "javascript"),
            openExternally = {
                opened += it.toString()
                canOpen
            },
        ).also { it.start() }
    }

    private suspend fun HyperApp.tap(id: String) = visibleScreen!!.let { screen ->
        tap(screen.content!!.first { it.id == id }!!, screen).join()
    }

    @Test fun httpAlwaysOpensAndOtherSchemesOnlyIfTheAppListsThem() {
        val none = Schemes()
        assertEquals("https://a.test/", none.resolve("https://a.test/", base).toString())
        assertEquals("HTTPS://a.test/", none.resolve("HTTPS://a.test/", base).toString())
        assertEquals("http://shop.test/menu/help.pdf", none.resolve("help.pdf", base).toString())
        assertNull(none.resolve("mailto:a@b.test", base))
        val some = Schemes(setOf("MailTo", "webcal://", "sms:"))
        assertEquals("mailto:a@b.test?subject=Hi%20there", some.resolve("mailto:a@b.test?subject=Hi there", base).toString())
        assertEquals("WEBCAL://a.test/c.ics", some.resolve("WEBCAL://a.test/c.ics", base).toString())
        assertEquals("sms:+15550100", some.resolve("sms:+15550100", base).toString())
        assertNull(some.resolve("tel:+15550100", base))
    }

    @Test fun noSettingAllowsASchemeThatRunsCode() {
        val schemes = Schemes(setOf("javascript", " JavaScript:", "java\nscript", "data", "vbscript", "blob", "file", ""))
        for (address in listOf(
            "javascript:alert(1)", "JAVASCRIPT:alert(1)", " \n\tjavascript:alert(1)", "java\nscript:alert(1)", "java\tscript:alert(1)",
            "data:text/html,x", "DATA:text/html,x", "vbscript:x", "blob:http://shop.test/1", "file:///etc/passwd", "File:///x",
        )) {
            // Broken up, it is not a scheme here but a path.
            assertTrue(address, schemes.resolve(address, base).let { it == null || it.scheme == "http" })
        }
    }

    @Test fun theUserIsToldIfNothingCanOpenIt() = runBlocking {
        val app = start("<button id=\"mail\" get=\"mailto:a@b.test\" open=\"browser\"/>")
        app.tap("mail")
        assertEquals(listOf("mailto:a@b.test"), opened)
        assertNull(app.message)
        canOpen = false
        app.tap("mail")
        assertEquals("No app on this device can open this.", app.message?.text)
    }

    @Test fun aSchemeThatIsNotAllowedDoesNothingButLogInADebugBuild() = runBlocking {
        for (isDebug in listOf(false, true)) {
            val app = start("<button id=\"call\" get=\"tel:1\" open=\"browser\"/>", isDebug)
            logged.clear()
            app.tap("call")
            assertTrue(opened.isEmpty())
            assertNull(app.message)
            assertEquals(if (isDebug) 1 else 0, logged.size)
        }
    }

    @Test fun aResponseClosesASheetAndOpensTheBrowser() = runBlocking {
        server.on("GET /sheet", "<screen title=\"Sheet\"><button id=\"go\" post=\"/connect\"/></screen>")
        val app = start("<button id=\"open\" get=\"/sheet\" open=\"sheet\"/>")
        for ((address, expected) in listOf(
            "https://a.test/x?y=1" to listOf("https://a.test/x?y=1"), "/file.pdf" to listOf("http://shop.test/file.pdf"),
            "tel:1" to emptyList(), "javascript:alert(1)" to emptyList(),
        )) {
            server.on("POST /connect", "", status = 204, headers = mapOf("nav-close" to "sheet", "nav-open" to "browser $address"))
            opened.clear()
            app.tap("open")
            app.tap("go")
            assertEquals(expected, opened)
            assertNull(app.single?.presented)
            assertEquals("Home", app.visibleScreen?.title)
        }
    }

    @Test fun sharingAndCopyingNeedNoRequest() = runBlocking {
        server.on("GET /", "<app href=\"/home\"/>")
        server.on(
            "GET /home",
            "<screen><menu><button id=\"share\" share=\"https://a.test/7\"/></menu><item id=\"copy\" copy=\"K7&#10;é\"/></screen>",
        )
        val shared = mutableListOf<Shared>()
        val copied = mutableListOf<String>()
        var tells = false
        val app = HyperApp(
            home = URI("http://shop.test/"), transport = server, inputs = emptyMap(), catalogs = emptyList(), scope = this,
            cache = ScreenCache(MemoryStorage()), share = { shared += it },
            copy = {
                copied += it
                tells
            },
        )
        app.start()
        for (id in listOf("share", "copy")) assertTrue(app.visibleScreen!!.content!!.first { it.id == id }!!.isTappable)
        app.tap("share")
        assertEquals(listOf(Shared("https://a.test/7")), shared)
        assertEquals("https://a.test/7", shared.single().fullText)
        // Android says so itself.
        app.tap("copy")
        assertNull(app.message)
        tells = true
        app.tap("copy")
        assertEquals(listOf("K7\né", "K7\né"), copied)
        assertEquals("Copied", app.message?.text)
        assertEquals(listOf("GET /", "GET /home"), server.requests)
    }

    @Test fun anAddressAndASubjectAreSharedWithTheText() = runBlocking {
        server.on("GET /", "<app href=\"/menu/home\"/>")
        server.on(
            "GET /menu/home",
            """<screen><button id="all" share="Come along" share-url="https://a.test/7" share-subject="Lunch"/>
            <button id="link" share-url="7?a=b"/><button id="bad" share="Text" share-url="mailto:a@b.test"/>
            <button id="worse" share-url="javascript:alert(1)"/><button id="text" share="See https://a.test/7"/>
            <button id="none" share-subject="Lunch"/></screen>""",
        )
        val shared = mutableListOf<Shared>()
        val app = HyperApp(
            home = URI("http://shop.test/"), transport = server, inputs = emptyMap(), catalogs = emptyList(), scope = this,
            cache = ScreenCache(MemoryStorage()), share = { shared += it },
        )
        app.start()
        assertTrue(app.visibleScreen!!.content!!.first { it.id == "link" }!!.isTappable)
        assertFalse(app.visibleScreen!!.content!!.first { it.id == "none" }!!.isTappable)
        for (id in listOf("all", "link", "bad", "worse", "text")) app.tap(id)
        assertEquals(
            listOf("Come along\nhttps://a.test/7" to "Lunch", "http://shop.test/menu/7?a=b" to null, "Text" to null, "See https://a.test/7" to null),
            shared.map { it.fullText to it.subject },
        )
        assertEquals(listOf("GET /", "GET /menu/home"), server.requests)
    }
}
