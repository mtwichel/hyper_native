package dev.hypernative.ui

import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.getUnclippedBoundsInRoot
import androidx.compose.ui.test.hasScrollAction
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onAllNodesWithText
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.onRoot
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

/** Draws real screens. */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [35], qualifiers = "w400dp-h800dp")
class ContainerTest {
    @get:Rule val compose = createComposeRule()

    /** The players that have started, as a video does. */
    private val started = mutableListOf<String>()

    private fun show(content: String) {
        val server = FakeServer().apply {
            on("GET /", "<app href='/home'/>")
            on("GET /home", "<screen title='Home'>$content</screen>")
            on("GET /question", "<list id='quiz'><item title='Answer'/></list>")
            on("GET /explanation", "<text id='quiz'>Because</text>")
        }
        val registry = Registry {
            component("player") { node ->
                val name = node.string("name").orEmpty()
                remember { started += name }
                Box(Modifier.fillMaxWidth().height(60.dp)) { Text("Player $name") }
            }
        }
        compose.setContent { MaterialTheme { HyperView("http://${System.nanoTime()}.test/", registry, transport = server) } }
        compose.waitUntil(10_000) { compose.onAllNodes(hasScrollAction()).fetchSemanticsNodes().isNotEmpty() }
        compose.waitForIdle()
    }

    private fun tap(label: String, shows: String) {
        compose.onNodeWithText(label).performClick()
        compose.waitUntil(10_000) { compose.onAllNodesWithText(shows).fetchSemanticsNodes().isNotEmpty() }
        compose.waitForIdle()
    }

    private fun scroll(by: Float) {
        compose.onNode(hasScrollAction()).performSemanticsAction(SemanticsActions.ScrollBy) { it(0f, by) }
        compose.waitForIdle()
    }

    private fun top(text: String) = compose.onNodeWithText(text).getUnclippedBoundsInRoot().top

    private val buttons = "<button label='Question' get='/question' target='#quiz'/><button label='Explanation' get='/explanation' target='#quiz'/>"

    @Test
    fun `a swap that adds or removes the only list leaves the rest alone`() {
        val filler = (0 until 40).joinToString("") { "<text>Line $it</text>" }
        show("<player name='a'/><form>$buttons<text id='quiz'>Ready</text><player name='b'/></form>$filler")
        scroll(80f)
        val before = top("Question")
        tap("Question", shows = "Answer")
        compose.onNodeWithText("Answer").assertIsDisplayed()
        assertEquals(listOf("a", "b"), started)
        assertTrue("${top("Question")} $before", (top("Question") - before).value in -5f..5f)
        tap("Explanation", shows = "Because")
        compose.onNodeWithText("Because").assertIsDisplayed()
        assertEquals(listOf("a", "b"), started)
        assertTrue("${top("Question")} $before", (top("Question") - before).value in -5f..5f)
        // What was scrolled away is still there.
        scroll(1500f)
        scroll(-5000f)
        assertEquals(listOf("a", "b"), started)
    }

    @Test
    fun `a long list draws only the rows in view`() {
        show("<text>Header</text><list>${(0 until 500).joinToString("") { "<player name='$it'/>" }}</list>")
        assertTrue("${started.size}", started.size in 4..40)
    }

    @Test
    fun `a plain list goes from edge to edge, and stays lazy`() {
        show("<list style='plain'>${(0 until 500).joinToString("") { "<player name='$it'/>" }}</list>")
        assertTrue("${started.size}", started.size in 4..40)
        assertEquals(0.dp, compose.onNodeWithText("Player 0").getUnclippedBoundsInRoot().left)
    }

    @Test
    fun `an empty state is centered, and gives way to a list`() {
        show("<empty id='quiz' title='None'><button label='Question' get='/question' target='#quiz'/></empty>")
        val (title, button) = top("None") to compose.onNodeWithText("Question").getUnclippedBoundsInRoot().bottom
        val middle = (title + button) / 2
        val height = compose.onRoot().getUnclippedBoundsInRoot().bottom
        // Below the bar.
        assertTrue("$middle of $height", middle > height * 0.45f && middle < height * 0.6f)
        tap("Question", shows = "Answer")
        compose.onNodeWithText("Answer").assertIsDisplayed()
    }
}
