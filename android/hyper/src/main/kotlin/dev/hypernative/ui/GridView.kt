package dev.hypernative.ui

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.key
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import dev.hypernative.core.Element
import dev.hypernative.core.Grid
import dev.hypernative.core.MISPLACED_LIST
import dev.hypernative.core.Screen
import dev.hypernative.core.keyed

/** One line of a grid. The last one may be shorter, and its cards are as wide as the others. */
@Composable
internal fun GridLine(cards: List<Pair<String, Element>>, columns: Int, spacing: Float, screen: Screen) {
    CompositionLocalProvider(LocalIsRow provides false, LocalTextAlign provides TextAlign.Start) {
        Row(Modifier.fillMaxWidth(), Arrangement.spacedBy(spacing.dp)) {
            for ((key, card) in cards) key(key) { Box(Modifier.weight(1f)) { ElementView(card, screen) } }
            repeat(columns - cards.size) { Spacer(Modifier.weight(1f)) }
        }
    }
}

/** A grid where it can't scroll, such as in a column. */
@Composable
internal fun MisplacedGrid(node: Node) {
    node.session.warn(MISPLACED_LIST)
    val grid = Grid(node.element)
    BoxWithConstraints {
        val columns = grid.columns(maxWidth.value, LocalDensity.current.fontScale)
        Column(verticalArrangement = Arrangement.spacedBy(grid.spacing.dp)) {
            for (cards in node.element.children.keyed().chunked(columns)) {
                key(cards.first().first) { GridLine(cards, columns, grid.spacing, node.screen) }
            }
        }
    }
}
