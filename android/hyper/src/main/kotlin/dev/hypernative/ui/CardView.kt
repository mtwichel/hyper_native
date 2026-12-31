package dev.hypernative.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.minimumInteractiveComponentSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import dev.hypernative.core.drawn
import dev.hypernative.core.isTappable

@Composable
internal fun WrappingRow(node: Node) {
    val spacing = Arrangement.spacedBy((node.float("spacing") ?: 8f).dp)
    val align = when (node.string("align")) {
        "top" -> Alignment.Top
        "bottom" -> Alignment.Bottom
        else -> Alignment.CenterVertically
    }
    FlowRow(if (node.isRow) rowPadding else Modifier, spacing, spacing, itemVerticalAlignment = align) {
        CompositionLocalProvider(LocalIsRow provides false) {
            Elements(node.element.children.filter { it.tag != "spacer" }, node.screen)
        }
    }
}

@Composable
internal fun CardView(node: Node) = Column(
    Modifier.fillMaxWidth().background(rowColor(), MaterialTheme.shapes.large).padding((node.float("padding") ?: 16f).dp),
    verticalArrangement = Arrangement.spacedBy((node.float("spacing") ?: 8f).dp),
) {
    CompositionLocalProvider(LocalTextAlign provides TextAlign.Start) { node.Children() }
}

/** Handles its own taps, so that they are as round as it is. */
@Composable
internal fun ChipView(node: Node) {
    val scheme = MaterialTheme.colorScheme
    val tone = node.tone()
    val tappable = if (!node.element.isTappable) Modifier else {
        Modifier.minimumInteractiveComponentSize().dimmed(node.isDisabled).clip(CircleShape)
            .clickable(enabled = !node.isBusy && !node.isDisabled, role = Role.Button, onClick = node::perform)
    }
    Row(
        tappable.background((tone ?: scheme.onSurfaceVariant).copy(alpha = 0.15f), CircleShape)
            .padding(horizontal = 12.dp, vertical = 6.dp).alpha(if (node.isBusy) 0.5f else 1f),
        horizontalArrangement = Arrangement.spacedBy(6.dp), verticalAlignment = Alignment.CenterVertically,
    ) {
        val color = tone ?: scheme.onSurface
        node.icon("icon")?.let { Icon(it, contentDescription = null, Modifier.size(18.dp), tint = color) }
        Text(node.text, color = color, style = MaterialTheme.typography.labelLarge)
    }
}

/** The words keep the usual color, since a tone is hard to read on itself. */
@Composable
internal fun BannerView(node: Node) {
    val scheme = MaterialTheme.colorScheme
    val tone = node.tone() ?: scheme.onSurfaceVariant
    Column(
        Modifier.fillMaxWidth().background(tone.copy(alpha = 0.15f), MaterialTheme.shapes.medium).padding(14.dp),
        verticalArrangement = Arrangement.spacedBy(10.dp),
    ) {
        Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
            node.icon("icon")?.let { Icon(it, contentDescription = null, tint = tone) }
            Column(Modifier.weight(1f).semantics(mergeDescendants = true) {}, Arrangement.spacedBy(2.dp)) {
                node.string("title")?.let { Text(it, color = scheme.onSurface, style = MaterialTheme.typography.titleMedium) }
                node.string("message")?.let { Text(it, color = scheme.onSurface, style = MaterialTheme.typography.bodyMedium) }
            }
        }
        if (node.element.children.drawn().isNotEmpty()) {
            CompositionLocalProvider(LocalTextAlign provides TextAlign.Start) {
                FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp)) { node.Children() }
            }
        }
    }
}
