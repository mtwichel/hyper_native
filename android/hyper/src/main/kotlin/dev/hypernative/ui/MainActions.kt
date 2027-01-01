package dev.hypernative.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.material3.Badge
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.ExtendedFloatingActionButton
import androidx.compose.material3.FilledTonalButton
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.disabled
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import dev.hypernative.core.Element
import dev.hypernative.core.Screen

/** What is below the content: the pinned buttons, and then [bar]. It moves up with the keyboard. */
@Composable
internal fun PinnedActions(pinned: List<Element>, screen: Screen, bar: (@Composable () -> Unit)?) {
    Column(Modifier.background(MaterialTheme.colorScheme.surfaceContainerLow).imePadding()) {
        if (pinned.isNotEmpty()) {
            HorizontalDivider()
            Column(
                Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 10.dp), Arrangement.spacedBy(8.dp),
            ) { for (item in pinned) PinnedButton(Node(item, screen, LocalSession.current)) }
        }
        if (bar != null) bar() else Spacer(Modifier.fillMaxWidth().navigationBarsPadding())
    }
}

@Composable
internal fun FloatingActions(floating: List<Element>, screen: Screen) {
    Column(horizontalAlignment = Alignment.End, verticalArrangement = Arrangement.spacedBy(12.dp)) {
        for (item in floating) FloatingButton(Node(item, screen, LocalSession.current))
    }
}

@Composable
private fun PinnedButton(node: Node) {
    val scheme = MaterialTheme.colorScheme
    val isEnabled = !node.bool("disabled") && !node.isBusy
    val modifier = Modifier.fillMaxWidth().heightIn(min = 48.dp)
    if (node.string("style") in setOf("secondary", "outlined")) {
        FilledTonalButton(node::perform, modifier, isEnabled) { Label(node) }
    } else {
        val colors = if (node.string("role") == "destructive") {
            ButtonDefaults.buttonColors(containerColor = scheme.error, contentColor = scheme.onError)
        } else {
            ButtonDefaults.buttonColors()
        }
        Button(node::perform, modifier, isEnabled, colors = colors) { Label(node) }
    }
}

@Composable
private fun FloatingButton(node: Node) {
    val scheme = MaterialTheme.colorScheme
    val isEnabled = !node.bool("disabled") && !node.isBusy
    val (container, content) = when {
        !isEnabled -> scheme.surfaceContainerHighest to scheme.onSurface.copy(alpha = 0.38f)
        node.string("role") == "destructive" -> scheme.errorContainer to scheme.onErrorContainer
        node.string("style") in setOf("secondary", "outlined") -> scheme.secondaryContainer to scheme.onSecondaryContainer
        else -> scheme.primaryContainer to scheme.onPrimaryContainer
    }
    // Material has no disabled one.
    ExtendedFloatingActionButton(
        onClick = { if (isEnabled) node.perform() },
        modifier = Modifier.semantics { if (!isEnabled) disabled() },
        containerColor = container, contentColor = content,
    ) { Label(node) }
}

@Composable
private fun Label(node: Node) {
    node.icon("icon")?.let {
        Icon(it, contentDescription = null, Modifier.size(20.dp))
        Spacer(Modifier.width(8.dp))
    }
    Text(node.string("label").orEmpty())
    node.string("badge")?.let {
        Spacer(Modifier.width(8.dp))
        Badge { Text(it) }
    }
}
