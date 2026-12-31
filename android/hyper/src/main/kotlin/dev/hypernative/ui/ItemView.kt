package dev.hypernative.ui

import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import dev.hypernative.core.isTappable
import dev.hypernative.core.drawn
import dev.hypernative.core.parts

@Composable
internal fun ItemView(node: Node) {
    for (child in node.element.children) {
        if (child.tag in parts || child.tag == "leading" || child.tag == "trailing") continue
        node.session.warn("<item> ignores <${child.tag}>. Put it in <leading> or <trailing>, or register the whole row as a component.")
    }
    fun edge(tag: String) = node.element.children.filter { it.tag == tag }.flatMap { it.children }.takeIf { it.drawn().isNotEmpty() }.orEmpty()
    val leading = edge("leading")
    val trailing = edge("trailing")
    val scheme = MaterialTheme.colorScheme
    val isQuiet = node.string("tone") == "secondary"
    Row(
        // Outside a list, what it is in has the padding at the sides.
        Modifier.fillMaxWidth().heightIn(min = 56.dp).padding(horizontal = if (node.isRow) 16.dp else 0.dp)
            // One that can be tapped is read as a whole already. Either way, controls in it are read by themselves.
            .then(if (node.element.isTappable) Modifier else Modifier.semantics(mergeDescendants = true) {}),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        if (leading.isNotEmpty()) {
            ItemEdge(leading, node, Modifier.widthIn(min = 24.dp))
            Spacer(Modifier.width(16.dp))
        }
        node.icon("icon")?.let {
            Icon(it, contentDescription = null, tint = if (isQuiet) scheme.onSurfaceVariant else scheme.primary)
            Spacer(Modifier.width(16.dp))
        }
        Column(Modifier.weight(1f).padding(vertical = 10.dp)) {
            Text(
                node.string("title").orEmpty(), style = MaterialTheme.typography.bodyLarge,
                fontWeight = if (node.isSelected) FontWeight.SemiBold else null,
                color = if (node.isSelected) scheme.primary else if (isQuiet) scheme.onSurfaceVariant else Color.Unspecified,
            )
            node.string("subtitle")?.let {
                Text(it, style = MaterialTheme.typography.bodyMedium, color = scheme.onSurfaceVariant)
            }
        }
        val detail = node.string("detail")
        if (node.isBusy) {
            Spacer(Modifier.width(16.dp))
            CircularProgressIndicator(Modifier.size(20.dp), strokeWidth = 2.dp)
        } else if (detail != null) {
            Spacer(Modifier.width(16.dp))
            Text(detail, Modifier.padding(vertical = 10.dp), color = scheme.onSurfaceVariant)
        }
        if (node.isSelected) {
            Spacer(Modifier.width(16.dp))
            Checkmark(node, scheme.primary)
        }
        if (trailing.isNotEmpty()) {
            Spacer(Modifier.width(16.dp))
            ItemEdge(trailing, node)
        }
    }
}
