package dev.hypernative.core

import dev.hypernative.ui.HyperController
import java.net.URI
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

private const val TABS = """<tab id="menu" title="Menu" href="/menu"/><tab id="orders" title="Orders" href="/orders"/>"""

/** The same tests as LinkTests.swift, in the same order. */
class LinkTest {
    private val server = FakeServer()
    private lateinit var app: HyperApp

    private fun CoroutineScope.newApp(saved: String? = null) = HyperApp(
        home = URI("http://shop.test/"), transport = server, inputs = emptyMap(), catalogs = listOf("core/1"),
        scope = this, saved = saved, cache = ScreenCache(MemoryStorage()),
    )

    private fun test(block: suspend CoroutineScope.() -> Unit) = runBlocking {
        server.on("GET /", "<app>$TABS</app>")
        server.on("GET /menu", """<screen title="Menu"/>""")
        server.on("GET /orders", """<screen title="Orders"/>""")
        server.on("GET /orders/7", """<screen title="Order 7"/>""")
        server.on("GET /receipts/7?a=b", """<screen title="Receipt" tab="orders"/>""")
        server.on("GET /bag", """<screen title="Bag"/>""")
        server.on("GET /sign-in", """<screen title="Sign in"/>""")
        server.on("GET /sign-up", """<screen title="Sign up"/>""")
        app = newApp()
        block()
    }

    /** The selected tab, and what is on its stack and sheets. */
    private val place get() = listOf(app.selectedTab) +
        (app.single ?: app.tabs.first { it.id == app.selectedTab }.layer).stack.flatMap { it.screens }.map { it.title }

    private suspend fun open(link: String) = app.openLink(link)!!.join()
    private suspend fun perform(xml: String) = app.perform(Element.parse(xml.toByteArray()), app.visibleScreen!!)

    /** The server forgets who is signed in, and gives a way back in. */
    private fun signOut() = listOf("/", "/menu", "/orders", "/orders/7").forEach {
        server.on("GET $it", """<app href="/sign-in"/>""", status = 401)
    }
    private suspend fun signIn(start: String = "") {
        server.on("GET /menu", """<screen title="Menu"/>""")
        server.on("GET /orders/7", """<screen title="Order 7"/>""")
        server.on("POST /sign-in", "<app$start>$TABS</app>")
        perform("""<button post="/sign-in"/>""")
    }

    @Test fun aLinkOpensAScreenWhenTheAppWasClosed() = test {
        val controller = HyperController()
        controller.open("http://shop.test/orders/7#top")
        controller.attach(app)
        app.start()
        assertEquals(listOf("orders", "Orders", "Order 7"), place)
        assertEquals(listOf("GET /", "GET /orders/7"), server.requests)
    }

    @Test fun aLinkOpensAScreenInARunningApp() = test {
        app.start()
        perform("""<button get="/bag" open="sheet"/>""")
        open("http://SHOP.test:80/orders/7")
        assertEquals("orders", app.selectedTab)
        assertEquals("Order 7", app.visibleScreen?.title)
        // What was open is still there.
        app.select("menu").join()
        assertEquals(listOf("menu", "Menu", "Bag"), place)
        // A path will do, as in a notification. This one is for no tab in particular.
        open("/sign-up")
        assertEquals(listOf("menu", "Menu", "Bag", "Sign up"), place)
        open("/menu")
        assertEquals(listOf("menu", "Menu"), place)
        open("http://shop.test")
        assertEquals(listOf("menu", "Menu"), place)
    }

    @Test fun aScreenThatIsAlreadyOpenIsFetchedAgain() = test {
        app.start()
        open("/orders/7")
        server.on("GET /orders/7", """<screen title="Order 7, ready"/>""")
        open("/orders/7")
        assertEquals(listOf("Order 7, ready"), app.tabs[1].layer.path.map { it.title })
    }

    @Test fun otherServersAreRefused() = test {
        app.start()
        val before = server.requests.toList()
        for (link in listOf(
            "https://shop.test/menu", "http://shop.test:8080/orders/7", "http://shop.test@evil.test/orders/7",
            "http://user@shop.test/orders/7", "http://user:word@shop.test/orders/7", "http://shop.test.evil.test/orders/7",
            "http://evilshop.test/orders/7", "http://www.shop.test/orders/7", "//evil.test/orders/7", "http:///orders/7",
            "shop://shop.test/orders/7", "javascript:alert(1)", "file:///orders/7", "mailto:a@shop.test",
            "http://shop.test\\@evil.test/",
        )) assertNull(link, app.openLink(link))
        assertEquals(before, server.requests)
        assertEquals(listOf("menu", "Menu"), place)
    }

    @Test fun aLinkWaitsUntilTheUserHasSignedIn() = test {
        signOut()
        open("/orders/7")
        app.start()
        assertEquals(listOf("", "Sign in"), place)
        // The system may end the app meanwhile, such as while the user looks for a code in their mail.
        app = newApp(app.save())
        app.start()
        assertEquals(listOf("", "Sign in"), place)
        signIn(""" start="/sign-up"""")
        assertEquals("Order 7", app.visibleScreen?.title)
        assertEquals("orders", app.selectedTab)
    }

    @Test fun aLinkWaitsInARunningAppToo() = test {
        app.start()
        signOut()
        open("/orders/7")
        assertEquals(listOf("", "Sign in"), place)
        signIn()
        assertEquals("Order 7", app.visibleScreen?.title)
        // Only once.
        signIn()
        assertEquals(listOf("menu", "Menu"), place)
    }

    @Test fun aPublicAddressIsShownAndThenDone() = test {
        signOut()
        open("/sign-up")
        app.start()
        assertEquals("Sign up", app.visibleScreen?.title)
        signIn()
        assertEquals(listOf("menu", "Menu"), place)
    }

    @Test fun theServerCanNameAStart() = test {
        signOut()
        app.start()
        signIn(""" start="/orders/7"""")
        assertEquals("orders", app.selectedTab)
        assertEquals("Order 7", app.visibleScreen?.title)
    }

    @Test fun aScreenSaysWhichTabItBelongsTo() = test {
        app.start()
        open("/receipts/7?a=b")
        assertEquals("orders", app.selectedTab)
        assertEquals("Receipt", app.visibleScreen?.title)
        assertEquals(0, app.tabs[0].layer.path.size)
        // Not when the user got there by themselves.
        app.select("menu").join()
        perform("""<item get="/receipts/7?a=b"/>""")
        assertEquals(listOf("menu", "Menu", "Receipt"), place)
    }

    @Test fun aSheetThatWasOpenedByItsAddressClosesAsAScreen() = test {
        app.start()
        open("/bag")
        app = newApp(app.save())
        app.start()
        assertEquals("Bag", place.last())
        perform("""<button close="sheet"/>""")
        assertEquals(listOf("menu", "Menu"), place)
    }

    @Test fun aLinkOpensOnTopOfWhatIsRestored() = test {
        app.start()
        perform("""<item get="/bag"/>""")
        app = newApp(app.save())
        open("/sign-up")
        app.start()
        assertEquals(listOf("menu", "Menu", "Bag", "Sign up"), place)
    }

    @Test fun anAddressThatLeadsNowhereDoesNotComeBack() = test {
        app.start()
        open("/nothing")
        signIn()
        assertEquals(listOf("menu", "Menu"), place)
    }
}
