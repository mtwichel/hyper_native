package dev.hypernative.core

/**
 * When a video plays by itself: only while the user can see it. With [movesLess], they have asked the
 * device for less motion.
 */
internal class Playback(private val isAutomatic: Boolean, movesLess: Boolean = false) {
    enum class Action { Play, Pause }

    private var isWaiting = isAutomatic && !movesLess

    /** What to do after a change. One that the user paused stays so. */
    fun follow(isVisible: Boolean, isPlaying: Boolean): Action? = when {
        !isVisible && isPlaying -> {
            isWaiting = isAutomatic
            Action.Pause
        }
        isVisible && isWaiting -> {
            isWaiting = false
            Action.Play
        }
        else -> null
    }
}

/** A time in a video, such as `1:05`. */
internal fun clock(milliseconds: Long): String {
    val seconds = maxOf(milliseconds, 0) / 1000
    val (hours, minutes) = seconds / 3600 to seconds / 60 % 60
    val end = (seconds % 60).toString().padStart(2, '0')
    return if (hours > 0) "$hours:${minutes.toString().padStart(2, '0')}:$end" else "$minutes:$end"
}

/**
 * How to stretch a video that fills a box, so that it has its own shape again. Both are a width divided by
 * a height, and so is what comes back: how much wider, and how much higher.
 */
internal fun stretch(video: Float, box: Float, covers: Boolean): Pair<Float, Float> {
    if (video <= 0 || box <= 0) return 1f to 1f
    return if ((video > box) == covers) video / box to 1f else 1f to box / video
}
