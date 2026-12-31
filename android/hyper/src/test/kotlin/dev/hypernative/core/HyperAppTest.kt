package dev.hypernative.core

import java.net.URI
import kotlin.time.Duration.Companion.seconds
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertSame
import org.junit.Assert.assertTrue
import org.junit.Test

/** Answers from a table, and remembers what it was asked. */
internal class FakeServer : Transport {
    /** Whether nothing gets through. */
    var isDown = false

    private val answers = mutableMapOf<String, Triple<Int, Map<String, String>, String>>()
    val requests = mutableListOf<String>()

    fun on(request: String, xml: String, status: Int = 200, headers: Map<String, String> = emptyMap()) {
        answers[request] = Triple(status, headers, xml)
    }

    /** The `Authorization` header of each request. */
    val tokens = mutableListOf<String?>()

    /** Anything it refuses gets a 401 that leads to signing in. */
    var accepts: ((String?) -> Boolean)? = null

    /** Each runs once, while the answer to its request is on its way. */
    val during = mutableMapOf<String, suspend () -> Unit>()

    override suspend fun send(request: Request): Response {
        if (isDown) throw java.net.ConnectException()
        val key = "${request.method} ${request.url.rawPath}${request.url.rawQuery?.let { "?$it" }.orEmpty()}"
        val token = request.headers["Authorization"]
        tokens += token
        requests += key + request.body?.takeIf { it.isNotEmpty() }?.let { " $it" }.orEmpty()
        val isRefused = accepts?.invoke(token) == false && key != "GET /sign-in"
        val (status, headers, xml) = if (isRefused) Triple(401, emptyMap(), "<app href=\"/sign-in\"/>") else answers[key] ?: Triple(404, emptyMap(), "")
        if (headers["etag"] != null && headers["etag"] == request.headers["If-None-Match"]) {
            requests[requests.lastIndex] += " 304"
            during.remove(key)?.invoke()
            return Response(304, request.url, headers, ByteArray(0))
        }
        during.remove(key)?.invoke()
        val type = if (xml.isEmpty()) emptyMap() else mapOf("content-type" to "application/vnd.hyper+xml; charset=utf-8")
        // Where a redirect led.
        val last = headers["x-url"]?.let(request.url::resolve) ?: request.url
        return Response(status, last, headers + type, xml.toByteArray())
    }
}

/** Outlives an app, as files do. */
internal class MemoryStorage : CacheStorage {
    val files = mutableMapOf<String, ByteArray>()

    override suspend fun read(file: String) = files[file]
    override fun write(file: String, data: ByteArray) { files[file] = data }
    override fun delete(files: List<String>) { this.files -= files.toSet() }
    override fun keepOnly(files: Set<String>) { this.files.keys.retainAll(files) }
}

/** The same rules as HyperAppTests.swift, in the same order. */
class HyperAppTest {
    private val server = FakeServer()
    private lateinit var app: HyperApp

    private fun CoroutineScope.app(
        saved: String? = null, token: (suspend (Boolean) -> String?)? = null,
    ) = HyperApp(
        home = URI("http://shop.test/"), transport = server,
        inputs = mapOf("text-field" to { "" }, "toggle" to { "false" }, "search" to { "" }),
        catalogs = listOf("core/1"), scope = this, saved = saved, token = token,
        cache = ScreenCache(MemoryStorage()),
    )

    /** What happens when the system ends the app and the user returns. */
    private suspend fun CoroutineScope.restart() {
        val saved = app.save()
        server.requests.clear()
        app = app(saved)
        app.start()
    }

    private fun test(block: suspend CoroutineScope.() -> Unit) = runBlocking {
        app = app()
        server.on(
            "GET /",
            """
            <app>
              <tab id="menu" title="Menu" icon="cup" href="/menu"/>
              <tab id="orders" title="Orders" icon="receipt" href="/orders"/>
            </app>
            """.trim(),
        )
        server.on(
            "GET /menu",
            """
            <screen title="Menu">
              <toolbar><button id="bag" get="/bag" open="sheet"/></toolbar>
              <item id="latte" get="/latte" open="push" loading-title="Latte"/>
            </screen>
            """.trim(),
            headers = mapOf("cache-groups" to "\"menu\""),
        )
        server.on(
            "GET /latte",
            """
            <screen title="Caffè latte">
              <button id="bag" get="/bag" open="sheet"/>
              <button id="heart" post="/latte/heart" target="this"/>
            </screen>
            """.trim(),
        )
        server.on(
            "GET /bag",
            """
            <screen title="Bag">
              <form id="checkout" post="/orders"><text-field name="name" value=""/></form>
              <button id="done" submit="checkout"/>
              <item id="milk" get="/milk" open="push"/>
            </screen>
            """.trim(),
        )
        server.on("GET /milk", "<screen title=\"Milk\"/>")
        server.on("GET /orders", "<screen title=\"Orders\"/>", headers = mapOf("cache-groups" to "\"orders\""))
        server.on("GET /orders/7", "<screen title=\"Order 7\"/>")
        app.start()
        block()
    }

    private fun Screen.find(id: String) = content!!.first { it.id == id }!!
    private val Screen.field get() = content!!.first { it.tag == "text-field" }!!
    private suspend fun tap(id: String) = app.visibleScreen!!.let { app.tap(it.find(id), it).join() }
    private val titles get() = app.tabs[0].layer.stack.flatMap { it.screens }.map { it.title }

    @Test fun onlyTheVisibleTabLoads() = test {
        assertEquals(listOf("GET /", "GET /menu"), server.requests)
        app.select("orders").join()
        assertEquals("GET /orders", server.requests.last())
    }

    @Test fun onlyTheFirstOfTwoTabsWithOneIdIsShown() = test {
        server.on(
            "GET /",
            """
            <app>
              <tab id="menu" title="Menu" href="/menu"/>
              <tab id="menu" title="Again" href="/orders"/>
              <tab id="orders" title="Orders" href="/orders"/>
            </app>
            """.trim(),
        )
        app = app()
        app.start()
        assertEquals(listOf("menu", "orders"), app.tabs.map { it.id })
        assertEquals("Menu", app.tabs[0].element["title"])
        assertEquals("Menu", app.visibleScreen!!.title)
    }

    @Test fun pushAndSheetAndPushInsideTheSheet() = test {
        tap("latte")
        tap("bag")
        tap("milk")
        assertEquals(listOf("Menu", "Caffè latte", "Bag", "Milk"), titles)
        assertEquals(1, app.tabs[0].layer.path.size)
        assertEquals(1, app.tabs[0].layer.presented?.path?.size)
    }

    @Test fun oneResponseClosesTheSheetSwitchesTabAndPushes() = test {
        server.on(
            "POST /orders",
            """
            <response>
              <update target="#bag" badge=""/>
              <response><update target="#tab-orders" badge="1"/></response>
            </response>
            """.trim(),
            headers = mapOf("nav-close" to "sheet", "nav-tab" to "orders", "nav-open" to "push /orders/7"),
        )
        tap("bag")
        val sheet = app.visibleScreen!!
        app.enter("Zoë & co", sheet.field, sheet)
        tap("done")

        assertTrue("POST /orders name=Zo%C3%AB+%26+co" in server.requests)
        assertEquals(listOf("Menu"), titles)
        assertEquals("orders", app.selectedTab)
        assertEquals("Order 7", app.visibleScreen?.title)
        assertEquals("1", app.tabs[1].element["badge"])
    }

    @Test fun updatesReachEveryLiveScreen() = test {
        server.on(
            "POST /latte/heart",
            "<response><button id=\"heart\"/><update target=\"#bag\" badge=\"2\"/></response>",
        )
        tap("latte")
        tap("heart")
        val screens = app.tabs[0].layer.screens
        assertEquals(listOf("2", "2"), screens.map { it.find("bag")["badge"] })
        assertNull(screens[1].find("heart").request)
    }

    @Test fun aStaleScreenReloadsWhenTheUserReturnsToIt() = test {
        server.on("POST /latte/heart", "", 204, mapOf("cache-group-invalidation" to "\"menu\", \"x\""))
        tap("latte")
        tap("heart")
        assertEquals(1, server.requests.count { it == "GET /menu" })
        app.setPath(emptyList(), app.tabs[0].layer).join()
        assertEquals(2, server.requests.count { it == "GET /menu" })
    }

    /** A change to the orders, made on the menu. */
    private suspend fun changeOrders() =
        app.perform(Element.parse("<button post=\"/x\"/>".toByteArray()), app.tabs[0].layer.root)

    @Test fun aChangeCountsForAScreenThatWasStillLoading() = test {
        server.on("POST /x", "", 204, mapOf("cache-group-invalidation" to "\"orders\""))
        server.during["GET /orders"] = {
            app.select("menu").join()
            changeOrders()
        }
        app.select("orders").join()
        assertEquals(listOf("GET /", "GET /menu", "GET /orders", "POST /x"), server.requests)
        app.select("orders").join()
        app.select("orders").join()
        assertEquals(2, server.requests.count { it == "GET /orders" })
    }

    @Test fun aVisibleScreenLoadsAgainIfItChangedOnTheWay() = test {
        server.on("POST /x", "", 204, mapOf("cache-group-invalidation" to "\"orders\""))
        server.during["GET /orders"] = { changeOrders() }
        app.select("orders").join()
        assertEquals(listOf("GET /", "GET /menu", "GET /orders", "POST /x", "GET /orders"), server.requests)
    }

    @Test fun comingBackAfterAWhileReloadsWhatTheUserSees() = test {
        tap("latte")
        app.comeBack(after = 59.seconds)?.join()
        assertEquals(listOf("GET /", "GET /menu", "GET /latte"), server.requests)
        app.comeBack(after = 60.seconds)?.join()
        assertEquals(listOf("GET /", "GET /menu", "GET /latte", "GET /latte"), server.requests)
        app.setPath(emptyList(), app.tabs[0].layer).join()
        app.setPath(emptyList(), app.tabs[0].layer).join()
        assertEquals(listOf("GET /", "GET /menu", "GET /latte", "GET /latte", "GET /menu"), server.requests)
    }

    @Test fun aFailedFormShowsTheServersMarkupInPlace() = test {
        server.on("POST /orders", "<screen title=\"Fix it\"><text-field name=\"name\" value=\"echo\"/></screen>", 422)
        tap("bag")
        val sheet = app.visibleScreen!!
        app.enter("typed", sheet.field, sheet)
        tap("done")
        assertSame(sheet, app.visibleScreen)
        assertEquals("Fix it", sheet.title)
        assertEquals("echo", app.value(sheet.field, sheet))
    }

    @Test fun aRefreshKeepsWhatTheUserTyped() = test {
        tap("bag")
        val sheet = app.visibleScreen!!
        app.enter("typed", sheet.field, sheet)
        app.load(sheet)
        assertEquals("typed", app.value(sheet.field, sheet))
    }

    private val savingForm = """
            <screen title="Bag"><form id="f" post="/orders">
                <toggle name="offers" value="true" post="/settings"/>
                <text-field name="name"><fallback><text-field name="name" value="old"/></fallback></text-field>
            </form><button id="done" submit="f"/></screen>
            """.trim()

    @Test fun aRefreshShowsWhatTheServerHasForAnInputThatSavesItself() = test {
        server.on("GET /bag", savingForm)
        server.on("POST /settings", "", 500)
        tap("bag")
        val sheet = app.visibleScreen!!
        fun input(name: String) = sheet.content!!.first { it["name"] == name }!!
        app.enter("false", input("offers"), sheet)
        app.enter("typed", input("name"), sheet)
        assertEquals("false", app.value(input("offers"), sheet))
        while (sheet.errorMessage == null) delay(5)
        delay(20)
        app.load(sheet)
        assertEquals("true", app.value(input("offers"), sheet))
        assertEquals("typed", app.value(input("name"), sheet))
    }

    @Test fun theFallbackOfAKnownInputIsNotSent() = test {
        server.on("GET /bag", savingForm)
        tap("bag")
        tap("done")
        assertEquals("POST /orders offers=true&name=", server.requests.last())
    }

    @Test fun closingFromAScreenThatIsGoneDoesNothing() = test {
        server.on("POST /latte/heart", "", 204, mapOf("nav-close" to "screen"))
        tap("latte")
        val gone = app.visibleScreen!!
        app.setPath(emptyList(), app.tabs[0].layer).join()
        app.perform(gone.find("heart"), gone)
        assertEquals(listOf("Menu"), titles)
    }

    @Test fun otherServersAreRefused() = test {
        val screen = app.visibleScreen!!
        for (address in listOf("https://evil.test/", "//evil.test/", "http://shop.test:81/", "file:///etc/hosts", "a b")) {
            app.perform(Element.parse("<item get=\"$address\"/>".toByteArray()), screen)
        }
        assertEquals(listOf("GET /", "GET /menu"), server.requests)
        assertEquals(listOf("Menu"), titles)
    }

    @Test fun aScreenThatFailsToLoadSaysSo() = test {
        server.on("GET /latte", "", 500)
        tap("latte")
        assertTrue(app.visibleScreen?.phase is Screen.Phase.Failed)
        assertEquals("Latte", app.visibleScreen?.title)
    }

    @Test fun aRejectedTokenIsReplacedOnce() = test {
        val asked = mutableListOf<Boolean>()
        app = app { isRejected -> asked += isRejected; if (isRejected) "new" else "old" }
        server.accepts = { it == "Bearer new" }
        app.start()
        assertEquals(listOf("Bearer old", "Bearer new", "Bearer old", "Bearer new"), server.tokens.takeLast(4))
        assertEquals(listOf(false, true, false, true), asked)
        assertEquals("Menu", app.visibleScreen?.title)
    }

    @Test fun a401LeadsToSigningInWhateverWasAskedFor() = test {
        server.on("GET /sign-in", "<screen title=\"Sign in\"><button id=\"in\" post=\"/sign-in\"/></screen>")
        server.on("POST /sign-in", "<app><tab id=\"menu\" title=\"Menu\" icon=\"cup\" href=\"/menu\"/></app>")
        tap("latte")
        val old = app.visibleScreen!!
        server.accepts = { false }
        app.load(old)
        assertEquals(emptyList<AppTab>(), app.tabs)
        assertEquals("Sign in", app.visibleScreen?.title)
        // One that was still on its way.
        val signIn = app.visibleScreen
        app.load(old)
        assertTrue(app.visibleScreen === signIn)
        server.accepts = null
        tap("in")
        assertEquals(listOf("Menu"), titles)
    }

    @Test fun nothingIsRestoredForSomeoneWhoIsSignedOut() = test {
        server.on("GET /sign-in", "<screen title=\"Sign in\"/>")
        tap("latte")
        server.accepts = { false }
        restart()
        assertEquals(listOf("Sign in"), app.single?.screens?.map { it.title })
    }

    @Test fun restoresStacksSheetsAndInput() = test {
        app.select("orders").join()
        app.select("menu").join()
        tap("latte")
        tap("bag")
        val sheet = app.visibleScreen!!
        val typed = "Zoë <\"&\"> 'x'\n\t2"
        app.enter(typed, sheet.field, sheet)
        tap("milk")
        val keys = app.tabs[0].layer.stack.flatMap { it.screens }.map { it.key }
        restart()

        assertEquals("only what is visible loads", listOf("GET /", "GET /milk"), server.requests)
        assertEquals(listOf("Menu", "Caffè latte", "Bag", "Milk"), titles)
        assertEquals(keys, app.tabs[0].layer.stack.flatMap { it.screens }.map { it.key })
        assertTrue(Screen(URI("http://shop.test/x")).key > keys.max())
        // A second time, before the form has loaded.
        restart()
        val layer = app.tabs[0].layer.presented!!
        app.setPath(emptyList(), layer).join()
        assertEquals(typed, app.value(layer.root.field, layer.root))
    }

    @Test fun restoresInputTheServerEchoedButNotPasswordsOrSentSettings() = test {
        fun form(value: String) = """
            <screen title="Bag"><form id="checkout" post="/orders">
              <text-field name="name" value="$value"/><text-field name="secret" kind="password"/>
              <toggle name="offers" value="true" post="/settings"/>
            </form><button id="done" submit="checkout"/></screen>
            """.trim()
        server.on("GET /bag", form(""))
        server.on("POST /orders", form("Zoe"), 422)
        server.on("POST /settings", "", 204)
        tap("bag")
        tap("done")
        val before = app.visibleScreen!!
        app.enter("hunter2", before.content!!.first { it["name"] == "secret" }!!, before)
        app.enter("false", before.content!!.first { it.tag == "toggle" }!!, before)
        assertTrue("hunter2" !in app.save()!!)
        restart()

        val sheet = app.visibleScreen!!
        fun value(name: String) = app.value(sheet.content!!.first { it["name"] == name }!!, sheet)
        assertEquals(listOf("Zoe", "", "true"), listOf("name", "secret", "offers").map(::value))
    }

    @Test fun restoresASearchWithItsResults() = test {
        server.on("GET /menu", "<screen title=\"Menu\"><search name=\"q\" get=\"/find\" target=\"#r\"/><list id=\"r\"/></screen>")
        server.on("GET /find?q=mat", "<list id=\"r\"><item id=\"matcha\"/></list>")
        val menu = app.visibleScreen!!
        app.load(menu)
        app.enter("mat", menu.content!!.first { it.tag == "search" }!!, menu)
        restart()
        assertEquals("matcha", app.visibleScreen!!.find("r").children.single().id)
    }

    @Test fun restoringSurvivesAChangedServerAndBadData() = test {
        app.select("orders").join()
        val saved = app.save()!!
        server.on("GET /", "<app><tab id=\"menu\" title=\"Menu\" href=\"/menu\"/></app>")
        app = app(saved)
        app.start()
        assertEquals("menu", app.selectedTab)

        for (bad in listOf("<saved", "<saved/>", "<saved tab=\"menu\"><layer tab=\"menu\"><screen/><screen url=\"https://evil.test/\"/></layer></saved>")) {
            app = app(bad)
            app.start()
            assertEquals(listOf("Menu"), titles)
        }
    }

    @Test fun aRestoreWaitsForTheServer() = test {
        tap("latte")
        val saved = app.save()
        server.on("GET /", "", 503)
        app = app(saved)
        app.start()
        assertEquals(saved, app.save())
        server.on("GET /", "<app><tab id=\"menu\" title=\"Menu\" href=\"/menu\"/></app>")
        app.start()
        assertEquals(listOf("Menu", "Caffè latte"), titles)
    }

    @Test fun aRedirectGivesTheScreenItsLastAddress() = test {
        server.on(
            "GET /latte", "<screen title=\"Moved\"><button id=\"next\" get=\"next\"/></screen>",
            headers = mapOf("x-url" to "/drinks/latte"),
        )
        server.on("GET /drinks/latte", "<screen title=\"Latte\"><button id=\"next\" get=\"next\"/></screen>")
        tap("latte")
        app.load(app.visibleScreen!!)
        assertEquals(listOf("GET /latte", "GET /drinks/latte"), server.requests.takeLast(2))
        tap("next")
        assertEquals("GET /drinks/next", server.requests.last())
    }

    @Test fun swapStyles() {
        val expected = mapOf(
            "outer" to "<x/>|<c/>", "inner" to "<b><x/></b>|<c/>", "append" to "<b><a/><x/></b>|<c/>",
            "prepend" to "<b><x/><a/></b>|<c/>", "before" to "<x/>|<b><a/></b>|<c/>",
            "after" to "<b><a/></b>|<x/>|<c/>", "delete" to "<c/>", "none" to "<b><a/></b>|<c/>",
        )
        for ((style, outline) in expected) {
            val tree = Element.parse("<root><b id=\"b\"><a/></b><c/></root>".toByteArray())
            val update = Element.parse("<x target=\"#b\"/>".toByteArray())
            val swapped = tree.swap(Target.of("#b", update)!!, SwapStyle.of(style)!!, listOf(Element.parse("<x/>".toByteArray())))
            assertEquals(style, outline, swapped!!.children.joinToString("|") { it.outline })
        }
    }

    private val Element.outline: String
        get() = if (children.isEmpty()) "<$tag/>" else "<$tag>${children.joinToString("") { it.outline }}</$tag>"
}
