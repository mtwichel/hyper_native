package dev.hypernative.ui

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.material3.Badge
import androidx.compose.material3.BadgedBox
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.FilledTonalButton
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.unit.dp
import dev.hypernative.core.Element
import dev.hypernative.core.Screen
import dev.hypernative.core.drawn

/** A button or menu in the top bar, where [closes] makes a text button into Android's X. */
@Composable
internal fun ToolbarButton(element: Element, screen: Screen, closes: Boolean = false) {
    val session = LocalSession.current
    val node = Node(element, screen, session)
    val label = node.string("label").orEmpty()
    val icon = node.icon("icon") ?: if (closes) session.registry.icons["close"] else null
    val isEnabled = !node.isDisabled && !node.isBusy
    when {
        element.tag == "menu" -> OverflowMenu(label, icon ?: session.registry.icons.getValue("more"), element.children, screen, !node.isDisabled)
        element.tag != "button" -> OnBar { ElementView(element, screen) }
        icon == null -> TextButton(onClick = node::perform, enabled = isEnabled, colors = barButtonColors()) { Text(label) }
        else -> IconButton(onClick = node::perform, enabled = isEnabled) {
            BadgedBox(badge = { node.string("badge")?.let { Badge { Text(it) } } }) {
                Icon(icon, contentDescription = label)
            }
        }
    }
}

@Composable
internal fun OverflowMenu(label: String, icon: ImageVector, items: List<Element>, screen: Screen, isEnabled: Boolean = true) {
    val session = LocalSession.current
    var isOpen by remember { mutableStateOf(false) }
    Box {
        IconButton(onClick = { isOpen = true }, enabled = isEnabled) { Icon(icon, contentDescription = label) }
        DropdownMenu(expanded = isOpen, onDismissRequest = { isOpen = false }) {
            // A menu inside a menu becomes part of it.
            for (item in items.drawn().flatMap { if (it.tag == "menu") it.children.drawn() else listOf(it) }) {
                val node = Node(item, screen, session)
                val color = if (node.string("role") == "destructive") MaterialTheme.colorScheme.error else MaterialTheme.colorScheme.onSurface
                DropdownMenuItem(
                    text = { Text(node.string("label").orEmpty(), color = color) },
                    onClick = {
                        isOpen = false
                        node.perform()
                    },
                    leadingIcon = node.icon("icon")?.let { { Icon(it, contentDescription = null, tint = color) } },
                    enabled = !node.isDisabled && !node.isBusy,
                )
            }
        }
    }
}

@Composable
internal fun ButtonView(node: Node) {
    val isEnabled = !node.isDisabled && !node.isBusy
    val isDestructive = node.string("role") == "destructive"
    val scheme = MaterialTheme.colorScheme
    val label: @Composable () -> Unit = {
        node.icon("icon")?.let {
            Icon(it, contentDescription = null, Modifier.size(18.dp))
            Spacer(Modifier.width(8.dp))
        }
        Text(node.string("label").orEmpty())
        node.string("badge")?.let {
            Spacer(Modifier.width(8.dp))
            Badge { Text(it) }
        }
    }
    when (node.string("style")) {
        "primary" -> Button(
            onClick = node::perform, if (LocalIsCompact.current) Modifier else Modifier.fillMaxWidth(), isEnabled, buttonShape,
            colors = if (isDestructive) ButtonDefaults.buttonColors(scheme.error, scheme.onError) else ButtonDefaults.buttonColors(),
        ) { label() }
        "secondary" -> FilledTonalButton(onClick = node::perform, enabled = isEnabled, shape = buttonShape) { label() }
        "outlined" -> OutlinedButton(
            onClick = node::perform, enabled = isEnabled, shape = buttonShape,
            colors = if (isDestructive) ButtonDefaults.outlinedButtonColors(contentColor = scheme.error) else ButtonDefaults.outlinedButtonColors(),
            border = ButtonDefaults.outlinedButtonBorder(isEnabled).let { if (isDestructive && isEnabled) BorderStroke(it.width, scheme.error) else it },
        ) { label() }
        else -> TextButton(
            onClick = node::perform, enabled = isEnabled,
            colors = if (isDestructive) ButtonDefaults.textButtonColors(contentColor = scheme.error) else ButtonDefaults.textButtonColors(),
        ) { label() }
    }
}
