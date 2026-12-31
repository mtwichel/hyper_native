package dev.hypernative.ui

import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Snackbar
import androidx.compose.material3.SnackbarData
import androidx.compose.material3.SnackbarDefaults
import androidx.compose.material3.SnackbarDuration
import androidx.compose.material3.SnackbarHostState
import androidx.compose.material3.SnackbarVisuals
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.ui.graphics.Color
import dev.hypernative.core.HyperApp
import dev.hypernative.core.Message
import dev.hypernative.core.Screen

private class MessageVisuals(val about: Message) : SnackbarVisuals {
    override val message = about.text
    override val actionLabel = null
    override val withDismissAction = false
    override val duration = if (about.text.length > 60) SnackbarDuration.Long else SnackbarDuration.Short
}

/** Shows the app's brief message in [snackbar] while [screen] is the visible one. The next one then takes over. */
@Composable
internal fun AppMessage(app: HyperApp, screen: Screen, snackbar: SnackbarHostState) {
    val message = app.message?.takeIf { screen === app.visibleScreen }
    LaunchedEffect(message) {
        if (message == null) return@LaunchedEffect
        snackbar.showSnackbar(MessageVisuals(message))
        app.finish(message)
    }
}

/** Material reads it aloud. */
@Composable
internal fun MessageView(data: SnackbarData) {
    val scheme = MaterialTheme.colorScheme
    val tones = LocalServerTones.current
    val (color, content) = when ((data.visuals as? MessageVisuals)?.about?.tone) {
        Message.Tone.Accent -> scheme.primary to scheme.onPrimary
        Message.Tone.Secondary -> scheme.surfaceContainerHighest to scheme.onSurface
        Message.Tone.Success -> tones.success?.let { it to it.readable } ?: (Color(0xFF2E7D32) to Color.White)
        Message.Tone.Warning -> tones.warning?.let { it to it.readable } ?: (Color(0xFF8F4E00) to Color.White)
        Message.Tone.Danger -> scheme.error to scheme.onError
        null -> SnackbarDefaults.color to SnackbarDefaults.contentColor
    }
    Snackbar(data, containerColor = color, contentColor = content)
}
