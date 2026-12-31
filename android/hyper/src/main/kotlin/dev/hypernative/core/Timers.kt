package dev.hypernative.core

import kotlin.math.ceil
import kotlin.math.roundToLong

/** When something on a screen is due, in milliseconds. */
internal class ScreenTimer(val after: Long, val at: Long, var isDone: Boolean = false)

/** How long after it arrived a `<countdown>`, or a control with `trigger="after 20s"`, is due, in milliseconds. */
internal val Element.delay: Long?
    get() {
        val seconds = if (tag == "countdown") this["seconds"]?.toDoubleOrNull()?.takeIf { it in 0.0..1e9 }
        else (trigger as? Trigger.After)?.seconds
        return seconds?.let { (it * 1000).roundToLong() }
    }

/** Those of one screen, by the `uid` of their elements. */
internal class ScreenTimers {
    private val all = mutableMapOf<Int, ScreenTimer>()

    operator fun get(uid: Int) = all[uid]

    /**
     * Starts the time of what has just arrived, and forgets what has gone. The rest goes on, unless the
     * server gave it another time. [known] tags are drawn, so their `<fallback>` is not.
     */
    fun track(content: Element?, now: Long, known: Set<String>) {
        val live = mutableSetOf<Int>()
        fun visit(element: Element) {
            element.delay?.let {
                live += element.uid
                if (all[element.uid]?.after != it) all[element.uid] = ScreenTimer(it, now + it)
            }
            element.children.forEach { if (it.tag != "fallback" || element.tag !in known) visit(it) }
        }
        content?.let(::visit)
        all.keys.retainAll(live)
    }

    /** How long until the next one is due. Null if none is left. */
    fun untilDue(now: Long): Long? = all.values.filter { !it.isDone }.minOfOrNull { maxOf(0, it.at - now) }

    /** Those that are due now, each only once. */
    fun takeDue(now: Long): List<Int> =
        all.entries.filter { !it.value.isDone && it.value.at <= now }.sortedBy { it.value.at }.map {
            it.value.isDone = true
            it.key
        }
}

/** What a `<countdown>` shows. [seconds] are whole, so that it says 1 until the end. */
internal class TimeLeft(time: Long) {
    val seconds = ceil(time / 1000.0 - 0.05).toLong().coerceAtLeast(0)
    private val hours = seconds / 3600
    private val minutes = seconds / 60 % 60

    /** Such as `1:30`, `0:05` or `1:02:03`. */
    val clock: String get() {
        fun two(number: Long) = number.toString().padStart(2, '0')
        return (if (hours > 0) "$hours:${two(minutes)}" else "$minutes") + ":" + two(seconds % 60)
    }

    /** The same to read aloud, such as `1 minute 30 seconds`. With hours, the seconds don't matter. */
    val spoken: String get() =
        listOf(hours to "hour", minutes to "minute", (if (hours > 0) 0 else seconds % 60) to "second")
            .filter { it.first > 0 }
            .joinToString(" ") { (count, unit) -> "$count $unit${if (count == 1L) "" else "s"}" }
            .ifEmpty { "0 seconds" }
}
