package dev.hypernative.ui

import android.content.Intent
import dev.hypernative.core.HyperApp

/**
 * What the app around a [HyperView] can ask of it. Make one, keep it, and give it to the view. Use it on
 * the main thread.
 *
 * It works from the start: a link that arrives before the view does is opened as soon as it can be.
 */
class HyperController {
    private var app: HyperApp? = null
    private var link: String? = null

    /**
     * Opens the screen at a link or path from outside the app, such as an app link or a notification.
     * Someone who has to sign in first gets it after that. Links to other servers are ignored.
     */
    fun open(link: String) {
        val app = app
        if (app != null) app.openLink(link) else this.link = link
    }

    /**
     * Opens the link of an app link, or the `path` of a notification, if [intent] has one. Call it from
     * `onNewIntent`, and from `onCreate` when there is no saved state.
     */
    fun open(intent: Intent?) {
        // Android gives the old one again when the user returns through the list of recent apps.
        if (intent == null || intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY != 0) return
        (intent.dataString ?: intent.getStringExtra("path"))?.let(::open)
    }

    /** Call it when the push service has a new token. The app then asks the `push` function for it. */
    fun pushTokenChanged() {
        app?.refreshPush()
    }

    internal fun attach(app: HyperApp) {
        this.app = app
        link?.let(::open)
        link = null
    }

    internal fun detach(app: HyperApp) {
        if (this.app === app) this.app = null
    }
}
