package dev.hypernative.core

import java.net.URI
import java.net.URISyntaxException

/** Which addresses may leave the app. `http` and `https` always, and others when the app lists them. */
internal class Schemes(names: Set<String> = emptySet()) {
    private val allowed = names.mapTo(mutableSetOf("http", "https")) { name ->
        name.lowercase().filter { it in 'a'..'z' || it in '0'..'9' || it in "+.-" }
    } - never

    /** The address, or null if it may not be opened. */
    fun resolve(address: String, base: URI): URI? = try {
        val url = encoded(address.trim())
        // java.net.URI drops the path when the address is only a query.
        val full = if (url.startsWith("?")) URI(base.toString().substringBefore('?') + url) else base.resolve(url)
        full.takeIf { it.scheme?.lowercase() in allowed }
    } catch (_: URISyntaxException) {
        null
    } catch (_: IllegalArgumentException) {
        null
    }

    private companion object {
        /** These run code or read files, so no setting can allow them. */
        val never = setOf("javascript", "data", "vbscript", "blob", "file")

        /** Encodes what a browser would, such as the spaces in the text of a message. */
        fun encoded(address: String) = buildString {
            for (c in address) if (c <= ' ' || c in "\"<>\\^`{|}") append("%%%02X".format(c.code)) else append(c)
        }
    }
}
