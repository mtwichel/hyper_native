package dev.hypernative.core

import java.net.URI
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** The same as SignInTests.swift. */
class SignInTest {
    private val server = FakeServer()
    private val page = "https://id.test/authorize?client_id=1&state=s1&code_challenge=x"
    private val opened = mutableListOf<String?>()
    private var result = CompletableDeferred<SignIn.Result>()

    private suspend fun CoroutineScope.start(saved: String? = null): HyperApp {
        server.on("GET /", "<app href=\"/sign-in\"/>", 401)
        server.on(
            "GET /sign-in",
            """<screen title="Sign in"><button id="go" post="/start"/>
            <button id="direct" get="${page.replace("&", "&amp;")}" open="auth" callback="/callback"/></screen>""",
        )
        server.on("POST /start", "", 204, mapOf("nav-open" to "auth /callback $page"))
        server.on("GET /callback?code=c&state=s1", "<app href=\"/home\"/>", headers = mapOf("nav-message" to "success Welcome"))
        server.on("GET /callback?cancelled=true", "", 204, mapOf("nav-message" to "Cancelled"))
        server.on("GET /home", "<screen title=\"Home\"/>")
        return HyperApp(
            home = URI("http://shop.test/"), transport = server, inputs = emptyMap(), catalogs = emptyList(), scope = this,
            cache = ScreenCache(MemoryStorage()), saved = saved,
            signIn = {
                opened += it?.toString()
                result.await()
            },
        ).also { it.start() }
    }

    private suspend fun HyperApp.tap(id: String) {
        val screen = visibleScreen!!
        tap(screen.content!!.first { it.id == id }!!, screen).join()
        delay(20)
    }

    private suspend fun end(with: SignIn.Result) {
        result.complete(with)
        delay(20)
        result = CompletableDeferred()
    }

    @Test fun theWayBackAsksForTheCallback() = runBlocking {
        for (id in listOf("go", "direct")) {
            val app = start()
            app.tap(id)
            assertEquals(page, opened.last())
            end(SignIn.Result.Returned("com.example.app:/sign-in?code=c&state=s1#_"))
            assertEquals(listOf("GET /callback?code=c&state=s1", "GET /home"), server.requests.takeLast(2))
            assertEquals("Home", app.visibleScreen?.title)
            assertEquals("Welcome", app.message?.text)
        }
    }

    @Test fun someoneElsesCallbackIsRefusedWithoutARequest() = runBlocking {
        for (address in listOf("x:/?code=evil&state=s2", "x:/?code=evil", "x:/", "x:/?state=s2&state=s1", "x:/?code=evil#state=s1", "x:/?state=%zz")) {
            val app = start()
            app.tap("go")
            end(SignIn.Result.Returned(address))
            assertEquals(address, "POST /start", server.requests.last())
            assertEquals("Signing in didn't work. Please try again.", app.message?.text)
            assertEquals("Sign in", app.visibleScreen?.title)
        }
    }

    @Test fun onlyTheLatestSignInCounts() = runBlocking {
        val app = start()
        app.tap("go")
        val first = result
        result = CompletableDeferred()
        app.tap("go")
        first.complete(SignIn.Result.Returned("x:/?code=c&state=s1"))
        delay(20)
        assertEquals("POST /start", server.requests.last())
        end(SignIn.Result.Returned("x:/?code=c&state=s1"))
        assertEquals("GET /home", server.requests.last())
    }

    @Test fun theServerHearsOfACancelledOne() = runBlocking {
        val app = start()
        app.tap("go")
        end(SignIn.Result.Cancelled)
        assertEquals("GET /callback?cancelled=true", server.requests.last())
        assertEquals("Sign in", app.visibleScreen?.title)
        assertEquals("Cancelled", app.message?.text)
        server.on("GET /callback?cancelled=true", "", 404)
        app.tap("go")
        end(SignIn.Result.Cancelled)
        assertNull(app.visibleScreen?.errorMessage)
    }

    @Test fun aPageThatCannotBeOpenedSaysSo() = runBlocking {
        val app = start()
        app.tap("go")
        end(SignIn.Result.Failed)
        assertEquals("POST /start", server.requests.last())
        assertEquals("Couldn't open the page to sign in.", app.message?.text)
    }

    @Test fun whatIsNotAPageForSigningInDoesNotOpen() = runBlocking {
        for (open in listOf(
            "auth /callback https://id.test/authorize", "auth https://evil.test/callback https://id.test/?state=1",
            "auth /callback javascript:alert(1)//?state=1", "auth /callback mailto:a@b.test?state=1", "auth /callback",
        )) {
            val app = start()
            server.on("POST /start", "", 204, mapOf("nav-open" to open))
            app.tap("go")
            assertTrue(open, opened.isEmpty())
        }
    }

    @Test fun aSignInGoesOnAfterAndroidEndedTheApp() = runBlocking {
        val app = start()
        app.tap("go")
        val saved = app.save()
        end(SignIn.Result.Failed)
        val next = start(saved)
        assertEquals(listOf(page, null), opened)
        end(SignIn.Result.Returned("x:/?code=c&state=s1"))
        assertEquals("Home", next.visibleScreen?.title)
        assertFalse("s1" in next.save()!!)
    }
}
