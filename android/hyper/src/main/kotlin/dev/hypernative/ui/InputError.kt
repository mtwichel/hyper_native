package dev.hypernative.ui

import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp

/** What is wrong with an input, in the style of a text field's error. */
@Composable
internal fun ErrorText(node: Node, modifier: Modifier = Modifier) {
    node.string("error")?.let {
        Text(it, modifier.padding(top = 4.dp), color = MaterialTheme.colorScheme.error, style = MaterialTheme.typography.bodySmall)
    }
}

/** An input's label, with its error under it. A row that merges its semantics has both read aloud. */
@Composable
internal fun InputLabel(node: Node, modifier: Modifier) = Column(modifier.dimmed(node.isDisabled)) {
    Text(node.string("label").orEmpty(), style = MaterialTheme.typography.bodyLarge)
    ErrorText(node)
}
