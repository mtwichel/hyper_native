package dev.hypernative.core

import java.net.URI

/** What a control gives to the system's share sheet. [subject] is for apps that have one, such as mail. */
internal data class Shared(val text: String?, val url: String? = null, val subject: String? = null) {
    /** All of it but the subject, since Android has no place of its own for an address. */
    val fullText get() = listOfNotNull(text, url).joinToString("\n")

    companion object {
        /** Null if there is nothing to share. */
        fun of(element: Element, base: URI): Shared? {
            val url = element["share-url"]?.let { Schemes().resolve(it, base) }?.toString()
            return Shared(element["share"], url, element["share-subject"]).takeIf { it.text != null || url != null }
        }
    }
}
