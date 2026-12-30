package dev.hypernative.ui

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import dev.hypernative.core.Element
import dev.hypernative.core.drawn

@Composable
internal fun EmptyView(node: Node) = BoxWithConstraints {
    val (picture, actions) = node.element.emptyParts()
    val scheme = MaterialTheme.colorScheme
    // Inside something that scrolls there is no limit, and it can't scroll by itself.
    val fills = if (!constraints.hasBoundedHeight) Modifier else Modifier.verticalScroll(rememberScrollState()).heightIn(min = maxHeight)
    CompositionLocalProvider(LocalIsRow provides false, LocalTextAlign provides TextAlign.Center) {
        Column(
            Modifier.fillMaxWidth().then(fills).padding(32.dp),
            verticalArrangement = Arrangement.spacedBy(8.dp, Alignment.CenterVertically),
            horizontalAlignment = Alignment.CenterHorizontally,
        ) {
            if (picture.isNotEmpty()) {
                Column(
                    Modifier.widthIn(max = 240.dp).padding(bottom = 8.dp), Arrangement.spacedBy(8.dp), Alignment.CenterHorizontally,
                ) { Elements(picture, node.screen) }
            } else {
                node.icon("icon")?.let {
                    Icon(it, contentDescription = null, Modifier.padding(bottom = 8.dp).size(48.dp), tint = scheme.onSurfaceVariant)
                }
            }
            Text(
                node.string("title").orEmpty(), Modifier.semantics { heading() },
                style = MaterialTheme.typography.titleLarge, textAlign = TextAlign.Center,
            )
            node.string("message")?.let { Text(it, color = scheme.onSurfaceVariant, textAlign = TextAlign.Center) }
            if (actions.isNotEmpty()) {
                Column(
                    Modifier.widthIn(max = 360.dp).padding(top = 8.dp), Arrangement.spacedBy(8.dp), Alignment.CenterHorizontally,
                ) { Elements(actions, node.screen) }
            }
        }
    }
}

/** Whatever comes before the first button takes the icon's place, and the rest goes below the words. */
internal fun Element.emptyParts(): Pair<List<Element>, List<Element>> {
    val picture = children.takeWhile { listOf(it).drawn().firstOrNull()?.tag != "button" }
    return (if (picture.drawn().isEmpty()) emptyList() else picture) to children.drop(picture.size)
}
