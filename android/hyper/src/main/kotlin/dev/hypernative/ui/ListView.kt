package dev.hypernative.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.SwipeToDismissBox
import androidx.compose.material3.SwipeToDismissBoxValue
import androidx.compose.material3.Text
import androidx.compose.material3.rememberSwipeToDismissBoxState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.SideEffect
import androidx.compose.runtime.compositionLocalOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.ui.graphics.luminance
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.semantics.CustomAccessibilityAction
import androidx.compose.ui.semantics.customActions
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import dev.hypernative.core.Element
import dev.hypernative.core.drawn
import dev.hypernative.core.isEmptySection
import dev.hypernative.core.keyed
import kotlinx.coroutines.launch

/** Room at the end of a screen, so that a floating button never covers the last row. */
internal val LocalBottomSpace = compositionLocalOf { 0.dp }

/** Whether an element is itself a row of a list, rather than inside one. */
internal val LocalIsRow = compositionLocalOf { false }

private sealed interface Line {
    val key: String

    class Label(override val key: String, val text: String, val isHeader: Boolean) : Line
    class Row(override val key: String, val element: Element, val isFirst: Boolean, val isLast: Boolean) : Line
}

/** Sections as rounded groups with a small gap between rows, as in Android's Settings. */
@Composable
internal fun ListView(node: Node) {
    val lines = lines(node.element)
    val state = rememberLazyListState()
    // Compose keeps the first visible row in place when rows arrive above it. At the very top
    // that would hide them, such as when a search is cleared.
    remember(node.element) { Changed() }.let { change ->
        SideEffect {
            if (!change.isHandled && state.firstVisibleItemIndex == 0 && state.firstVisibleItemScrollOffset == 0) {
                state.requestScrollToItem(0)
            }
            change.isHandled = true
        }
    }
    LazyColumn(
        Modifier.fillMaxSize(),
        state,
        contentPadding = PaddingValues(start = 16.dp, end = 16.dp, top = 4.dp, bottom = LocalBottomSpace.current),
    ) {
        for (line in lines) {
            item(key = line.key, contentType = line::class) {
                Box(Modifier.animateItem()) {
                    when (line) {
                        is Line.Label -> Text(
                            line.text,
                            Modifier.padding(start = 12.dp, end = 12.dp, top = if (line.isHeader) 16.dp else 8.dp, bottom = 8.dp),
                            style = if (line.isHeader) MaterialTheme.typography.titleSmall else MaterialTheme.typography.bodySmall,
                            color = if (line.isHeader) MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.onSurfaceVariant,
                        )
                        is Line.Row -> Row(line, node)
                    }
                }
            }
        }
    }
}

private class Changed(var isHandled: Boolean = false)

private fun lines(list: Element): List<Line> = buildList {
    fun rows(prefix: String, elements: List<Pair<String, Element>>) = elements.forEachIndexed { index, (key, element) ->
        add(Line.Row(prefix + key, element, isFirst = index == 0, isLast = index == elements.lastIndex))
    }
    // Rows outside a section form groups of their own.
    var loose = mutableListOf<Pair<String, Element>>()
    fun flush() {
        rows("", loose)
        loose = mutableListOf()
    }
    var sections = 0
    for ((key, element) in list.children.keyed()) {
        if (element.isEmptySection) continue
        if (element.tag != "section") {
            loose += key to element
            continue
        }
        flush()
        val header = element["header"]
        // Without a header, an empty one keeps the groups apart.
        if (header != null || sections > 0) add(Line.Label("$key/header", header.orEmpty(), isHeader = header != null))
        rows("$key/", element.children.keyed())
        element["footer"]?.let { add(Line.Label("$key/footer", it, isHeader = false)) }
        sections++
    }
    flush()
}

@Composable
private fun Row(line: Line.Row, node: Node) {
    fun corner(isOuter: Boolean) = if (isOuter) 20.dp else 4.dp
    val shape = RoundedCornerShape(
        topStart = corner(line.isFirst), topEnd = corner(line.isFirst),
        bottomStart = corner(line.isLast), bottomEnd = corner(line.isLast),
    )
    Box(Modifier.padding(bottom = if (line.isLast) 0.dp else 2.dp)) {
        Swipeable(line.element, node, shape) {
            Surface(Modifier.fillMaxWidth(), shape, rowColor()) {
                Box(Modifier.heightIn(min = 56.dp), contentAlignment = Alignment.CenterStart) {
                    CompositionLocalProvider(LocalIsRow provides true) { ElementView(line.element, node.screen) }
                }
            }
        }
    }
}

/**
 * Android has no row of buttons behind a swipe: a full swipe does one thing. So each edge runs
 * its first action, and TalkBack offers them all.
 */
@Composable
private fun Swipeable(row: Element, list: Node, shape: Shape, content: @Composable () -> Unit) {
    val groups = row.children.filter { it.tag == "swipe-actions" }
    if (groups.isEmpty()) return content()
    fun actions(isLeading: Boolean) = groups.filter { (it["edge"] == "leading") == isLeading }
        .flatMap { it.children.drawn() }.map { Node(it, list.screen, list.session) }

    val start = actions(isLeading = true)
    val end = actions(isLeading = false)
    val state = rememberSwipeToDismissBoxState()
    val scope = rememberCoroutineScope()
    SwipeToDismissBox(
        state = state,
        backgroundContent = {
            val isStart = state.dismissDirection == SwipeToDismissBoxValue.StartToEnd
            val action = (if (isStart) start else end).firstOrNull() ?: return@SwipeToDismissBox
            val isDestructive = action.string("role") == "destructive"
            val scheme = MaterialTheme.colorScheme
            Box(
                Modifier.fillMaxSize()
                    .background(if (isDestructive) scheme.errorContainer else scheme.primaryContainer, shape)
                    .padding(horizontal = 24.dp),
                contentAlignment = if (isStart) Alignment.CenterStart else Alignment.CenterEnd,
            ) {
                val color = if (isDestructive) scheme.onErrorContainer else scheme.onPrimaryContainer
                val icon = action.icon("icon")
                if (icon != null) Icon(icon, action.string("label"), tint = color) else Text(action.string("label").orEmpty(), color = color)
            }
        },
        modifier = Modifier.semantics {
            customActions = (start + end).map { action ->
                CustomAccessibilityAction(action.string("label").orEmpty()) {
                    action.perform()
                    true
                }
            }
        },
        enableDismissFromStartToEnd = start.isNotEmpty(),
        enableDismissFromEndToStart = end.isNotEmpty(),
        onDismiss = { direction ->
            (if (direction == SwipeToDismissBoxValue.StartToEnd) start else end).first().perform()
            // The row leaves only when the server says so.
            scope.launch { state.reset() }
        },
    ) { content() }
}

/** In either mode, a row is lighter than what is behind it. */
@Composable
private fun rowColor() = MaterialTheme.colorScheme.run {
    if (surface.luminance() < 0.5f) surfaceContainerHigh else surfaceContainerLowest
}
