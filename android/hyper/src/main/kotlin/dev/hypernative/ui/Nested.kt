package dev.hypernative.ui

import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.layout.Box
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.input.pointer.pointerInput
import dev.hypernative.core.Element
import dev.hypernative.core.isTappable

private val LocalIsInControl = staticCompositionLocalOf { false }

/** Whether an element has taps of its own, given whether its component [handlesTaps]. */
internal fun Element.isControl(handlesTaps: Boolean): Boolean = when (tag) {
    // It handles them only if it has something to do.
    "chip" -> isTappable
    "image" -> isTappable || handlesTaps || this["zoom"] == "true"
    "video" -> isTappable || handlesTaps || this["controls"] != "none"
    else -> isTappable || handlesTaps
}

/** Makes the whole of a component a control, in which others keep their own taps. [shape] is what a tap lights up. */
@Composable
internal fun TapArea(isEnabled: Boolean, shape: Shape?, onTap: () -> Unit, content: @Composable () -> Unit) = OwnTaps {
    Box((if (shape == null) Modifier else Modifier.clip(shape)).clickable(enabled = isEnabled, onClick = onTap)) {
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
