package dev.hypernative.ui

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Box
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.key
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.font.FontFamily
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.repeatOnLifecycle
import dev.hypernative.BuildConfig
import dev.hypernative.core.Element
import dev.hypernative.core.Screen
import dev.hypernative.core.Trigger
import dev.hypernative.core.isTappable
import dev.hypernative.core.trigger
import kotlin.time.Duration.Companion.seconds
import kotlinx.coroutines.delay

/** Tags that are part of their parent rather than something to draw. */
private val parts = setOf("fallback", "option", "swipe-actions", "toolbar", "search")

/** Ids keep a composable's identity, and so its state and animations, across swaps. */
internal fun List<Element>.keyed(): List<Pair<String, Element>> {
    val seen = mutableSetOf<String>()
    return mapIndexedNotNull { index, element ->
        val id = element.id
        when {
            element.tag in parts -> null
            id != null && seen.add(id) -> "#$id" to element
            else -> "${element.tag}/$index" to element
        }
    }
}

@Composable
internal fun Elements(elements: List<Element>, screen: Screen) {
    for ((key, element) in elements.keyed()) key(key) { ElementView(element, screen) }
}

@Composable
internal fun ElementView(element: Element, screen: Screen) {
    val session = LocalSession.current
    val component = session.registry.components[element.tag]
    val fallback = element.children.find { it.tag == "fallback" }
    when {
        component != null -> {
            Triggers(element, screen)
            val node = Node(element, screen, session)
            if (element.isTappable && !component.handlesTaps) {
                Box(Modifier.clickable(enabled = !node.isBusy, onClick = node::perform)) { component.content(node) }
            } else {
                component.content(node)
            }
        }
        fallback != null -> Elements(fallback.children, screen)
        BuildConfig.DEBUG -> Text(
            "Unknown component <${element.tag}>",
            color = MaterialTheme.colorScheme.error, fontFamily = FontFamily.Monospace,
            style = MaterialTheme.typography.bodySmall,
        )
    }
}

@Composable
private fun Triggers(element: Element, screen: Screen) {
    val app = LocalSession.current.app
    when (val trigger = element.trigger) {
        Trigger.Appear -> LaunchedEffect(element.uid) { app.appear(element, screen) }
        is Trigger.Every -> {
            val lifecycle = LocalLifecycleOwner.current.lifecycle
            // Stops while the app is in the background.
            LaunchedEffect(element.uid, lifecycle) {
                lifecycle.repeatOnLifecycle(Lifecycle.State.STARTED) {
                    while (true) {
                        delay(trigger.seconds.seconds)
                        app.poll(element, screen).join()
                    }
                }
            }
        }
        else -> {}
    }
}
