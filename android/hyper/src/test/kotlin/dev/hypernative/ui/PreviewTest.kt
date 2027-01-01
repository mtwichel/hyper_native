package dev.hypernative.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.asAndroidBitmap
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.test.captureToImage
import androidx.compose.ui.test.hasSetTextAction
import androidx.compose.ui.test.junit4.v2.createComposeRule
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performTextInput
import androidx.compose.ui.unit.dp
import dev.hypernative.core.SentRequests
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/** PreviewTests.swift, preview_test.dart and preview.test.ts have the same. */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [36])
class PreviewTest {
    @get:Rule val compose = createComposeRule()
    private val sent = SentRequests()
    private var markup by mutableStateOf("")
    private var accent by mutableStateOf(Color.Yellow)

    private val registry = Registry(catalog = "coffee/1") {
        component("drink-card") { node ->
            Row(Modifier.width(280.dp).background(MaterialTheme.colorScheme.primary).padding(16.dp)) {
                Text(node.string("name").orEmpty(), Modifier.weight(1f))
                Text(node.string("price").orEmpty())
            }
        }
        input("star-rating", default = { "0" }) { node ->
            TextButton(onClick = { node.value = "${node.value.toInt() + 1}" }) { Text("${node.value} stars") }
        }
    }

    private fun draw(text: String) {
        markup = text
        compose.setContent {
            MaterialTheme(lightColorScheme(primary = accent)) {
                Box { HyperPreview(markup, registry, Modifier.testTag("preview"), sent) }
            }
        }
    }

    private fun tap(text: String) = compose.onNodeWithText(text).performClick()

    @Test fun aPictureChangesWithTheMarkupAndTheTheme() {
        fun picture() = compose.onNodeWithTag("preview").captureToImage().asAndroidBitmap()
        draw("<drink-card name=\"Latte\" price=\"$4.50\"/>")
        val latte = picture()
        assertEquals(280, latte.width)
        assertTrue(latte.sameAs(picture()))
        markup = "<drink-card name=\"Mocha\" price=\"$4.50\"/>"
        val mocha = picture()
        assertFalse(latte.sameAs(mocha))
        accent = Color.Cyan
        assertFalse(mocha.sameAs(picture()))
    }

    @Test fun aTapSaysWhatWouldHaveBeenSent() {
        draw(
            """<drink-card name="Latte" get="/menu/latte?size=large" open="push"/>
            <drink-card name="Mocha" delete="/bag/7" confirm="Remove it?"/>
            <form post="/reviews" id="review"><star-rating name="stars" value="4"/><text-field name="words"/></form>
            <button label="Send" submit="review"/>""",
        )
        tap("Latte")
        tap("Mocha")
        tap("4 stars")
        compose.onNodeWithText("5 stars").assertExists()
        compose.onNode(hasSetTextAction()).performTextInput("Very good")
        tap("Send")
        // No screen opened, so everything is still there.
        tap("Latte")
        compose.waitForIdle()
        assertEquals(
            listOf("GET /menu/latte?size=large", "DELETE /bag/7", "POST /reviews stars=5&words=Very+good", "GET /menu/latte?size=large"),
            sent.requests,
        )
    }

    @Test fun anInputThatSavesItself() {
        draw("<star-rating name=\"stars\" put=\"/stars\"/>")
        tap("0 stars")
        compose.waitForIdle()
        assertEquals(listOf("PUT /stars stars=1"), sent.requests)
    }

    @Test fun whatIsWrongIsSaid() {
        draw("<text>")
        compose.onNodeWithText("Line 1", substring = true).assertExists()
        markup = "<text>Good</text>"
        compose.onNodeWithText("Good").assertExists()
    }

    @Test fun aWholeScreen() {
        draw("<screen title=\"Menu\"><list><item title=\"Latte\" get=\"/menu/latte\"/></list></screen>")
        compose.onNodeWithText("Menu").assertExists()
        tap("Latte")
        compose.waitForIdle()
        assertEquals(listOf("GET /menu/latte"), sent.requests)
    }

    /** The field itself, as the user meets it. PhoneTest has the rest. */
    @Test fun aPhoneNumberIsFormattedWhileItIsTyped() {
        draw("<form post=\"/me\" id=\"f\"><text-field name=\"p\" kind=\"phone\" country=\"US\"/></form><button label=\"Send\" submit=\"f\"/>")
        for (key in "2125550123") compose.onNode(hasSetTextAction()).performTextInput(key.toString())
        compose.onNodeWithText("(212) 555-0123").assertExists()
        tap("Send")
        compose.waitForIdle()
        assertEquals(listOf("POST /me p=%2B12125550123"), sent.requests)
    }
}
