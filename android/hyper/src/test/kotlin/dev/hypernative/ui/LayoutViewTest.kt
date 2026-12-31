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
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.assertWidthIsEqualTo
import androidx.compose.ui.test.getUnclippedBoundsInRoot
import androidx.compose.ui.test.junit4.v2.createAndroidComposeRule
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performTouchInput
import androidx.compose.ui.test.swipeLeft
import androidx.compose.ui.unit.dp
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
    private val screen = Screen(URI("http://shop.test/home"))

    private fun show(content: String) {
        val registry = Registry {
            component("probe") { node ->
                drawn += node.string("name")!!
                val width = node.float("width")?.let { Modifier.width(it.dp) } ?: Modifier.fillMaxWidth()
                Text(node.string("name")!!, width.height((node.float("height") ?: 50f).dp))
            }
            component("own-row") { node ->
                LazyRow { items(node.children, key = { it.key }) { it.Content() } }
            }
        }
        val app = HyperApp(
            home = URI("http://shop.test/"), transport = FakeServer(), inputs = registry.inputs, catalogs = registry.catalogs,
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
}
