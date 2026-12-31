package dev.hypernative.core

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import kotlinx.coroutines.CompletableDeferred

/**
 * What a control with `select` expects the server to answer. [key] is what the selected element still has after the
 * server has replaced it: its id, or the address it asks.
 */
internal class Guess(private val group: String?, private val key: String?, private val isOn: Boolean, private val earlier: Guess?) {
    val finished = CompletableDeferred<Unit>()

    /** Waits until the earlier ones have been answered. */
    suspend fun turn() = earlier?.finished?.await()

    fun isAbout(element: Element) =
        if (group != null) element["group"] == group else element["group"] == null && element.selectsItself && element.guessKey == key
    fun isSelected(element: Element) = element.guessKey == key && isOn
    fun isRival(other: Guess) = isLike(other.group, other.key)
    fun isLike(group: String?, key: String?) = this.group == group && (group != null || this.key == key)
}

private val Element.guessKey get() = id ?: request?.second

/** Lies on top of what the server sent, so taking a guess back shows what was there. */
internal class Guesses {
    /** Those with a request running, the latest one last. */
    private var waiting by mutableStateOf(emptyList<Guess>())

    /** Those that a later one of the same group has outdated. */
    private val outdated = mutableSetOf<Guess>()

    fun isSelected(element: Element) = waiting.findLast { it.isAbout(element) }?.isSelected(element) ?: element.isSelected

    fun start(element: Element): Guess {
        val (group, key) = element["group"] to element.guessKey
        val earlier = waiting.findLast { it.isLike(group, key) }
        return Guess(group, key, isOn = group != null || !isSelected(element), earlier).also { waiting += it }
    }

    /** Whether its answer still counts: not after that of a later one, and a failure not while a later one waits. */
    fun counts(guess: Guess, isSuccess: Boolean) =
        guess !in outdated && (isSuccess || waiting.drop(waiting.indexOf(guess) + 1).none { it.isRival(guess) })

    fun end(guess: Guess) {
        guess.finished.complete(Unit)
        waiting -= guess
        outdated -= guess
    }

    /** The server agrees. What it sends along comes on top of that. */
    fun confirm(guess: Guess, content: Element): Element {
        outdated += waiting.takeWhile { it != guess }.filter { it.isRival(guess) }
        waiting = waiting.filter { it != guess && it !in outdated }
        return content.selecting(guess)
    }
}

private fun Element.selecting(guess: Guess): Element {
    val attributes = if (guess.isAbout(this)) attributes + ("selected" to guess.isSelected(this).toString()) else attributes
    return with(attributes = attributes, children = children.map { it.selecting(guess) })
}
