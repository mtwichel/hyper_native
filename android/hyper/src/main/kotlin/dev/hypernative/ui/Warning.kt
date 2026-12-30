package dev.hypernative.ui

import android.util.Log
import java.util.Collections

private val warned = Collections.synchronizedSet(mutableSetOf<String>())

/** Tells whoever runs a debug build about markup that can't work, once for each message. */
internal fun Session.warn(message: String) {
    if (isDebug && warned.add(message)) Log.w("HyperNative", message)
}
