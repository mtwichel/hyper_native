package dev.hypernative.core

import java.net.URI
import kotlin.time.Duration.Companion.milliseconds
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.delay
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

    @Test fun anInputCanSendItsWholeForm() = test(
        """<screen><form post="/save"><hidden name="id" value="7"/><text-field name="start" get="/times" include="form" target="#end"/>
        <text-field name="title"/></form><text id="end"/></screen>""",
    ) {
        server.on("GET /times?id=7&start=9&title=Tea", "<text id=\"end\">10</text>")
        app.enter("Tea", named("title"), visible)
        app.enter("9", named("start"), visible)
        delay(30)
        assertEquals("GET /times?id=7&start=9&title=Tea", server.requests.last())
        assertEquals("10", find("end").text)
    }

    @Test fun aFormAsksWhenAnInputChangesOnceTheTypingPauses() = test(
        """<screen><form post="/price" trigger="change" target="#price"><text-field name="a"/><text-field name="b"/></form><text id="price"/></screen>""",
    ) {
        server.on("POST /price", "<text id=\"price\">3</text>")
        app.enter("1", named("a"), visible, 20.milliseconds)
        app.enter("2", named("b"), visible, 20.milliseconds)
        delay(60)
        assertEquals(listOf("POST /price a=1&b=2"), server.requests.drop(2))
        assertEquals("3", find("price").text)
    }

    @Test fun anAnswerKeepsWhatWasTypedWhileItWasOnItsWay() = test(
        """<screen><form id="f"><text-field name="a" post="/calc" include="form" target="#f"/><text-field name="b"/>
        <text-field name="p" kind="password"/></form></screen>""",
    ) {
        server.on(
            "POST /calc",
            """<form id="f"><text-field name="a" value="10"/><text-field name="b" value="old"/><text-field name="p" kind="password"/></form>""",
        )
        server.during["POST /calc"] = { app.enter("new", named("b"), visible) }
        app.enter("secret", named("p"), visible)
        app.enter("1", named("a"), visible)
        delay(30)
        assertEquals(listOf("10", "new", "secret"), listOf("a", "b", "p").map { app.value(named(it), visible) })
    }

    @Test fun aChangeIsSentEvenIfAnAnswerReplacedItsFormMeanwhile() = test(
        """<screen><form post="/price" trigger="change" target="this"><text-field name="a"/><text-field name="b"/></form></screen>""",
    ) {
        server.on(
            "POST /price",
            """<form post="/price" trigger="change" target="this"><text-field name="a" value="1"/><text-field name="b"/></form>""",
        )
        server.during["POST /price"] = { app.enter("2", named("b"), visible, 20.milliseconds) }
        app.enter("1", named("a"), visible)
        delay(80)
        assertEquals("POST /price a=1&b=2", server.requests.last())
        assertEquals(4, server.requests.size)
    }

    @Test fun aSubmitButtonCanHaveItsOwnAddress() = test(
        """<screen><form id="order" post="/price" trigger="change" target="#price"><text-field name="a"/></form>
        <text id="price"/><button id="buy" submit="order" post="/orders" target="this"/></screen>""",
    ) {
        server.on("POST /orders", "<text id=\"buy\">Thanks</text>")
        app.enter("1", named("a"), visible, 20.milliseconds)
        tap("buy")
        delay(50)
        assertEquals(listOf("POST /orders a=1"), server.requests.drop(2))
        assertEquals("Thanks", find("buy").text)
    }
}
