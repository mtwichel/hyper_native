package dev.hypernative.ui

import androidx.compose.foundation.LocalIndication
import androidx.compose.foundation.focusable
import androidx.compose.foundation.gestures.animateScrollBy
import androidx.compose.foundation.indication
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.input.key.Key
import androidx.compose.ui.input.key.KeyEventType
import androidx.compose.ui.input.key.key
import androidx.compose.ui.input.key.onKeyEvent
import androidx.compose.ui.input.key.type
import androidx.compose.ui.layout.layout
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.launch

/** Cards in a row that scrolls sideways, of which only those in view are drawn. */
@Composable
internal fun CarouselView(node: Node) {
    val width = node.float("item-width")?.dp
    val state = rememberLazyListState()
    // It can have the focus itself, so that the arrow keys reach cards without a control.
    val interactions = remember { MutableInteractionSource() }
    val scope = rememberCoroutineScope()
    val isRtl = LocalLayoutDirection.current == LayoutDirection.Rtl
    val focus = remember { BooleanArray(1) }
    CompositionLocalProvider(LocalTextAlign provides TextAlign.Start) {
        LazyRow(
            Modifier.fillMaxWidth()
                .semantics { node.string("label")?.let { contentDescription = it } }
                .onKeyEvent { event ->
                    val isForward = event.key == if (isRtl) Key.DirectionLeft else Key.DirectionRight
                    val isBack = event.key == if (isRtl) Key.DirectionRight else Key.DirectionLeft
                    if (!focus[0] || event.type != KeyEventType.KeyDown || !(isForward || isBack)) return@onKeyEvent false
                    // At either end the focus may leave.
                    if (if (isForward) !state.canScrollForward else !state.canScrollBackward) return@onKeyEvent false
                    val step = state.layoutInfo.viewportSize.width * 0.8f
                    scope.launch { state.animateScrollBy(if (isForward) step else -step) }
                    true
                }
                .onFocusChanged { focus[0] = it.isFocused }
                .focusable(interactionSource = interactions)
                .indication(interactions, LocalIndication.current)
                .growing(remember(node.element) { IntArray(1) }),
            state,
            // A list gives its rows no padding.
            contentPadding = if (node.isRow) PaddingValues(16.dp, 10.dp) else PaddingValues(horizontal = (node.float("padding") ?: 0f).dp),
            horizontalArrangement = Arrangement.spacedBy((node.float("spacing") ?: 12f).dp),
        ) {
            items(node.children, key = { it.key }, contentType = { it.element.tag }) { child ->
                Box(if (width != null) Modifier.width(width) else Modifier.widthIn(max = 280.dp)) { child.Content() }
            }
        }
    }
}

/** As high as the highest card so far, or what is below would move whenever that one scrolls out of view. */
private fun Modifier.growing(tallest: IntArray) = layout { measurable, constraints ->
    val least = constraints.copy(minHeight = tallest[0].coerceIn(constraints.minHeight, constraints.maxHeight))
    val placeable = measurable.measure(least)
    tallest[0] = placeable.height
    layout(placeable.width, placeable.height) { placeable.place(0, 0) }
}
