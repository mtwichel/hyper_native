package dev.hypernative.core

import java.net.URI

/** Something that happened in the client, for the app's own analytics or crash reports. */
data class HyperEvent(
    val kind: Kind,
    /** Of the screen or the request, without its query, which can hold what the user has entered. */
    val url: URI,
    /** Of the request that a control sends, or that failed. */
    val method: String? = null,
    /** Of the answer that a screen shows, unless that is a copy, or of the one that failed. */
    val status: Int? = null,
    /** The control's own `id`. */
    val id: String? = null,
) {
    enum class Kind {
        /** A screen shows, also from a copy or by going back. */
        Screen,

        /** The user has used a control. */
        Control,

        /** A request got an error, nothing at all, or something that the client can't use. */
        Failure,
    }
}

/** An address without anything that the user may have entered. */
internal val URI.withoutQuery get() = URI(toString().substringBefore('#').substringBefore('?'))
