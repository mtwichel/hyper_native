package dev.hypernative.ui

import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.repeatOnLifecycle
import dev.hypernative.core.TimeLeft
import dev.hypernative.core.delay
import kotlinx.coroutines.delay

/** The time that is left, as text or as a bar. Its request is sent by its screen. */
@Composable
internal fun CountdownView(node: Node) {
    val app = node.session.app
    val whole = node.element.delay ?: 0
    val end = node.screen.timers[node.element.uid]?.at
    var now by remember(end) { mutableLongStateOf(app.now()) }
    val time = if (end == null) whole else end - now
    val left = TimeLeft(time)
    val lifecycle = LocalLifecycleOwner.current.lifecycle
    LaunchedEffect(end, lifecycle) {
        // Also right at once when the user returns.
        if (end != null) lifecycle.repeatOnLifecycle(Lifecycle.State.STARTED) {
            while (true) {
                now = app.now()
                val seconds = TimeLeft(end - now).seconds
                if (seconds == 0L) break
                // When the next second begins.
                delay((end - now - (seconds - 1) * 1000).coerceAtLeast(50))
            }
        }
    }

    // TalkBack reads it when the user goes there, and not whenever it changes, since it is no live region.
    val text = "${node.string("label") ?: node.words.timeLeft}: ${left.spoken(node.words)}"
    val spoken = Modifier.clearAndSetSemantics { contentDescription = text }
    val padding = if (LocalIsRow.current) rowPadding else Modifier
    if (node.string("style") == "bar") {
        val total = node.float("total") ?: (whole / 1000f)
        val value = if (total > 0) (left.seconds / total).coerceIn(0f, 1f) else 0f
        LinearProgressIndicator(
            { value }, padding.fillMaxWidth().then(spoken), color = node.tone() ?: MaterialTheme.colorScheme.primary,
        )
    } else {
        Text(
            left.clock, padding.then(spoken), color = node.tone() ?: MaterialTheme.colorScheme.onSurface,
            // Digits of one width, so that nothing moves.
            style = MaterialTheme.typography.bodyLarge.copy(fontFeatureSettings = "tnum"),
        )
    }
}
