package dev.hypernative.ui

import android.app.Application
import android.content.ComponentName
import androidx.activity.ComponentActivity
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.semantics.SemanticsNode
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.semantics.getOrNull
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.assert
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.assertWidthIsEqualTo
import androidx.compose.ui.test.getUnclippedBoundsInRoot
import androidx.compose.ui.test.hasScrollToIndexAction
import androidx.compose.ui.test.junit4.v2.createAndroidComposeRule
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollToIndex
import androidx.compose.ui.test.performTouchInput
import androidx.compose.ui.test.swipeLeft
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.width
import dev.hypernative.core.Element
import dev.hypernative.core.FakeServer
import dev.hypernative.core.HyperApp
import dev.hypernative.core.Layer
import dev.hypernative.core.MemoryStorage
import dev.hypernative.core.Screen
import dev.hypernative.core.ScreenCache
import java.net.URI
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.ExternalResource
import org.junit.rules.RuleChain
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config

/** Which views Compose really makes. LayoutViewTests.swift, carousel_test.dart and carousel.test.ts have the same. */
@RunWith(RobolectricTestRunner::class)
class LayoutViewTest {
    private val compose = createAndroidComposeRule<ComponentActivity>()

    /** The library's own manifest has no such activity. */
    private val activity = object : ExternalResource() {
        override fun before() {
            val app = RuntimeEnvironment.getApplication() as Application
            shadowOf(app.packageManager).addActivityIfNotPresent(ComponentName(app, ComponentActivity::class.java))
        }
    }
    @get:Rule val rules: RuleChain = RuleChain.outerRule(activity).around(compose)

    private val drawn = mutableSetOf<String>()
    private val server = FakeServer()
    private val screen = Screen(URI("http://shop.test/home"))

    private fun show(content: String, more: Registry.() -> Unit = {}) {
        val registry = Registry {
            component("probe") { node ->
                drawn += node.string("name")!!
                val width = node.float("width")?.let { Modifier.width(it.dp) } ?: Modifier.fillMaxWidth()
                Text(node.string("name")!!, width.height((node.float("height") ?: 50f).dp))
            }
            component("own-row") { node ->
                LazyRow { items(node.children, key = { it.key }) { it.Content() } }
            }
            more()
        }
        val app = HyperApp(
            home = URI("http://shop.test/"), transport = server, inputs = registry.inputs, catalogs = registry.catalogs,
            scope = CoroutineScope(Dispatchers.Unconfined), cache = ScreenCache(MemoryStorage()),
        )
        screen.content = Element.parse("<screen title='Home'>$content</screen>".toByteArray())
        compose.setContent {
            MaterialTheme {
                CompositionLocalProvider(LocalSession provides Session(app, registry, true)) { ScreenView(screen, Layer(screen)) }
            }
        }
        compose.waitForIdle()
    }
    private fun probes(range: IntRange, attributes: String = "") = range.joinToString("") { "<probe name='$it' $attributes/>" }

    @Test fun `a long carousel draws only what is in view`() {
        show("<list><item title='A'/></list><carousel>${probes(0..999, "width='100'")}</carousel><list><item title='B'/></list>")
        assertTrue("$drawn", drawn.size in 2..10)
        compose.onNodeWithText("0").performTouchInput { swipeLeft(endX = -2000f) }
        compose.waitForIdle()
        assertTrue("$drawn", drawn.size in 11..200)
        compose.onNodeWithText("B").assertIsDisplayed()
    }

    @Test fun `a component can put its children in a lazy layout of its own`() {
        show("<own-row>${probes(0..999, "width='100'")}</own-row>")
        assertTrue("$drawn", drawn.size in 2..10)
    }

    @Test fun `a carousel is as high as its highest card so far`() {
        show("<carousel spacing='0'><probe name='tall' width='100' height='90'/>${probes(1..50, "width='100'")}</carousel><probe name='below'/>")
        val below = compose.onNodeWithText("below").getUnclippedBoundsInRoot().top
        compose.onNodeWithText("2").performTouchInput { swipeLeft(endX = -2000f) }
        compose.waitForIdle()
        assertEquals(below, compose.onNodeWithText("below").getUnclippedBoundsInRoot().top)
    }

    @Test fun `a card is as wide as it needs to be, or as the server says`() {
        show("<carousel><probe name='wide'/></carousel><carousel><probe name='own' width='60'/></carousel><carousel item-width='120'><probe name='set'/></carousel>")
        compose.onNodeWithText("wide").assertWidthIsEqualTo(280.dp)
        compose.onNodeWithText("own").assertWidthIsEqualTo(60.dp)
        compose.onNodeWithText("set").assertWidthIsEqualTo(120.dp)
    }

    /** How many probes are in each line, from the top. */
    private fun lines() = compose.onAllNodes(SemanticsMatcher("a number") { node -> node.words?.toIntOrNull() != null })
        .fetchSemanticsNodes().groupBy { it.positionInRoot.y }.toSortedMap().values.map { it.size }
    private val SemanticsNode.words get() = config.getOrNull(SemanticsProperties.Text)?.firstOrNull()?.text

    @Test @Config(qualifiers = "w600dp-h500dp") fun `a grid between other things makes only the lines in view`() {
        show("<text>Header</text><grid>${probes(0..999)}</grid><list><item title='A'/></list>")
        assertEquals(3, lines().first())
        assertTrue("$drawn", drawn.size in 9..60)
        // Whole pixels, so one may have a little more.
        assertEquals((600 - 32 - 24) / 3f, compose.onNodeWithText("0").getUnclippedBoundsInRoot().width.value, 1f)
    }

    @Test @Config(qualifiers = "w320dp-h500dp") fun `a narrow grid has one column`() {
        show("<grid>${probes(0..3)}</grid>")
        assertEquals(listOf(1, 1, 1, 1), lines())
    }

    @Test @Config(qualifiers = "w600dp-h500dp", fontScale = 1.5f) fun `a grid has fewer columns with large text`() {
        show("<grid>${probes(0..3)}</grid>")
        assertEquals(listOf(2, 2), lines())
    }

    @Test @Config(qualifiers = "w600dp-h500dp") fun `a grid in a column has columns too`() {
        show("<column><grid>${probes(0..3)}</grid></column>")
        assertEquals(listOf(3, 1), lines())
    }

    @Test @Config(qualifiers = "w600dp-h500dp") fun `the last card of a grid loads more`() {
        val last = "<probe name='last' get='/more' trigger='appear' target='#g' swap='append'/>"
        server.on("GET /more", "<response>${probes(5..8)}</response>")
        show("<grid id='g'>${probes(0..99)}$last</grid>")
        assertEquals(emptyList<String>(), server.requests)
        compose.onNode(hasScrollToIndexAction()).performScrollToIndex(33)
        compose.waitForIdle()
        assertEquals(listOf("GET /more"), server.requests)
        assertTrue("8" in drawn)
    }

    private val row = "<probe name='Row'/>"

    @Test fun `a tap opens and closes a section, with no request`() {
        val section = "<section collapsible='true' header='HEAD' footer='Foot'>$row</section>"
        show("<list>${section.replace("HEAD", "In a list")}</list>")
        val header = compose.onNodeWithText("In a list")
        header.assert(SemanticsMatcher.keyIsDefined(SemanticsActions.Expand))
        compose.onNodeWithText("Row").assertDoesNotExist()
        header.performClick()
        compose.onNodeWithText("Row").assertIsDisplayed()
        compose.onNodeWithText("Foot").assertIsDisplayed()
        header.assert(SemanticsMatcher.keyIsDefined(SemanticsActions.Collapse))
        header.performClick()
        compose.waitForIdle()
        compose.onNodeWithText("Row").assertDoesNotExist()
        compose.onNodeWithText("Foot").assertDoesNotExist()
        assertEquals(emptyList<String>(), server.requests)
    }

    @Test fun `a section after a closed one keeps its header`() {
        show("<list><section collapsible='true' header='More'>$row</section><section header='Next'><item title='Shown'/></section></list>")
        compose.onNodeWithText("Next").assertIsDisplayed()
        compose.onNodeWithText("Shown").assertIsDisplayed()
    }

    @Test fun `a section in a column opens too`() {
        show("<column><section collapsible='true' header='More'>$row</section></column>")
        compose.onNodeWithText("Row").assertDoesNotExist()
        compose.onNodeWithText("More").performClick()
        compose.onNodeWithText("Row").assertIsDisplayed()
    }

    @Test fun `what the user opened stays open, and an error opens a section`() {
        fun list(error: String) = Element.parse(
            "<screen><list><section collapsible='true' header='A'>$row</section><section collapsible='true' header='B'><text-field name='b' $error/></section></list></screen>".toByteArray(),
        )
        show("")
        screen.content = list("")
        compose.onNodeWithText("A").performClick()
        compose.onNodeWithText("Row").assertIsDisplayed()
        screen.content = list("error='Too short'")
        compose.onNodeWithText("Row").assertIsDisplayed()
        compose.onNodeWithText("Too short").assertIsDisplayed()
    }

    @Test fun `an app's own grid takes its place everywhere`() {
        val own: Registry.() -> Unit = { component("grid") { node -> Text("Own ${node.string("n")}") } }
        show("<grid n='1'>${probes(0..2)}</grid><form><grid n='2'/><list><item title='A'/></list></form><slot id='s'><grid n='3'/></slot>", own)
        for (n in 1..3) compose.onNodeWithText("Own $n").assertIsDisplayed()
        assertEquals(emptySet<String>(), drawn)
        screen.content = Element.parse("<screen><grid n='4'>${probes(0..2)}</grid></screen>".toByteArray())
        compose.onNodeWithText("Own 4").assertIsDisplayed()
        assertEquals(emptySet<String>(), drawn)
    }
}
