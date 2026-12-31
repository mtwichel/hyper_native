package dev.hypernative.ui

import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import android.os.Build
import dev.hypernative.core.Shared

/** Opens the system's share sheet. */
internal fun share(context: Context, shared: Shared) {
    val intent = Intent(Intent.ACTION_SEND).setType("text/plain").putExtra(Intent.EXTRA_TEXT, shared.fullText)
    shared.subject?.let { intent.putExtra(Intent.EXTRA_SUBJECT, it) }
    context.startActivity(Intent.createChooser(intent, null))
}

/** Copies text. False if the system says so itself, as it does since Android 13. */
internal fun copier(context: Context) = { text: String ->
    context.getSystemService(ClipboardManager::class.java).setPrimaryClip(ClipData.newPlainText(null, text))
    Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU
}
