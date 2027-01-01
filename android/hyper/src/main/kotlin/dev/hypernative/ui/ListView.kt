package dev.hypernative.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.SwipeToDismissBox
import androidx.compose.material3.SwipeToDismissBoxValue
import androidx.compose.material3.Text
import androidx.compose.material3.rememberSwipeToDismissBoxState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.SideEffect
import androidx.compose.runtime.compositionLocalOf
import androidx.compose.runtime.key
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.layout.LocalPinnableContainer
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.CustomAccessibilityAction
import androidx.compose.ui.semantics.customActions
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import dev.hypernative.core.Element
import dev.hypernative.core.ListPart
import dev.hypernative.core.MISPLACED_LIST
import dev.hypernative.core.Screen
import dev.hypernative.core.drawn
import dev.hypernative.core.holdsList
import dev.hypernative.core.isCollapsible
import dev.hypernative.core.isPlain
import dev.hypernative.core.listParts
import dev.hypernative.core.polling
import dev.hypernative.core.takenApart
import kotlinx.coroutines.launch

/** Room at the end of a screen, so that a floating button never covers the last row. */
internal val LocalBottomSpace = compositionLocalOf { 0.dp }

/** Whether an element is itself a row of a list, rather than inside one. */
internal val LocalIsRow = compositionLocalOf { false }

private sealed interface Line {
    val key: String

    /** [isAtEnd] is whether it is the last thing in a screen without a list. */
    class Content(override val key: String, val element: Element, val followsRows: Boolean, val isAtEnd: Boolean) : Line
    class Label(override val key: String, val text: String, val isHeader: Boolean) : Line
    class Row(override val key: String, val element: Element, val isFirst: Boolean, val isLast: Boolean, val isPlain: Boolean) : Line
    class Header(override val key: String, val section: Element) : Line
    class Cards(
        override val key: String, val cards: List<Pair<String, Element>>, val columns: Int, val spacing: Float,
        val followsRows: Boolean, val isLast: Boolean,
    ) : Line
}

/**
 * What a screen holds: the rows of its lists, and what is before and after them. It is the same column for a
 * screen without a list, or a swap that adds the first one would draw the whole screen anew. Sections are
 * rounded groups with a small gap between rows, as in Android's Settings.
 *
 * If it [reachesTop], the picture that it begins with goes to all the edges.
 */
@Composable
internal fun ListView(elements: List<Element>, screen: Screen, state: LazyListState = rememberLazyListState(), reachesTop: Boolean = false) {
    val hasOwnGrid = LocalSession.current.registry.hasOwnGrid
    val polling = polling(listParts(elements, hasOwnGrid))
    for (element in takenApart(elements, hasOwnGrid) + polling) key(element.uid) { Triggers(element, screen) }
    val hasRows = elements.any { it.holdsList(hasOwnGrid) }
    val isPlain = isPlain(elements)
    // Compose keeps the first visible row in place when rows arrive above it. At the very top
    // that would hide them, such as when a search is cleared.
    remember(elements) { Changed() }.let { change ->
        SideEffect {
            if (!change.isHandled && state.firstVisibleItemIndex == 0 && state.firstVisibleItemScrollOffset == 0) {
                state.requestScrollToItem(0)
            }
            change.isHandled = true
        }
    }
    // Around every list, so that nothing is drawn anew when a grid comes or goes.
    BoxWithConstraints(Modifier.fillMaxSize()) {
        val lines = lines(elements, screen, hasOwnGrid, maxWidth - 32.dp, LocalDensity.current.fontScale)
        val hasEmpty = lines.any { it is Line.Content && it.element.tag == "empty" }
        // An empty state that is alone is centered.
        val fills = hasEmpty && lines.size == 1
        // Without a list, there are margins only beside an empty state, as it often stands in for one.
        val margin = if (if (hasRows) !isPlain else hasEmpty && !fills) 16.dp else 0.dp
        val bottom = LocalBottomSpace.current - if (fills) 16.dp else 0.dp
        CompositionLocalProvider(LocalPolledByScreen provides polling.mapTo(mutableSetOf()) { it.uid }) {
            LazyColumn(
                Modifier.fillMaxSize(),
                state,
                contentPadding = PaddingValues(top = if (hasRows && !isPlain && !reachesTop) 4.dp else 0.dp, bottom = bottom),
            ) {
                for (line in lines) {
                    item(key = line.key, contentType = line::class) {
                        if (line is Line.Content) StaysAlive()
                        val side = when {
                            reachesTop && line === lines.first() -> 0.dp
                            line is Line.Cards -> 16.dp
                            else -> margin
                        }
                        Box(
                            (if (hasRows) Modifier.animateItem() else Modifier).padding(horizontal = side)
                                .then(if (fills) Modifier.fillParentMaxHeight() else Modifier),
                        ) {
                            LineView(line, screen)
                        }
                    }
                }
            }
        }
    }
}

/** What is beside a list keeps its state when it is scrolled away, such as a playing video. */
@Composable
private fun StaysAlive() {
    val container = LocalPinnableContainer.current
    DisposableEffect(container) {
        val handle = container?.pin()
        onDispose { handle?.release() }
    }
}

/** A list where it can't scroll, such as in a column. */
@Composable
internal fun MisplacedList(node: Node) {
    node.session.warn(MISPLACED_LIST)
    Column { for (line in lines(listOf(node.element), node.screen, node.session.registry.hasOwnGrid, width = 0.dp, textScale = 1f)) key(line.key) { LineView(line, node.screen) } }
}

private class Changed(var isHandled: Boolean = false)

/** [width] is what a grid has. */
private fun lines(elements: List<Element>, screen: Screen, hasOwnGrid: Boolean, width: Dp, textScale: Float): List<Line> = buildList {
    val parts = listParts(elements, hasOwnGrid)
    val hasRows = elements.any { it.holdsList(hasOwnGrid) }
    val isPlain = isPlain(elements)
    for (part in parts) {
        val followsRows = isNotEmpty() && last().let { it is Line.Row || it is Line.Label || it is Line.Header }
        when (part) {
            is ListPart.Content -> add(Line.Content(part.key, part.element, followsRows, isAtEnd = !hasRows && part === parts.last()))
            is ListPart.Cards -> {
                val columns = part.grid.columns(width.value, textScale)
                val rows = part.cards.chunked(columns)
                rows.forEachIndexed { index, cards ->
                    // Its first card keeps a row in place when others are added below.
                    add(Line.Cards(cards[0].first, cards, columns, part.grid.spacing, followsRows && index == 0, index == rows.lastIndex))
                }
            }
            is ListPart.Group -> {
                val header = part.section?.get("header")
                if (part.section?.isCollapsible == true) {
                    add(Line.Header("${part.key}/header", part.section))
                    // What is in a closed one still belongs to its form, which sends it.
                    if (!screen.sections.isOpen(part.section)) continue
                } else
                // Without a header, an empty one keeps the groups apart.
                if (header != null || (followsRows && !isPlain)) {
                    add(Line.Label("${part.key}/header", header.orEmpty(), isHeader = header != null))
                }
                part.rows.forEachIndexed { index, (key, element) ->
                    add(Line.Row(key, element, isFirst = index == 0, isLast = index == part.rows.lastIndex, isPlain))
                }
                part.section?.get("footer")?.let { add(Line.Label("${part.key}/footer", it, isHeader = false)) }
            }
        }
    }
}

@Composable
private fun LineView(line: Line, screen: Screen) = when (line) {
    is Line.Content -> Box(Modifier.fillMaxWidth().padding(top = if (line.followsRows) 12.dp else 0.dp, bottom = if (line.isAtEnd) 0.dp else 12.dp)) {
        CompositionLocalProvider(LocalIsRow provides false) { ElementView(line.element, screen) }
    }
    is Line.Label -> Text(
        line.text,
        Modifier.padding(start = 12.dp, end = 12.dp, top = if (line.isHeader) 16.dp else 8.dp, bottom = 8.dp),
        style = if (line.isHeader) MaterialTheme.typography.titleSmall else MaterialTheme.typography.bodySmall,
        color = if (line.isHeader) MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.onSurfaceVariant,
    )
    is Line.Header -> SectionHeader(
        line.section, screen, MaterialTheme.typography.titleSmall, MaterialTheme.colorScheme.primary, Modifier.padding(top = 8.dp),
    )
    is Line.Row -> Row(line, screen)
    is Line.Cards -> Box(Modifier.padding(top = if (line.followsRows) 12.dp else 0.dp, bottom = if (line.isLast) 12.dp else line.spacing.dp)) {
        GridLine(line.cards, line.columns, line.spacing, screen)
    }
}

@Composable
private fun Row(line: Line.Row, screen: Screen) {
    fun corner(isOuter: Boolean) = if (line.isPlain) 0.dp else if (isOuter) 20.dp else 4.dp
    val shape = RoundedCornerShape(
        topStart = corner(line.isFirst), topEnd = corner(line.isFirst),
        bottomStart = corner(line.isLast), bottomEnd = corner(line.isLast),
    )
    Box(Modifier.padding(bottom = if (line.isLast || line.isPlain) 0.dp else 2.dp)) {
        Swipeable(line.element, screen, shape) {
            Surface(Modifier.fillMaxWidth(), shape, rowColor()) {
                Box(Modifier.heightIn(min = 56.dp), contentAlignment = Alignment.CenterStart) {
                    CompositionLocalProvider(LocalIsRow provides true) { ElementView(line.element, screen) }
                }
            }
        }
        if (line.isPlain && !line.isLast) HorizontalDivider(Modifier.align(Alignment.BottomStart).padding(start = 16.dp))
    }
}

/**
 * Android has no row of buttons behind a swipe: a full swipe does one thing. So each edge runs
 * its first action, and TalkBack offers them all.
 */
@Composable
private fun Swipeable(row: Element, screen: Screen, shape: Shape, content: @Composable () -> Unit) {
    val groups = row.children.filter { it.tag == "swipe-actions" }
    if (groups.isEmpty()) return content()
    val session = LocalSession.current
    fun actions(isLeading: Boolean) = groups.filter { (it["edge"] == "leading") == isLeading }
        .flatMap { it.children.drawn() }.map { Node(it, screen, session) }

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
            customActions = (start + end).filter { !it.isDisabled }.map { action ->
                CustomAccessibilityAction(action.string("label").orEmpty()) {
                    action.perform()
                    true
                }
            }
        },
        enableDismissFromStartToEnd = start.firstOrNull()?.isDisabled == false,
        enableDismissFromEndToStart = end.firstOrNull()?.isDisabled == false,
        onDismiss = { direction ->
            (if (direction == SwipeToDismissBoxValue.StartToEnd) start else end).first().perform()
            // The row leaves only when the server says so.
            scope.launch { state.reset() }
        },
    ) { content() }
}

/** In either mode, a row is lighter than what is behind it. */
@Composable
internal fun rowColor() = MaterialTheme.colorScheme.run {
    if (isDark) surfaceContainerHigh else surfaceContainerLowest
}
