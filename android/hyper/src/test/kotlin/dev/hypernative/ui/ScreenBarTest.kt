package dev.hypernative.ui

import androidx.compose.material3.MaterialTheme
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.getUnclippedBoundsInRoot
import androidx.compose.ui.test.hasScrollAction
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import androidx.compose.ui.test.onAllNodesWithText
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performSemanticsAction
import androidx.compose.ui.unit.dp
import dev.hypernative.core.FakeServer
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [35], qualifiers = "w400dp-h800dp")
class ScreenBarTest {
    @get:Rule val compose = createAndroidComposeRule<androidx.activity.ComponentActivity>()

    private fun open(bar: String, first: String = "<image src='/a.jpg' label='Picture'/>") {
        val server = FakeServer().apply {
            on("GET /", "<app href='/home'/>")
            on("GET /home", "<screen title='Home'><button label='Go' get='/trip' open='push'/></screen>")
            on(
                "GET /trip",
                "<screen title='Trip' bar='$bar'><toolbar><button label='Share' icon='share' get='/s'/></toolbar>$first<text>Words</text>" +
                    "<list>${(0 until 30).joinToString("") { "<item title='Row $it'/>" }}</list></screen>",
            )
        }
        compose.setContent { MaterialTheme { HyperView("http://${System.nanoTime()}.test/", Registry {}, transport = server) } }
        await("Go")
        compose.onNodeWithText("Go").performClick()
        await("Words")
    }

    private fun await(text: String) {
        compose.waitUntil(10_000) { compose.onAllNodesWithText(text).fetchSemanticsNodes().isNotEmpty() }
        compose.waitForIdle()
    }

    private fun scroll(by: Float) {
        compose.onNode(hasScrollAction()).performSemanticsAction(SemanticsActions.ScrollBy) { it(0f, by) }
        compose.waitForIdle()
    }

    @Test
    fun `an overlay bar gets its title once the picture has scrolled away`() {
        open("overlay")
        val picture = compose.onNodeWithContentDescription("Picture").getUnclippedBoundsInRoot()
        assertEquals(listOf(0.dp, 0.dp, 400.dp), listOf(picture.left, picture.top, picture.right))
        compose.onNodeWithContentDescription("Back").assertIsDisplayed()
        compose.onNodeWithText("Trip").assertDoesNotExist()
        scroll(500f)
        compose.onNodeWithText("Trip").assertIsDisplayed()
        scroll(-900f)
        compose.onNodeWithText("Trip").assertDoesNotExist()
    }

    @Test
    fun `a hidden bar still lets the system go back`() {
        open("hidden")
        compose.onNodeWithContentDescription("Back").assertDoesNotExist()
        assertEquals(0.dp, compose.onNodeWithContentDescription("Picture").getUnclippedBoundsInRoot().top)
        compose.runOnUiThread { compose.activity.onBackPressedDispatcher.onBackPressed() }
        compose.waitForIdle()
        compose.onNodeWithText("Go").assertIsDisplayed()
        compose.onNodeWithText("Words").assertDoesNotExist()
    }

    @Test
    fun `without a picture, content stays below the bar`() {
        open("overlay", first = "")
        compose.onNodeWithText("Trip").assertIsDisplayed()
        assertTrue(compose.onNodeWithText("Words").getUnclippedBoundsInRoot().top >= 64.dp)
    }
}
