package dev.hypernative.ui

import androidx.compose.foundation.clickable
import androidx.compose.foundation.focusGroup
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.layout.Box
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.focusProperties
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.input.pointer.PointerEventPass
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.disabled
import androidx.compose.ui.semantics.semantics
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
internal fun TapArea(node: Node, shape: Shape?, content: @Composable () -> Unit) = OwnTaps {
    val area = Modifier.dimmed(node.isDisabled).selectable(node).then(if (shape == null) Modifier else Modifier.clip(shape))
    Box(area.clickable(enabled = !node.isBusy && !node.isDisabled, onClick = node::perform)) {
        CompositionLocalProvider(LocalIsInControl provides true, content)
    }
}

/** How Material shows what is disabled. */
internal fun Modifier.dimmed(isDisabled: Boolean) = if (isDisabled) alpha(0.38f) else this

/**
 * Around a disabled component of the app's own, which may not know that it is. No tap and no key gets in.
 * [label] is read aloud in place of what is inside, which would say that it can be used.
 */
@Composable
internal fun TurnedOff(label: String?, content: @Composable () -> Unit) = Box(
    Modifier.dimmed(true).then(
        if (label == null) Modifier.semantics(mergeDescendants = true) { disabled() } else Modifier.clearAndSetSemantics {
            contentDescription = label
            disabled()
        },
    ).focusProperties { onEnter = { cancelFocusChange() } }.focusGroup()
        .pointerInput(Unit) {
            awaitPointerEventScope { while (true) awaitPointerEvent(PointerEventPass.Initial).changes.forEach { it.consume() } }
        },
    propagateMinConstraints = true,
) { content() }

/**
 * A control that may be inside another one. Then a tap on it never reaches the outer one, not even
 * while it is disabled.
 */
@Composable
internal fun OwnTaps(content: @Composable () -> Unit) {
    if (!LocalIsInControl.current) return content()
    Box(Modifier.pointerInput(Unit) { detectTapGestures(onTap = {}) }, propagateMinConstraints = true) { content() }
}
