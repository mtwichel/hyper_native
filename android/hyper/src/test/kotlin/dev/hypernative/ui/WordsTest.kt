package dev.hypernative.ui

import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.test.hasSetTextAction
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onAllNodesWithText
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performTextInput
import dev.hypernative.core.FakeServer
import dev.hypernative.core.HyperWords
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

/** WordsTests.swift, words_test.dart and words.test.ts have the same. */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [35], qualifiers = "w400dp-h800dp")
class WordsTest {
    @get:Rule val compose = createComposeRule()
    private val server = FakeServer()
    private var words by mutableStateOf(HyperWords())

    private fun open(content: String, words: HyperWords, shows: String) {
        this.words = words
        server.on("GET /", "<app href='/home'/>")
        server.on("GET /home", "<screen title='Home'>$content</screen>")
        val url = "http://${System.nanoTime()}.test/"
        compose.setContent { MaterialTheme { HyperView(url, Registry(), transport = server, words = this.words) } }
        waitFor(shows)
    }

    private fun waitFor(text: String) {
        compose.waitUntil(10_000) { compose.onAllNodesWithText(text).fetchSemanticsNodes().isNotEmpty() }
        compose.waitForIdle()
    }

    @Test fun aMessageForAnUnreachableServerIsTheApps() {
        server.isDown = true
        open("", HyperWords(unreachable = "Der Server ist nicht erreichbar.", retry = "Erneut versuchen"), shows = "Erneut versuchen")
        compose.onNodeWithText("Der Server ist nicht erreichbar.").assertExists()
    }

    @Test fun whatIsLeftOutIsEnglish() {
        server.isDown = true
        open("", HyperWords(retry = "Erneut versuchen"), shows = "Erneut versuchen")
        compose.onNodeWithText("Couldn't load this").assertExists()
        compose.onNodeWithText("Can't reach the server. Check your connection and try again.").assertExists()
    }

    @Test fun theButtonsOfAQuestionAreTheApps() {
        open(
            "<form guard='Änderungen verwerfen?'><text-field name='note'/></form><button label='Weg' delete='/draft' guard='screen'/>",
            HyperWords(discard = "Verwerfen", cancel = "Abbrechen"), shows = "Weg",
        )
        compose.onNode(hasSetTextAction()).performTextInput("Heiß")
        compose.onNodeWithText("Weg").performClick()
        waitFor("Änderungen verwerfen?")
        compose.onNodeWithText("Verwerfen").assertExists()
        compose.onNodeWithText("Abbrechen").assertExists()
    }

    @Test fun aLabelThatIsOnlyReadAloudIsTheApps() {
        open(
            "<stepper name='cups' label='Tassen' value='1'/><countdown seconds='90'/>",
            HyperWords(increase = { "$it erhöhen" }, timeLeft = "Restzeit", duration = { _, minutes, seconds -> "$minutes min $seconds s" }),
            shows = "Tassen",
        )
        compose.onNodeWithContentDescription("Tassen erhöhen").assertExists()
        compose.onNodeWithContentDescription("Restzeit: 1 min", substring = true).assertExists()
    }

    @Test fun newWordsShowWithoutLosingWhatWasTyped() {
        open("<text-field name='note' label='Note'/><date-field name='day' label='Day'/><button label='Send' post='/send'/>", HyperWords(), shows = "Choose")
        compose.onNode(hasSetTextAction()).performTextInput("Hot")
        words = HyperWords(choose = "Auswählen", unreachable = "Nicht erreichbar.")
        waitFor("Auswählen")
        compose.onNodeWithText("Choose").assertDoesNotExist()
        compose.onNodeWithText("Hot").assertExists()
        // What is said from now on has them too, without the app being made anew.
        server.isDown = true
        compose.onNodeWithText("Send").performClick()
        waitFor("Nicht erreichbar.")
    }
}
