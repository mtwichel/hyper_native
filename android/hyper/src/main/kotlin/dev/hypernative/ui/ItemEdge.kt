package dev.hypernative.ui

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.compositionLocalOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import dev.hypernative.core.Element
import dev.hypernative.core.keyed

/** Whether there is only room for a component's own size, as in an `item`. */
internal val LocalIsCompact = compositionLocalOf { false }

/** What is in an item's `<leading>` or `<trailing>`. */
@Composable
internal fun ItemEdge(elements: List<Element>, node: Node, modifier: Modifier = Modifier) {
    CompositionLocalProvider(LocalIsRow provides false, LocalIsCompact provides true) {
        Row(
            // Less than the text has, so that a button makes the row no higher.
            modifier.padding(vertical = 4.dp),
            Arrangement.spacedBy(8.dp, Alignment.CenterHorizontally), Alignment.CenterVertically,
        ) {
            for ((key, element) in elements.keyed()) key(key) {
                val width = when {
                    element.tag == "image" -> Modifier.width(40.dp)
                    element.tag == "progress" && element["value"] != null -> Modifier.width(80.dp)
                    // What fills any width would leave none for the title.
                    else -> Modifier.widthIn(max = 160.dp)
                }
                Column(width) {
                    ElementView(element, node.screen)
                    // Outside an item, these have it next to their label.
                    if (element.tag in setOf("toggle", "picker", "stepper") && element["style"].let { it != "inline" && it != "segmented" }) {
                        ErrorText(Node(element, node.screen, node.session))
                    }
                }
            }
        }
    }
}

// The row says what these inputs are for, so their labels are only read aloud.

@Composable
internal fun CompactToggle(node: Node) = Switch(
    node.value == "true", onCheckedChange = { node.value = it.toString() },
    Modifier.semantics { contentDescription = node.string("label").orEmpty() }, enabled = !node.isDisabled,
)

@Composable
internal fun CompactPicker(node: Node, options: List<Pair<String, String>>) {
    var isOpen by remember { mutableStateOf(false) }
    Box {
        val current = options.find { it.first == node.value }?.second.orEmpty()
        TextButton(
            onClick = { isOpen = true },
            Modifier.semantics { contentDescription = "${node.string("label").orEmpty()}, $current" }, enabled = !node.isDisabled,
        ) { Text(current) }
        DropdownMenu(expanded = isOpen, onDismissRequest = { isOpen = false }) {
            for ((value, text) in options) {
                DropdownMenuItem(text = { Text(text) }, onClick = {
                    node.value = value
                    isOpen = false
                })
            }
        }
    }
}
