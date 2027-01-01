package dev.hypernative.flutter

import android.content.res.AssetManager
import android.media.AudioAttributes
import android.media.SoundPool
import java.io.IOException

/** Plays the app's own sounds as the system does its own: silent when the phone is, and on top of any music. */
internal class Sounds(private val assets: AssetManager) {
    private val loaded = mutableMapOf<String, Int>()
    private var pool: SoundPool? = null

    fun play(path: String) {
        val pool = pool ?: open().also { pool = it }
        val id = loaded[path]
        if (id != null) {
            pool.play(id, 1f, 1f, 1, 0, 1f)
            return
        }
        try {
            assets.openFd(path).use { loaded[path] = pool.load(it, 1) }
        } catch (_: IOException) {
            // The app has no such file.
        }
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
