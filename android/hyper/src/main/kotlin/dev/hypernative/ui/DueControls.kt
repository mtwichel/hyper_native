package dev.hypernative.ui

import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.repeatOnLifecycle
import dev.hypernative.core.HyperApp
import dev.hypernative.core.Screen
import kotlinx.coroutines.delay

/** Runs `trigger="after 20s"`. In the background nothing runs, and then it does when the user returns. */
@Composable
internal fun DueControls(app: HyperApp, screen: Screen) {
    val lifecycle = LocalLifecycleOwner.current.lifecycle
    LaunchedEffect(screen.content, app.visibleScreen === screen, lifecycle) {
        lifecycle.repeatOnLifecycle(Lifecycle.State.STARTED) {
            while (true) {
                delay(app.untilDue(screen) ?: break)
                app.runDue(screen)
            }
        }
    }
}
