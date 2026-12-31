package dev.hypernative.core

import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.ui.graphics.Color
import dev.hypernative.ui.HyperTheme
import dev.hypernative.ui.merge
import java.net.URI
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Test

/** The same tests as ServerThemeTests.swift. */
class ServerThemeTest {
    private val server = FakeServer()
    private val storage = MemoryStorage()
    private lateinit var app: HyperApp

    private fun test(block: suspend CoroutineScope.() -> Unit) = runBlocking {
        server.on("GET /", """<app href="/home" theme="/theme"/>""")
        server.on("GET /home", """<screen title="Home"/>""")
        server.on("POST /out", """<app href="/home"/>""")
        theme("#112233")
        block()
    }

    private fun theme(accent: String) = server.on(
        "GET /theme", """<theme><color name="accent" value="$accent" dark="#AABBCC"/></theme>""",
        headers = mapOf("etag" to "\"$accent\""),
    )

    /** As if the process had ended. */
    private suspend fun CoroutineScope.start() {
        app = HyperApp(
            home = URI("http://shop.test/"), transport = server, inputs = emptyMap(), catalogs = listOf("core/1"),
            scope = this, cache = ScreenCache(storage),
        )
        app.start()
        delay(30)
    }

    private fun color(rgb: Int) = rgb or (0xFF shl 24)
    private fun parse(xml: String) = Element.parse(xml.toByteArray())
    private suspend fun signOut() = app.perform(parse("""<button post="/out"/>"""), app.visibleScreen!!)
    private val accent get() = app.theme.colors["accent"]?.light
    private val asked get() = server.requests.filter { it.startsWith("GET /theme") }

    @Test fun theThemeIsFetchedAndSaved() = test {
        start()
        assertEquals(mapOf("accent" to ServerTheme.Pair(color(0x112233), color(0xAABBCC))), app.theme.colors)
        server.isDown = true
        start()
        assertNotNull(app.shellError)
        assertEquals(color(0x112233), accent)
    }

    @Test fun theSavedOneShowsUntilANewOneArrives() = test {
        start()
        theme("#445566")
        var before: Int? = null
        server.during["GET /"] = { before = accent }
        start()
        assertEquals(color(0x112233), before)
        assertEquals(color(0x445566), accent)
        start()
        assertEquals(listOf("GET /theme", "GET /theme", "GET /theme 304"), asked)
        assertEquals(color(0x445566), accent)
    }

    @Test fun aNewThemeReplacesTheLastOneWhole() = test {
        start()
        server.on("GET /theme", """<theme><color name="row" value="#010203"/></theme>""")
        start()
        assertEquals(mapOf("row" to ServerTheme.Pair(color(0x010203), color(0x010203))), app.theme.colors)
    }

    @Test fun aBadAnswerChangesNothing() = test {
        start()
        for ((xml, status) in listOf("" to 500, """<app href="/sign-in"/>""" to 401, "<screen/>" to 200, "<theme>" to 200)) {
            server.on("GET /theme", xml, status)
            start()
            assertEquals(xml, color(0x112233), accent)
            assertEquals("Home", app.visibleScreen?.title)
        }
    }

    @Test fun aShellWithoutAThemeGoesBackToTheAppsOwn() = test {
        start()
        signOut()
        assertEquals(ServerTheme(), app.theme)
        assertNull(storage.files["theme.json"])
    }

    @Test fun anAnswerForAnEarlierShellIsDropped() = test {
        server.during["GET /theme"] = { signOut() }
        start()
        assertEquals(ServerTheme(), app.theme)
        assertNull(storage.files["theme.json"])
    }

    @Test fun aThemeOnAnotherServerIsNotFetched() = test {
        server.on("GET /", """<app href="/home" theme="http://other.test/theme"/>""")
        start()
        assertEquals(emptyList<String>(), asked)
    }

    @Test fun aColorThatCanNotBeReadIsLeftOut() {
        val theme = ServerTheme.of(
            parse(
                """
                <theme>
                  <color name="accent" value="red"/><color name="row" value="#12345"/><color name="danger" value="#+12345"/>
                  <color name="warning" value="#123456" dark="black"/><color value="#123456"/><color name="success" value="#00fF00"/>
                </theme>
                """.trimIndent(),
            ),
        )
        assertEquals(mapOf("success" to ServerTheme.Pair(color(0x00FF00), color(0x00FF00))), theme.colors)
    }

    @Test fun theBarsColorsComeAsAPair() {
        fun merged(colors: String, isDark: Boolean = false) =
            HyperTheme(bar = Color.Blue, onBar = Color.Cyan).merge(ServerTheme.of(parse("<theme>$colors</theme>")), isDark)
        val bar = """<color name="bar" value="#ffff00" dark="#000080"/>"""
        val onBar = """<color name="on-bar" value="#ff0000"/>"""
        assertEquals(Color.Cyan, merged("").barContent)
        // The app's own goes with its own bar.
        assertEquals(Color.Yellow to Color.Black, merged(bar).run { this.bar to barContent })
        assertEquals(Color.White, merged(bar, isDark = true).barContent)
        assertEquals(Color.Yellow to Color.Red, merged(bar + onBar).run { this.bar to barContent })
        assertEquals(Color.Blue to Color.Red, merged(onBar).run { this.bar to barContent })
        assertNull(HyperTheme().barContent)
        assertEquals(Color.Black, HyperTheme(bar = Color.White).barContent)
    }

    @Test fun whatTheServerLeavesOutStaysAsTheAppHasIt() {
        val theme = ServerTheme.of(parse("""<theme><color name="accent" value="#ffff00"/><color name="row" value="#010203"/></theme>"""))
        val light = lightColorScheme(surfaceContainerLow = Color.Cyan)
        with(light.merge(theme)) {
            assertEquals(Color.Yellow, primary)
            assertEquals(Color.Black, onPrimary)
            assertEquals(Color(0xFF010203), surfaceContainerLowest)
            assertEquals(light.surfaceContainerHigh, surfaceContainerHigh)
            assertEquals(Color.Cyan, surfaceContainerLow)
            assertEquals(light.error, error)
        }
        assertEquals(Color(0xFF010203), darkColorScheme().merge(theme).surfaceContainerHigh)
        assertEquals(light.toString(), light.merge(ServerTheme()).toString())
    }
}
