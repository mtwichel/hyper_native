package dev.hypernative.core

import java.net.URLDecoder

/** Something to tell the user briefly, over whatever is on screen. The same text twice is two messages. */
internal class Message(val text: String, val tone: Tone? = null) {
    enum class Tone { Accent, Secondary, Success, Warning, Danger }

    companion object {
        /** Reads `Nav-Message`: maybe a tone, and then percent-encoded text. */
        fun of(header: String?): Message? {
            val all = header.orEmpty().trim()
            val word = all.substringBefore(' ')
            val tone = if (word == all) null else Tone.entries.find { it.name.lowercase() == word }
            val text = if (tone == null) all else all.substringAfter(' ').trim()
            if (text.isEmpty()) return null
            return try {
                // The decoder is for forms, where a plus is a space.
                Message(URLDecoder.decode(text.replace("+", "%2B"), "UTF-8"), tone)
            } catch (_: IllegalArgumentException) {
                // Not encoded, and still better than nothing.
                Message(text, tone)
            }
        }
    }
}

/** What to ask before a control runs. Without a [button] of its own, that is `HyperWords.ok`. */
internal class Question(val title: String, val message: String?, val button: String?)

internal val Element.question: Question?
    get() {
        val text = this["confirm"] ?: this["confirm-title"] ?: return null
        val title = this["confirm-title"].orEmpty()
        return Question(
            title = title.ifEmpty { text },
            message = this["confirm"].takeIf { title.isNotEmpty() },
            button = this["confirm-label"] ?: this["label"],
        )
    }

/** Whether a response without markup still says what should happen. */
internal val Response.navigates get() = listOf("nav-close", "nav-tab", "nav-open", "nav-message").any { it in headers }
