package dev.hypernative.map

import android.view.accessibility.AccessibilityManager
import androidx.compose.material3.MaterialTheme
import androidx.compose.ui.platform.ViewRootForTest
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.semantics.getOrNull
import androidx.compose.ui.test.assertHasClickAction
import androidx.compose.ui.test.assertHasNoClickAction
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.assertIsNotSelected
import androidx.compose.ui.test.assertIsSelected
import androidx.compose.ui.test.getUnclippedBoundsInRoot
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onAllNodesWithText
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performTouchInput
import androidx.compose.ui.test.swipe
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.unit.dp
import dev.hypernative.core.HyperWords
import dev.hypernative.core.Request
import dev.hypernative.core.Response
import dev.hypernative.core.Transport
import dev.hypernative.ui.HyperView
import dev.hypernative.ui.Registry
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.Shadows.shadowOf

/** What a map shows, and what a pin does. MapTests.swift, map_test.dart and map.test.ts have the same. */
@RunWith(RobolectricTestRunner::class)
class MapTest {
    @get:Rule val compose = createComposeRule()

    private val answers = mutableMapOf<String, String>()
    private val requests = mutableListOf<String>()

    private fun open(xml: String, registry: Registry = Registry { addMap(MapTiles("http://127.0.0.1:1/{z}/{x}/{y}.png", mapOf("© Mapmakers" to "https://maps.test/copyright"))) }, words: HyperWords = HyperWords()) {
        answers["GET /"] = """<app href="/shops"/>"""
        answers["GET /shops"] = """<screen title="Shops">$xml</screen>"""
        val transport = object : Transport {
            override suspend fun send(request: Request): Response {
                val key = "${request.method} ${request.url.path}"
                requests += key
                val answer = answers[key]
                return Response(if (answer == null) 404 else 200, request.url, mapOf("content-type" to "application/vnd.hyper+xml"), (answer ?: "").toByteArray())
            }
        }
        compose.setContent { MaterialTheme { HyperView("http://shop.test/", registry, transport = transport, words = words) } }
        compose.waitForIdle()
    }

    private val shops = """
        <map id="shops" label="Shops near you">
          <pin id="soho" latitude="51.51" longitude="-0.13" title="Soho" get="/shops/soho" target="#none"/>
          <slot id="more"><pin latitude="51.45" longitude="-0.2" title="Putney" selected="true"/></slot>
          <pin latitude="91" longitude="0" title="Nowhere"/>
          <pin title="Nowhere"/>
          <fallback><text>Old</text></fallback>
        </map>"""

    private fun pin(title: String) = compose.onNodeWithContentDescription(title)
    private fun place(title: String) = pin(title).getUnclippedBoundsInRoot()

    @Test fun showsAllPinsAtFirst() {
        open(shops)
        val map = place("Shops near you")
        for (title in listOf("Soho", "Putney")) {
            pin(title).assertIsDisplayed()
            val bounds = place(title)
            assertTrue("$bounds in $map", bounds.left >= map.left && bounds.right <= map.right && bounds.top >= map.top && bounds.bottom <= map.bottom)
        }
        // As close as they allow, and not the whole world.
        assertTrue(place("Putney").bottom - place("Soho").bottom > 60.dp)
        pin("Nowhere").assertDoesNotExist()
    }

    @Test fun aScreenReaderCanReachEachPin() {
        open(shops)
        pin("Soho").assertHasClickAction().assertIsNotSelected()
        // It has nothing to do.
        pin("Putney").assertHasNoClickAction().assertIsSelected()
        assertEquals(true, compose.onNodeWithContentDescription("Shops near you").fetchSemanticsNode().config.getOrNull(SemanticsProperties.IsTraversalGroup))
    }

    /** What Android tells TalkBack, which leaves out what it takes for covered. */
    @Test fun nothingCoversAPin() {
        val manager = RuntimeEnvironment.getApplication().getSystemService(AccessibilityManager::class.java)
        shadowOf(manager).setEnabled(true)
        shadowOf(manager).setTouchExplorationEnabled(true)
        open(shops)
        for (title in listOf("Shops near you", "Soho", "Putney")) {
            val node = pin(title).fetchSemanticsNode()
            val view = (node.root as ViewRootForTest).view
            assertNotNull(title, view.accessibilityNodeProvider.createAccessibilityNodeInfo(node.id))
        }
    }

    @Test fun aPinRunsItsControl() {
        open(shops.replace("target=\"#none\"", "open=\"sheet\""))
        answers["GET /shops/soho"] = """<screen title="Soho"><text>Open until 6</text></screen>"""
        pin("Soho").performClick()
        compose.waitForIdle()
        assertEquals("GET /shops/soho", requests.last())
        compose.onNodeWithText("Open until 6").assertExists()
    }

    @Test fun anUpdateChangesThePinsAndNotTheCamera() {
        open(shops)
        answers["GET /shops/soho"] = """
            <response>
              <update target="#soho" selected="true"/>
              <update target="#more" swap="inner"><pin latitude="51.5" longitude="-0.14" title="Mayfair"/></update>
            </response>"""
        val before = place("Soho")
        pin("Soho").performClick()
        compose.waitForIdle()
        pin("Soho").assertIsSelected()
        pin("Mayfair").assertExists()
        pin("Putney").assertDoesNotExist()
        assertEquals(before.left, place("Soho").left)
        assertEquals(before.bottom, place("Soho").bottom)
    }

    @Test fun pinsThatComeLaterAreAllShownOnce() {
        open("""<button label="Find" get="/find" target="#none"/><map id="shops" label="Map"/>""")
        answers["GET /find"] = """<response><update target="#shops" swap="inner"><pin latitude="51.51" longitude="-0.13" title="Soho"/></update></response>"""
        compose.onNodeWithText("Find").performClick()
        compose.waitForIdle()
        val map = place("Map")
        val bounds = place("Soho")
        assertEquals(((map.left + map.right) / 2).value, ((bounds.left + bounds.right) / 2).value, 1.5f)
        assertTrue(bounds.top >= map.top && bounds.bottom <= map.bottom)
    }

    @Test fun aDragMovesTheMapAndNotTheScreen() {
        open(shops + "<column>" + "<text>Line</text>".repeat(60) + "</column>")
        val map = place("Shops near you")
        val before = place("Soho")
        pin("Shops near you").performTouchInput { swipe(center, center + Offset(0f, -40f), durationMillis = 500) }
        compose.waitForIdle()
        assertEquals(map.top, place("Shops near you").top)
        assertTrue(place("Soho").top < before.top - 10.dp)
    }

    @Test fun saysWhoMadeTheMap() {
        open(shops)
        compose.waitUntil(5_000) { compose.onAllNodesWithText("© Mapmakers").fetchSemanticsNodes().isNotEmpty() }
    }

    @Test fun whatHasNoNameIsReadInTheAppsWords() {
        open("""<map><pin latitude="51.51" longitude="-0.13"/></map>""", words = HyperWords(map = "Karte", pin = "Ort"))
        pin("Karte").assertExists()
        pin("Ort").assertExists()
    }

    @Test fun anAppWithoutThePackageShowsTheFallback() {
        open(shops, Registry())
        pin("Shops near you").assertDoesNotExist()
        compose.onNodeWithText("Old").assertExists()
    }
}
