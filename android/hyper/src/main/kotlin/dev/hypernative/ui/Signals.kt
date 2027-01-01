package dev.hypernative.ui

import android.content.Context
import android.media.AudioAttributes
import android.media.SoundPool
import android.os.Build
import android.view.HapticFeedbackConstants
import android.view.View
import dev.hypernative.core.Signal

/** The system leaves it out if the user has turned touch feedback off. */
internal fun View.give(haptic: Signal.Haptic) {
    val hasOwn = Build.VERSION.SDK_INT >= Build.VERSION_CODES.R
    performHapticFeedback(
        when (haptic) {
            Signal.Haptic.Success -> if (hasOwn) HapticFeedbackConstants.CONFIRM else HapticFeedbackConstants.VIRTUAL_KEY
            Signal.Haptic.Warning -> HapticFeedbackConstants.LONG_PRESS
            Signal.Haptic.Error -> if (hasOwn) HapticFeedbackConstants.REJECT else HapticFeedbackConstants.LONG_PRESS
        },
    )
}

/** Plays the app's own sounds as the system does its own: silent when the phone is, and on top of any music. */
internal class Sounds(private val context: Context, private val resources: Map<String, Int>) {
    private val loaded = mutableMapOf<String, Int>()
    private var pool: SoundPool? = null

    fun play(name: String) {
        // One that this version of the app lacks.
        val resource = resources[name] ?: return
        val pool = pool ?: open().also { pool = it }
        val id = loaded[name]
        if (id == null) loaded[name] = pool.load(context, resource, 1) else pool.play(id, 1f, 1f, 1, 0, 1f)
    }

    private fun open(): SoundPool {
        val attributes = AudioAttributes.Builder()
            .setUsage(AudioAttributes.USAGE_ASSISTANCE_SONIFICATION)
            .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
            .build()
        return SoundPool.Builder().setMaxStreams(2).setAudioAttributes(attributes).build().apply {
            // The first time it plays as soon as it has been read.
            setOnLoadCompleteListener { pool, id, status -> if (status == 0) pool.play(id, 1f, 1f, 1, 0, 1f) }
        }
    }

    fun release() {
        pool?.release()
        pool = null
        loaded.clear()
    }
}
