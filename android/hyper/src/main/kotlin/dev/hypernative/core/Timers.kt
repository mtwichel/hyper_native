package dev.hypernative.core

import kotlin.math.roundToLong

/** When something on a screen is due, in milliseconds. */
internal class ScreenTimer(val after: Long, val at: Long, var isDone: Boolean = false)

/** How long after it arrived a control with `trigger="after 20s"` is due, in milliseconds. */
internal val Element.delay: Long?
    get() = (trigger as? Trigger.After)?.let { (it.seconds * 1000).roundToLong() }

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
