package dev.hypernative.core

import java.net.URI
import kotlin.time.Duration.Companion.milliseconds
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.yield
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Test

/** The same rules as forms.test.ts, FormTests.swift and forms_test.dart. */
class FormTest {
    private val server = FakeServer()
    private lateinit var app: HyperApp

    /** An app with one screen. */
    private fun test(screen: String, shell: String = "<app href=\"/form\"/>", block: suspend CoroutineScope.() -> Unit) = runBlocking {
        server.on("GET /", shell)
        server.on("GET /form", screen)
        app = HyperApp(
            home = URI("http://shop.test/"), transport = server,
            inputs = mapOf("text-field" to { "" }, "toggle" to { "false" }, "hidden" to { "" }, "multi-picker" to { "" }),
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

    @Test fun aClosedSectionIsSentWithItsForm() = test(
        """<screen><form post="/save"><list><section header="More" collapsible="true"><text-field name="note" value="1"/>
        <hidden name="id" value="7"/></section></list><button id="save" submit=""/></form></screen>""",
    ) {
        val section = visible.content!!.first { it.tag == "section" }!!
        assertFalse(visible.sections.isOpen(section))
        tap("save")
        visible.sections.toggle(section)
        app.enter("2", named("note"), visible)
        visible.sections.toggle(section)
        assertFalse(visible.sections.isOpen(section))
        tap("save")
        assertEquals(listOf("POST /save note=1&id=7", "POST /save note=2&id=7"), server.requests.drop(2))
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

    // Unsaved changes

    /** A sheet with a guarded form, over the first screen. */
    private fun testGuarded(block: suspend CoroutineScope.() -> Unit) = test("""<screen title="Home"><button id="edit" get="/edit" open="sheet"/></screen>""") {
        server.on("GET /edit", """<screen title="Edit"><button id="cancel" close="sheet"/><button id="more" get="/more"/>
        <form id="f" post="/save" guard="Discard changes?"><hidden name="v" value="1"/><text-field name="a" value="x"/></form>
        <button id="save" submit="f"/></screen>""")
        server.on("GET /more", "<screen title=\"More\"/>")
        tap("edit")
        block()
    }
    private val question get() = visible.confirming?.get("confirm")
    private suspend fun closeSheet() = app.dismiss(over = app.single!!).join()
    private suspend fun agree() = app.confirm(visible.confirming!!, visible).join()

    @Test fun aFormWithChangesAsksBeforeItIsClosed() = testGuarded {
        app.enter("y", named("a"), visible)
        tap("cancel")
        assertEquals("Discard changes?", question)
        assertEquals("Edit", visible.title)
        visible.confirming = null
        // Also from a screen on top of it.
        tap("more")
        closeSheet()
        assertEquals("Discard changes?", question)
        agree()
        assertEquals("Home", visible.title)
    }

    @Test fun goingBackInAStackAsksToo() = testGuarded {
        server.on("GET /more", """<screen title="More"><form guard="Sure?"><text-field name="b"/></form></screen>""")
        tap("more")
        app.enter("y", named("b"), visible)
        app.setPath(emptyList(), app.single!!.presented!!).join()
        assertEquals("Sure?", question)
        agree()
        assertEquals("Edit", visible.title)
    }

    @Test fun aLinkAsksIfItClosesAFormAndNotIfItOpensOnTop() = testGuarded {
        app.enter("y", named("a"), visible)
        app.openLink("/more")!!.join()
        assertEquals("More" to null, visible.title to question)
        val before = server.requests.size
        app.openLink("/form")!!.join()
        assertEquals("More" to "Discard changes?", visible.title to question)
        assertEquals(before, server.requests.size)
        agree()
        assertEquals("Home", visible.title)
        assertEquals(listOf("GET /form"), server.requests.drop(before))
    }

    @Test fun anotherTabAndWhatTheServerOpensLoseNothingAndAskNothing() = test("""<screen title="Form"><form guard="Sure?"><text-field name="a"/></form></screen>""", """<app><tab id="form" href="/form"/><tab id="more" href="/more"/></app>""") {
        server.on("GET /more", "<screen title=\"More\"/>")
        app.enter("y", named("a"), visible)
        app.select("more").join()
        assertEquals("More" to null, visible.title to question)
        app.select("form").join()
        assertEquals("y", app.value(named("a"), visible))
        server.on("POST /go", "", status = 204, headers = mapOf("nav-open" to "sheet /more"))
        app.perform(Element.parse("<button post=\"/go\"/>".toByteArray()), visible)
        assertEquals("More" to null, visible.title to question)
    }

    @Test fun nothingIsAskedIfNothingWasChangedOrWithoutAGuard() = testGuarded {
        app.enter("y", named("a"), visible)
        app.enter("x", named("a"), visible)
        closeSheet()
        assertEquals("Home", visible.title)
        server.on("GET /edit", """<screen title="Edit"><form><text-field name="a"/></form></screen>""")
        tap("edit")
        app.enter("y", named("a"), visible)
        closeSheet()
        assertEquals("Home", visible.title)
    }

    @Test fun theServerClosesAGuardedFormWithoutAQuestion() = testGuarded {
        server.on("POST /save", "", status = 204, headers = mapOf("nav-close" to "sheet"))
        app.enter("y", named("a"), visible)
        tap("save")
        assertEquals("Home", visible.title)
        assertNull(question)
    }

    @Test fun changesStayUnsavedAfterAnErrorAndNotAfterASuccess() = testGuarded {
        server.on("POST /save", """<screen title="Edit"><form id="f" post="/save" guard="Discard changes?"><text-field name="a" value="y" error="No"/></form>
        <button id="save" submit="f"/></screen>""", status = 422)
        app.enter("y", named("a"), visible)
        tap("save")
        assertEquals("No", named("a")["error"])
        closeSheet()
        assertEquals("Discard changes?", question)
        visible.confirming = null
        server.on("POST /save", "", status = 204)
        tap("save")
        closeSheet()
        assertEquals("Home", visible.title)
    }

    /** A sheet with a guarded form, and controls that have the server close it. */
    private fun testDraft(block: suspend CoroutineScope.() -> Unit) = test("""<screen title="Home"><button id="edit" get="/edit" open="sheet"/></screen>""") {
        server.on("GET /edit", """<screen title="Edit"><button id="drop" delete="/draft" guard="sheet"/><button id="plain" delete="/draft"/>
      <button id="sure" delete="/draft" guard="sheet" confirm="Really?"/><button id="more" get="/more"/>
      <form id="f" post="/save" guard="Discard changes?"><text-field name="a" value="x"/><button id="save" submit="" delete="/draft" guard="sheet"/></form></screen>""")
        server.on("GET /more", """<screen title="More"><button id="here" delete="/draft" guard="screen"/><button id="all" delete="/draft" guard="sheet"/></screen>""")
        server.on("DELETE /draft", "", status = 204, headers = mapOf("nav-close" to "sheet"))
        tap("edit")
        block()
    }

    @Test fun aControlWithAGuardAsksBeforeItsRequestAndOnlyOnce() = testDraft {
        app.enter("y", named("a"), visible)
        val before = server.requests.size
        tap("drop")
        assertEquals("Discard changes?" to before, question to server.requests.size)
        // The user stays, and then does not.
        visible.confirming = null
        assertEquals("y", app.value(named("a"), visible))
        tap("drop")
        agree()
        assertEquals("Home" to null, visible.title to question)
        assertEquals(listOf("DELETE /draft"), server.requests.drop(before))
    }

    @Test fun aControlWithAGuardAsksNothingIfNothingWasChangedOrIfItSubmitsTheForm() = testDraft {
        tap("drop")
        assertEquals("Home" to null, visible.title to question)
        for (id in listOf("save", "plain")) {
            tap("edit")
            app.enter("y", named("a"), visible)
            tap(id)
            assertEquals("Home" to null, visible.title to question)
        }
    }

    @Test fun aControlWithAGuardCountsWhatItMayCloseAndAsksItsOwnQuestionInstead() = testDraft {
        app.enter("y", named("a"), visible)
        tap("sure")
        assertEquals("Really?", question)
        visible.confirming = null
        tap("more")
        tap("all")
        assertEquals("Discard changes?", question)
        visible.confirming = null
        tap("here")
        assertEquals("Home" to null, visible.title to question)
    }

    @Test fun changesStayGuardedIfTheRequestAfterTheQuestionFails() = testDraft {
        server.on("DELETE /draft", "", status = 500)
        app.enter("y", named("a"), visible)
        tap("drop")
        agree()
        assertEquals("Edit" to "y", visible.title to app.value(named("a"), visible))
        closeSheet()
        assertEquals("Discard changes?", question)
    }

    // Suggestions with a request

    private val address = """<screen><form><text-field name="street" get="/find" target="this" swap="inner"/>
    <text-field id="city" name="city"/><text-field id="state" name="state"/><text-field name="note"/></form></screen>"""

    /** Types into the street, and then chooses the second suggestion. */
    private suspend fun chooseStreet() {
        server.on("GET /find?street=ma", """<response><option value="Main St" label="Main St, Ames" get="/places/1"/><option value="Main St" label="Main St, Boise" get="/places/2"/></response>""")
        server.on("GET /places/2", """<response><update target="#city" value="Boise"/><update target="#state" value="ID"/></response>""")
        app.enter("ma", named("street"), visible)
        delay(30)
        app.choose(Option("Main St", "Main St, Boise"), named("street"), visible)
    }
    private fun values(vararg names: String) = names.map { app.value(named(it), visible) }

    @Test fun aSuggestionWithARequestShowsItsValueAtOnceAndItsAnswerFillsInOtherInputs() = test(address) {
        app.enter("Old", named("city"), visible)
        app.enter("Ring twice", named("note"), visible)
        chooseStreet()
        assertEquals(listOf("Main St", "Old"), values("street", "city"))
        delay(30)
        assertEquals(listOf("GET /places/2"), server.requests.drop(3))
        assertEquals(listOf("Main St", "Boise", "ID", "Ring twice"), values("street", "city", "state", "note"))
    }

    @Test fun theAnswerToASuggestionKeepsWhatWasTypedWhileItWasOnItsWay() = test(address) {
        server.during["GET /places/2"] = { app.enter("New", named("city"), visible) }
        chooseStreet()
        delay(30)
        assertEquals(listOf("Main St", "New", "ID"), values("street", "city", "state"))
    }

    @Test fun anotherSuggestionTakesThePlaceOfTheLastOneAndSendsNothingWithoutARequest() = test("""<screen><form><text-field name="street"><option value="A" label="A" post="/a" include="form"/><option value="B" label="B"/></text-field>
    <text-field id="city" name="city"/></form></screen>""") {
        server.on("POST /a", "<update target=\"#city\" value=\"Ames\"/>")
        server.during["POST /a"] = {
            app.choose(Option("B", "B"), named("street"), visible)
            yield()
        }
        app.choose(Option("A", "A"), named("street"), visible)
        delay(50)
        assertEquals(listOf("POST /a street=A&city="), server.requests.drop(2))
        assertEquals(listOf("B", ""), values("street", "city"))
    }

    @Test fun anUpdateWithAValueReplacesWhatWasTypedAndAnyOtherKeepsIt() = test("""<screen><button id="go" post="/go"/><text-field id="a" name="a"/><text-field id="b" name="b"/><text-field id="c" name="c"/></screen>""") {
        server.on("POST /go", """<response><update target="#a" value="10"/><update target="#b" error="No"/><update target="#c" value=""/></response>""")
        for (name in listOf("a", "b", "c")) app.enter("1", named(name), visible)
        tap("go")
        assertEquals(listOf("10", "1", ""), values("a", "b", "c"))
    }

    @Test fun aMultiPickerWithAMarkerSaysThatItWasSentAlsoWhenNothingIsChosen() = test("""<screen><form id="f" post="/send"><multi-picker name="x" value="oat" marker="x-sent"/></form><button id="send" submit="f"/>
    <multi-picker name="y" value="a" marker="y-sent" post="/save"/></screen>""") {
        tap("send")
        app.enter("", named("x"), visible)
        app.enter("", named("y"), visible)
        delay(30)
        tap("send")
        assertEquals(listOf("POST /send x-sent=true&x=oat", "POST /save y-sent=true", "POST /send x-sent=true"), server.requests.drop(2))
    }
}
