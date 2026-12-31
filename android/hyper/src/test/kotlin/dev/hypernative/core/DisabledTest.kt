package dev.hypernative.core

import java.net.URI
import kotlin.time.Duration.Companion.milliseconds
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

/** The same rules as disabled.test.ts, DisabledTests.swift and disabled_test.dart. */
class DisabledTest {
    private val server = FakeServer()
    private lateinit var app: HyperApp

    /** An app with one screen. */
    private fun test(content: String, block: suspend CoroutineScope.() -> Unit) = runBlocking {
        server.on("GET /", "<app href=\"/home\"/>")
        server.on("GET /home", "<screen>$content</screen>")
        server.on("POST /do", "", 204)
        app = HyperApp(
            home = URI("http://shop.test/"), transport = server,
            inputs = mapOf("text-field" to { "" }, "toggle" to { "false" }, "hidden" to { "" }, "multi-picker" to { "" }),
            catalogs = listOf("core/1"), scope = this, cache = ScreenCache(MemoryStorage()),
        )
        app.start()
        block()
    }

    private val visible get() = app.visibleScreen!!
    private val requests get() = server.requests.drop(2)
    private fun find(id: String) = visible.content!!.first { it.id == id }!!

    @Test fun aDisabledControlDoesNothingHoweverItWouldRun() = test(
        """<button id="tap" post="/do" disabled="true" confirm="Sure?"/><link id="share" share="x" disabled="true"/>
        <text id="appear" post="/do" trigger="appear" disabled="true"/><text id="poll" post="/do" trigger="every 5s" disabled="true"/>
        <text-field id="input" name="n" value="a" put="/do" disabled="true"/>
        <text-field id="search" name="c" value="b" disabled="true"><option value="x" label="X" post="/do"/></text-field>""",
    ) {
        app.tap(find("tap"), visible).join()
        assertNull(visible.confirming)
        app.perform(find("tap"), visible)
        app.perform(find("share"), visible)
        app.appear(find("appear"), visible)
        app.poll(find("poll"), visible).join()
        app.enter("z", find("input"), visible)
        app.choose(Option("x", "X"), find("search"), visible)
        delay(30)
        assertEquals("a", app.value(find("input"), visible))
        assertEquals("b", app.value(find("search"), visible))
        assertEquals(emptyList<String>(), requests)
    }

    @Test fun aFormIsNotSentThroughADisabledButtonOrWhileItIsDisabledItself() = test(
        """<form id="f" post="/do"><text-field id="n" name="n"/><button id="off" submit="true" disabled="true"/></form>
        <form id="g" post="/do" trigger="change" disabled="true"><text-field id="m" name="m"/><button id="on" submit="true"/></form>""",
    ) {
        app.tap(find("off"), visible).join()
        app.tap(find("on"), visible).join()
        app.enter("z", find("m"), visible)
        delay(30)
        assertEquals(emptyList<String>(), requests)
    }

    @Test fun theValueOfADisabledInputIsNotSentAndAHiddenOneCanStandIn() = test(
        """<form id="f" post="/do"><text-field name="a" value="1" disabled="true"/><hidden name="a" value="2"/>
        <hidden name="b" value="3" disabled="true"/><multi-picker name="c" marker="d" disabled="true"/><toggle name="e"/>
        <button id="go" submit="true"/></form>""",
    ) {
        app.tap(find("go"), visible).join()
        assertEquals(listOf("POST /do a=2&e=false"), requests)
    }

    @Test fun anUpdateTurnsAControlOffAndOnAlsoWhileItsChangeOrItsQuestionWaits() = test(
        """<text-field id="n" name="n" put="/do"/><button id="ask" post="/do" confirm="Sure?"/>
        <text id="late" post="/do" trigger="appear" disabled="true"/><button id="flip" post="/flip"/>""",
    ) {
        server.on(
            "POST /flip",
            """<response><update target="#n" disabled="true"/><update target="#ask" disabled="true"/><update target="#late" disabled="false"/></response>""",
        )
        app.appear(find("late"), visible)
        app.enter("z", find("n"), visible, 50.milliseconds)
        app.tap(find("ask"), visible).join()
        val question = visible.confirming!!
        app.tap(find("flip"), visible).join()
        app.confirm(question, visible).join()
        delay(100)
        assertEquals(listOf("POST /flip"), requests)
        app.appear(find("late"), visible)
        delay(30)
        assertEquals(listOf("POST /flip", "POST /do"), requests)
    }
}
