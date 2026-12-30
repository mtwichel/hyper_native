package dev.hypernative.ui

import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.layout.Box
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.Modifier
import androidx.compose.ui.input.pointer.pointerInput

private val LocalIsInControl = staticCompositionLocalOf { false }

/** Makes the whole of a component a control, in which others keep their own taps. */
@Composable
internal fun TapArea(isEnabled: Boolean, onTap: () -> Unit, content: @Composable () -> Unit) = OwnTaps {
    Box(Modifier.clickable(enabled = isEnabled, onClick = onTap)) {
        CompositionLocalProvider(LocalIsInControl provides true, content)
    }
}

/**
 * A control that may be inside another one. Then a tap on it never reaches the outer one, not even
 * while it is disabled.
 */
@Composable
internal fun OwnTaps(content: @Composable () -> Unit) {
    if (!LocalIsInControl.current) return content()
    Box(Modifier.pointerInput(Unit) { detectTapGestures(onTap = {}) }, propagateMinConstraints = true) { content() }
}
