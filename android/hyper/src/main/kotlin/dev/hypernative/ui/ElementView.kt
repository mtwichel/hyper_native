package dev.hypernative.ui

import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.compositionLocalOf
import androidx.compose.runtime.key
import androidx.compose.ui.text.font.FontFamily
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.repeatOnLifecycle
import dev.hypernative.core.Element
import dev.hypernative.core.Screen
import dev.hypernative.core.Trigger
import dev.hypernative.core.isDisabled
import dev.hypernative.core.isTappable
import dev.hypernative.core.keyed
import dev.hypernative.core.trigger
import kotlin.time.Duration.Companion.seconds
import kotlinx.coroutines.delay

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
            val node = Node(element, screen, session, LocalIsRow.current)
            when {
                !element.isControl(component.handlesTaps) -> component.content(node)
                component.handlesTaps || !element.isTappable -> OwnTaps {
                    if (node.isDisabled && !component.isCore) TurnedOff(node.string("label")) { component.content(node) } else component.content(node)
                }
                else -> {
                    val shape = when (element.tag) {
                        "card" -> MaterialTheme.shapes.large
                        "banner" -> MaterialTheme.shapes.medium
                        else -> null
                    }
                    TapArea(node, shape) { component.content(node) }
                }
            }
        }
        fallback != null -> Elements(fallback.children, screen)
        session.isDebug -> Text(
            "Unknown component <${element.tag}>",
            color = MaterialTheme.colorScheme.error, fontFamily = FontFamily.Monospace,
            style = MaterialTheme.typography.bodySmall,
        )
    }
}

/** The `uid`s of elements that ask the server also while they are scrolled away. */
internal val LocalPolledByScreen = compositionLocalOf { emptySet<Int>() }

@Composable
internal fun Triggers(element: Element, screen: Screen) {
    val app = LocalSession.current.app
    if (element.uid in LocalPolledByScreen.current) return
    when (val trigger = element.trigger) {
        Trigger.Appear -> LaunchedEffect(element.uid, element.isDisabled) { app.appear(element, screen) }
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
