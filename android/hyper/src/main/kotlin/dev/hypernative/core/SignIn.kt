package dev.hypernative.core

import java.net.URI
import java.net.URLDecoder

/** A page for signing in that is open now, outside the app. */
internal class SignIn private constructor(
    /** What to ask the app's own server for afterwards. */
    val callback: URI,
    /** From the address of the page. Whoever comes back has to know it. */
    val state: String,
) {
    /** How it ended: with the address that the browser was sent back to, or without one. */
    sealed interface Result {
        data class Returned(val url: String) : Result
        data object Cancelled : Result
        data object Failed : Result
    }

    /** What to ask the server for. Null if it was not this sign-in that ended. */
    fun answer(result: Result): URI? {
        val query = when (result) {
            is Result.Returned -> result.url.query.takeIf { states(it) == listOf(state) } ?: return null
            else -> "cancelled=true"
        }
        return try {
            URI("$callback${if (callback.rawQuery == null) "?" else "&"}$query")
        } catch (_: java.net.URISyntaxException) {
            null
        }
    }

    companion object {
        /** Null if the page or the callback is not one that may be used. */
        fun of(page: URI?, callback: URI?): SignIn? {
            if (page?.scheme?.lowercase() !in setOf("http", "https") || callback == null) return null
            return restored(callback, states(page.toString().query).firstOrNull())
        }

        fun restored(callback: URI?, state: String?) =
            if (callback == null || state.isNullOrEmpty()) null else SignIn(callback, state)

        private val String.query get() = substringBefore('#').substringAfter('?', "")

        private fun states(query: String) = query.split('&').filter { it.substringBefore('=') == "state" }.map {
            try {
                URLDecoder.decode(it.substringAfter('=', ""), "UTF-8")
            } catch (_: IllegalArgumentException) {
                ""
            }
        }
    }
}

/** Whether it opens a page for signing in. */
internal val Element.isSignIn get() = this["open"] == "auth"
