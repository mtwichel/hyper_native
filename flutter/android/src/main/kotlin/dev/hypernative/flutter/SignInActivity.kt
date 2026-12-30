package dev.hypernative.flutter

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Intent
import android.net.Uri
import android.os.Bundle

// The same as in the Compose client, which a Flutter app has no use for.

internal sealed interface SignInResult {
    data class Returned(val url: String) : SignInResult
    data object Cancelled : SignInResult
    data object Failed : SignInResult
}

/**
 * Has nothing to show. It is under the browser, so when it is on top again without an address,
 * the user has closed the page.
 */
internal class SignInActivity : Activity() {
    private var hasOpened = false

    override fun onCreate(state: Bundle?) {
        super.onCreate(state)
        hasOpened = state?.getBoolean("hasOpened") ?: false
        if (intent.hasExtra(RETURNED)) onNewIntent(intent)
    }

    override fun onSaveInstanceState(state: Bundle) {
        super.onSaveInstanceState(state)
        state.putBoolean("hasOpened", hasOpened)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        intent.getStringExtra(RETURNED)?.let { end(SignInResult.Returned(it)) }
    }

    override fun onResume() {
        super.onResume()
        if (isFinishing) return
        if (hasOpened) return end(SignInResult.Cancelled)
        hasOpened = true
        try {
            startActivity(customTab(intent.data!!))
        } catch (_: ActivityNotFoundException) {
            end(SignInResult.Failed)
        }
    }

    private fun end(result: SignInResult) {
        HyperNativePlugin.end(result)
        finish()
    }

    companion object {
        const val RETURNED = "returned"

        /** A tab over the app, in any browser that has them. Others open the page as usual. */
        private fun customTab(url: Uri) = Intent(Intent.ACTION_VIEW, url).apply {
            putExtras(Bundle().apply { putBinder("android.support.customtabs.extra.SESSION", null) })
            // Only a browser, and not the service's own app, which would not come back here.
            selector = Intent(Intent.ACTION_VIEW, Uri.fromParts("https", "", null)).addCategory(Intent.CATEGORY_BROWSABLE)
        }
    }
}

/**
 * Where a page for signing in comes back to. Declare it in your manifest, with an `<intent-filter>` for
 * your app's own scheme. Any app or page can open it, so what it brings counts only for the sign-in that
 * is open, and only with its `state`.
 */
class SignInReturnActivity : Activity() {
    override fun onCreate(state: Bundle?) {
        super.onCreate(state)
        intent.dataString?.let {
            // Closes the browser, which is on top of that one.
            val flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP
            startActivity(Intent(this, SignInActivity::class.java).putExtra(SignInActivity.RETURNED, it).addFlags(flags))
        }
        finish()
    }
}
