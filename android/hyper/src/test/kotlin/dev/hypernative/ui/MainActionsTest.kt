package dev.hypernative.ui

import androidx.compose.material3.MaterialTheme
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.getUnclippedBoundsInRoot
import androidx.compose.ui.test.hasScrollAction
import androidx.compose.ui.test.hasSetTextAction
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onAllNodesWithText
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performSemanticsAction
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
class MainActionsTest {
    @get:Rule val compose = createComposeRule()
    private lateinit var server: FakeServer

    private fun open(button: String) {
        server = FakeServer().apply {
            on("GET /", "<app><tab id='a' title='Menu' href='/a'/><tab id='b' title='Bag' href='/b'/></app>")
            on(
                "GET /a",
                "<screen title='Shop'><toolbar>$button</toolbar><form id='bag' post='/order'><text-field name='note' value='Hot'/></form>" +
                    "<list>${(0 until 30).joinToString("") { "<item title='Row $it'/>" }}</list></screen>",
            )
            on("POST /order", "<update target='#none'/>")
        }
        compose.setContent { MaterialTheme { HyperView("http://${System.nanoTime()}.test/", Registry {}, transport = server) } }
        compose.waitUntil(10_000) { compose.onAllNodesWithText("Order").fetchSemanticsNodes().isNotEmpty() }
        compose.waitForIdle()
    }

    private fun bounds(text: String) = compose.onNodeWithText(text, substring = true).getUnclippedBoundsInRoot()

    private fun check(placement: String) {
        open("<button placement='$placement' label='Order' submit='bag'/>")
        compose.onNodeWithText("Bag").assertIsDisplayed()
        assertTrue(bounds("Order").bottom < bounds("Bag").top)
        compose.onNode(hasScrollAction() and !hasSetTextAction()).performSemanticsAction(SemanticsActions.ScrollBy) { it(0f, 9000f) }
        compose.waitForIdle()
        assertTrue(bounds("Row 29").bottom < bounds("Order").top)
        compose.onNodeWithText("Order").performClick()
        compose.waitUntil(10_000) { server.requests.any { "POST /order" in it } }
    }

    @Test
    fun `a floating button stays with the tabs, off the end of the content`() = check("floating")

    @Test
    fun `a pinned button stays with the tabs, off the end of the content`() = check("pinned")

    @Test
    fun `a disabled one does nothing`() {
        open("<button placement='floating' label='Order' disabled='true' submit='bag'/>")
        val before = server.requests.size
        compose.onNodeWithText("Order").performClick()
        compose.waitForIdle()
        assertEquals(before, server.requests.size)
    }
}
