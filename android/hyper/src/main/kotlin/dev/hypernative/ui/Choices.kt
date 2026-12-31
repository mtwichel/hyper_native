package dev.hypernative.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.minimumInteractiveComponentSize
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import dev.hypernative.core.allows
import dev.hypernative.core.toggling
import dev.hypernative.core.valuesOf
import kotlin.time.Duration

internal val Node.options: List<Node> get() = element.children.filter { it.tag == "option" }.map { Node(it, screen, session) }
internal val Node.optionValue: String get() = string("value").orEmpty()
internal val Node.optionLabel: String get() = string("label") ?: optionValue

internal fun Node.isChosen(option: Node) = option.optionValue in element.valuesOf(value)
internal fun Node.allows(option: String) = !isDisabled && element.allows(option, value)
internal fun Node.toggle(option: Node) {
    val delay = if (element.tag == "multi-picker") Node.typingDelay else Duration.ZERO
    element.toggling(option.optionValue, value)?.let { enter(it, delay) }
}

/** The picture of an option, or its icon. */
@Composable
internal fun OptionPicture(option: Node, tint: Color, isSmall: Boolean = false) {
    val icon = option.icon("icon")
    val url = option.url("image")
    if (url != null) {
        val shape = if (isSmall) CircleShape else MaterialTheme.shapes.small
        RemoteImage(
            url, contentDescription = null,
            Modifier.size(if (isSmall) 24.dp else 40.dp).clip(shape).background(MaterialTheme.colorScheme.surfaceContainerHighest),
        )
    } else if (icon != null) {
        Icon(icon, contentDescription = null, if (isSmall) Modifier.size(18.dp) else Modifier, tint = tint)
    }
}

@Composable
internal fun OptionText(option: Node, modifier: Modifier = Modifier) = Column(modifier) {
    Text(option.optionLabel, style = MaterialTheme.typography.bodyLarge)
    option.string("detail")?.let {
        Text(it, color = MaterialTheme.colorScheme.onSurfaceVariant, style = MaterialTheme.typography.bodyMedium)
    }
}

/** All options of a picker as chips or cards. They are radio buttons or checkboxes for a screen reader. */
@Composable
internal fun ChoicesView(node: Node) {
    val isMultiple = node.element.tag == "multi-picker"
    val label = node.string("label")
    Column(
        Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 10.dp).then(if (isMultiple) Modifier else Modifier.selectableGroup())
            .semantics { if (label != null) contentDescription = label },
        verticalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        if (label != null) Text(label, Modifier.dimmed(node.isDisabled), style = MaterialTheme.typography.titleSmall)
        val options = @Composable { isChip: Boolean ->
            for (option in node.options) {
                val isChosen = node.isChosen(option)
                val isEnabled = node.allows(option.optionValue)
                val shape = if (isChip) CircleShape else MaterialTheme.shapes.large
                val area = (if (isChip) Modifier.minimumInteractiveComponentSize() else Modifier).dimmed(!isEnabled).clip(shape)
                val control = if (isMultiple) {
                    area.toggleable(isChosen, enabled = isEnabled, role = Role.Checkbox) { node.toggle(option) }
                } else {
                    area.selectable(isChosen, enabled = isEnabled, role = Role.RadioButton) { node.toggle(option) }
                }
                if (isChip) ChoiceChip(option, isChosen, control) else ChoiceCard(option, isChosen, control)
            }
        }
        if (node.string("style") == "chips") {
            FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp)) { options(true) }
        } else {
            options(false)
        }
        ErrorText(node)
    }
}

@Composable
private fun ChoiceChip(option: Node, isChosen: Boolean, modifier: Modifier) {
    val scheme = MaterialTheme.colorScheme
    val color = if (isChosen) scheme.primary else scheme.onSurface
    Row(
        modifier.border(if (isChosen) 1.5.dp else 1.dp, if (isChosen) scheme.primary else scheme.outlineVariant, CircleShape)
            .background(if (isChosen) scheme.primary.copy(alpha = 0.15f) else Color.Transparent, CircleShape)
            .padding(horizontal = 12.dp, vertical = 6.dp),
        horizontalArrangement = Arrangement.spacedBy(6.dp), verticalAlignment = Alignment.CenterVertically,
    ) {
        if (isChosen) Icon(option.iconNamed("check"), contentDescription = null, Modifier.size(18.dp), tint = color)
        if (!isChosen || option.string("image") != null) OptionPicture(option, color, isSmall = true)
        Text(option.optionLabel, color = color, style = MaterialTheme.typography.labelLarge)
        option.string("detail")?.let { Text(it, color = scheme.onSurfaceVariant, style = MaterialTheme.typography.labelLarge) }
    }
}

@Composable
private fun ChoiceCard(option: Node, isChosen: Boolean, modifier: Modifier) {
    val scheme = MaterialTheme.colorScheme
    val shape = MaterialTheme.shapes.large
    Row(
        modifier.fillMaxWidth()
            .border(if (isChosen) 2.dp else 1.dp, if (isChosen) scheme.primary else scheme.outlineVariant, shape)
            .background(if (isChosen) scheme.primary.copy(alpha = 0.1f) else Color.Transparent, shape)
            .heightIn(min = 56.dp).padding(horizontal = 16.dp, vertical = 12.dp),
        horizontalArrangement = Arrangement.spacedBy(16.dp), verticalAlignment = Alignment.CenterVertically,
    ) {
        OptionPicture(option, scheme.primary)
        OptionText(option, Modifier.weight(1f))
        if (isChosen) Icon(option.iconNamed("check"), contentDescription = null, tint = scheme.primary)
    }
}

/** What a menu shows for each option. */
@Composable
internal fun OptionMenuItems(node: Node, onDone: () -> Unit) {
    for (option in node.options) {
        val icon = option.icon("icon")
        DropdownMenuItem(
            text = { OptionText(option) },
            leadingIcon = if (icon == null) null else { { Icon(icon, contentDescription = null) } },
            enabled = node.allows(option.optionValue),
            onClick = {
                node.toggle(option)
                onDone()
            },
        )
    }
}
