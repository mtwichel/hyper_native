package dev.hypernative.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.FilledTonalIconButton
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.RadioButton
import androidx.compose.material3.SegmentedButton
import androidx.compose.material3.SegmentedButtonDefaults
import androidx.compose.material3.SingleChoiceSegmentedButtonRow
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.text.input.VisualTransformation
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.dp
import dev.hypernative.core.limited
import dev.hypernative.core.suggestions
import kotlin.time.Duration.Companion.milliseconds

private val rowPadding = Modifier.padding(horizontal = 16.dp, vertical = 10.dp)

internal fun Registry.registerCore() {
    // Layout
    component("column") { node ->
        Column(
            Modifier.fillMaxWidth().padding((node.float("padding") ?: 0f).dp),
            verticalArrangement = Arrangement.spacedBy((node.float("spacing") ?: 8f).dp),
            horizontalAlignment = when (node.string("align")) {
                "center" -> Alignment.CenterHorizontally
                "trailing" -> Alignment.End
                else -> Alignment.Start
            },
        ) { node.Children() }
    }
    component("row") { node ->
        Row(
            horizontalArrangement = Arrangement.spacedBy((node.float("spacing") ?: 8f).dp),
            verticalAlignment = when (node.string("align")) {
                "top" -> Alignment.Top
                "bottom" -> Alignment.Bottom
                else -> Alignment.CenterVertically
            },
        ) {
            for (child in node.element.children) {
                if (child.tag == "spacer") Spacer(Modifier.weight(1f)) else Elements(listOf(child), node.screen)
            }
        }
    }
    component("list") { ListView(it) }
    component("section") { node ->
        Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
            node.string("header")?.let { Text(it, style = MaterialTheme.typography.titleSmall) }
            node.Children()
            node.string("footer")?.let { Text(it, style = MaterialTheme.typography.bodySmall) }
        }
    }
    component("spacer") { Spacer(Modifier.size(8.dp)) }
    component("divider") { HorizontalDivider() }

    // Content
    component("text") { TextView(it) }
    component("icon") { node ->
        node.icon("name")?.let {
            val size = when (node.string("size")) {
                "small" -> 16.dp
                "large" -> 56.dp
                else -> 24.dp
            }
            Icon(it, contentDescription = null, Modifier.size(size), tint = node.tone() ?: MaterialTheme.colorScheme.onSurface)
        }
    }
    component("image") { RemoteImage(it) }
    component("item") { ItemView(it) }
    component("badge") { node ->
        val color = node.tone() ?: MaterialTheme.colorScheme.onSurfaceVariant
        Text(
            node.text,
            Modifier.background(color.copy(alpha = 0.15f), CircleShape).padding(horizontal = 8.dp, vertical = 3.dp),
            color = color, style = MaterialTheme.typography.labelMedium,
        )
    }
    component("progress") { node ->
        val value = node.float("value")
        if (value == null) CircularProgressIndicator() else LinearProgressIndicator({ value.coerceIn(0f, 1f) }, Modifier.fillMaxWidth())
    }
    component("empty") { EmptyView(it) }

    // Actions
    component("button", handlesTaps = true) { node ->
        // In a list, a button is a row like any other.
        Box(if (LocalIsRow.current && node.string("style") == "primary") Modifier.padding(16.dp) else Modifier) { ButtonView(node) }
    }
    component("menu", handlesTaps = true) { node ->
        OverflowMenu(node.string("label").orEmpty(), node.icon("icon") ?: icons.getValue("more"), node.element.children, node.screen)
    }

    // Input
    component("form") { it.Children() }
    input("text-field") { TextFieldView(it) }
    input("text-area") { TextFieldView(it, isArea = true) }
    input("date-field") { DateFieldView(it) }
    input("toggle", default = { "false" }) { ToggleView(it) }
    input("picker", default = { picker -> picker.children.find { it.tag == "option" }?.get("value").orEmpty() }) { PickerView(it) }
    input("stepper", default = { it["min"] ?: "0" }) { StepperView(it) }
}

@Composable
private fun Node.tone(): Color? = when (string("tone")) {
    "accent" -> MaterialTheme.colorScheme.primary
    "secondary" -> MaterialTheme.colorScheme.onSurfaceVariant
    "success" -> Color(0xFF2E7D32)
    "warning" -> Color(0xFFB26A00)
    "danger" -> MaterialTheme.colorScheme.error
    else -> null
}

@Composable
private fun TextView(node: Node) {
    val type = MaterialTheme.typography
    Text(
        node.text,
        // In a list, text needs the padding of a row. Elsewhere its container spaces it.
        if (LocalIsRow.current) rowPadding else Modifier,
        color = node.tone() ?: MaterialTheme.colorScheme.onSurface,
        style = when (node.string("style")) {
            "title" -> type.headlineSmall
            "headline" -> type.titleMedium
            "subheadline" -> type.bodyMedium
            "caption" -> type.bodySmall
            else -> type.bodyLarge
        },
        fontWeight = when (node.string("weight")) {
            "semibold" -> FontWeight.SemiBold
            "bold" -> FontWeight.Bold
            else -> null
        },
    )
}

@Composable
private fun ItemView(node: Node) {
    val scheme = MaterialTheme.colorScheme
    Row(
        Modifier.fillMaxWidth().heightIn(min = 56.dp).then(rowPadding).semantics(mergeDescendants = true) {},
        verticalAlignment = Alignment.CenterVertically,
    ) {
        node.icon("icon")?.let {
            Icon(it, contentDescription = null, tint = scheme.primary)
            Spacer(Modifier.width(16.dp))
        }
        Column(Modifier.weight(1f)) {
            Text(node.string("title").orEmpty(), style = MaterialTheme.typography.bodyLarge)
            node.string("subtitle")?.let {
                Text(it, style = MaterialTheme.typography.bodyMedium, color = scheme.onSurfaceVariant)
            }
        }
        Spacer(Modifier.width(16.dp))
        if (node.isBusy) {
            CircularProgressIndicator(Modifier.size(20.dp), strokeWidth = 2.dp)
        } else {
            node.string("detail")?.let { Text(it, color = scheme.onSurfaceVariant) }
        }
    }
}

@Composable
private fun EmptyView(node: Node) {
    Column(
        Modifier.fillMaxSize().padding(32.dp),
        verticalArrangement = Arrangement.spacedBy(8.dp, Alignment.CenterVertically),
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        node.icon("icon")?.let {
            Icon(it, contentDescription = null, Modifier.size(48.dp), tint = MaterialTheme.colorScheme.onSurfaceVariant)
        }
        Text(node.string("title").orEmpty(), style = MaterialTheme.typography.titleLarge, textAlign = TextAlign.Center)
        node.string("message")?.let {
            Text(it, color = MaterialTheme.colorScheme.onSurfaceVariant, textAlign = TextAlign.Center)
        }
    }
}

@Composable
private fun RemoteImage(node: Node) {
    val url = node.string("src")?.let { runCatching { node.screen.url.resolve(it) }.getOrNull() }
    var size by remember { mutableStateOf(IntSize.Zero) }
    val image = rememberRemoteImage(url, size)
    val label = node.string("label")
    Box(
        Modifier.fillMaxWidth().aspectRatio(node.float("ratio")?.takeIf { it > 0 } ?: 1f)
            .background(MaterialTheme.colorScheme.surfaceContainerHigh)
            .onSizeChanged { size = it }
            .semantics { if (label != null) contentDescription = label },
    ) {
        if (image != null) {
            androidx.compose.foundation.Image(
                image, contentDescription = null, Modifier.fillMaxSize(),
                contentScale = androidx.compose.ui.layout.ContentScale.Crop,
            )
        }
    }
}

@Composable
private fun TextFieldView(node: Node, isArea: Boolean = false) {
    // Whether the user is typing, rather than done with it.
    var isSuggesting by remember { mutableStateOf(false) }
    // Also has the focus while a suggestion does.
    Column(Modifier.onFocusChanged { if (!it.hasFocus) isSuggesting = false }) {
        TextInput(node, isArea) { isSuggesting = true }
        val suggestions = if (isSuggesting && !isArea) node.element.suggestions(node.value) else emptyList()
        if (suggestions.isNotEmpty()) {
            Suggestions(suggestions) {
                isSuggesting = false
                node.fillIn(it.value)
            }
        }
    }
}

@Composable
private fun TextInput(node: Node, isArea: Boolean, onType: () -> Unit) {
    val error = node.string("error")
    val kind = if (isArea) null else node.string("kind")
    val isPassword = kind == "password"
    val minLines = if (isArea) maxOf(1, node.int("min-lines") ?: 3) else 1
    OutlinedTextField(
        value = node.value,
        onValueChange = {
            onType()
            node.enter(it.limited(node.int("max-length"), old = node.value), delay = 300.milliseconds)
        },
        modifier = Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 12.dp).textHints(node, kind),
        label = (node.string("label") ?: node.string("placeholder"))?.let { { Text(it) } },
        placeholder = node.string("placeholder")?.takeIf { node.string("label") != null }?.let { { Text(it) } },
        isError = error != null,
        supportingText = error?.let { { Text(it) } },
        singleLine = !isArea,
        minLines = minLines,
        maxLines = if (isArea) maxOf(minLines, node.int("max-lines") ?: 8) else 1,
        visualTransformation = if (isPassword) PasswordVisualTransformation() else VisualTransformation.None,
        keyboardOptions = keyboardFor(node, kind),
    )
}

@Composable
private fun ToggleView(node: Node) {
    val isOn = node.value == "true"
    Row(
        Modifier.fillMaxWidth()
            .toggleable(isOn, role = Role.Switch) { node.value = it.toString() }
            .heightIn(min = 56.dp).padding(horizontal = 16.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        InputLabel(node, Modifier.weight(1f))
        Switch(isOn, onCheckedChange = null)
    }
}

@Composable
private fun PickerView(node: Node) {
    val options = node.element.children.filter { it.tag == "option" }
        .map { it["value"].orEmpty() to it["label"].orEmpty() }
    val label = node.string("label").orEmpty()
    when (node.string("style")) {
        "segmented" -> Column(Modifier.fillMaxWidth().then(rowPadding)) {
            SingleChoiceSegmentedButtonRow(Modifier.fillMaxWidth()) {
                options.forEachIndexed { index, (value, text) ->
                    SegmentedButton(
                        selected = node.value == value, onClick = { node.value = value },
                        shape = SegmentedButtonDefaults.itemShape(index, options.size),
                    ) { Text(text) }
                }
            }
            ErrorText(node)
        }
        "inline" -> Column {
            if (label.isNotEmpty()) Text(label, rowPadding, style = MaterialTheme.typography.titleSmall)
            for ((value, text) in options) {
                Row(
                    Modifier.fillMaxWidth().clickable(role = Role.RadioButton) { node.value = value }.then(rowPadding),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    RadioButton(selected = node.value == value, onClick = null)
                    Text(text, Modifier.padding(start = 16.dp))
                }
            }
            ErrorText(node, rowPadding)
        }
        else -> {
            var isOpen by remember { mutableStateOf(false) }
            Row(
                Modifier.fillMaxWidth().clickable(role = Role.DropdownList) { isOpen = true }
                    .heightIn(min = 56.dp).then(rowPadding).semantics(mergeDescendants = true) {},
                verticalAlignment = Alignment.CenterVertically,
            ) {
                InputLabel(node, Modifier.weight(1f))
                Box {
                    Text(options.find { it.first == node.value }?.second.orEmpty(), color = MaterialTheme.colorScheme.primary)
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
        }
    }
}

@Composable
private fun StepperView(node: Node) {
    val value = node.value.toIntOrNull() ?: 0
    val label = node.string("label").orEmpty()
    Row(
        Modifier.fillMaxWidth().heightIn(min = 56.dp).padding(start = 16.dp, end = 8.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        InputLabel(node, Modifier.weight(1f).semantics(mergeDescendants = true) {})
        FilledTonalIconButton(
            onClick = { node.value = (value - 1).toString() }, enabled = value > (node.int("min") ?: 0),
            modifier = Modifier.semantics { contentDescription = "Decrease $label" },
        ) { Text("−", style = MaterialTheme.typography.titleLarge) }
        Text("$value", Modifier.width(36.dp), textAlign = TextAlign.Center)
        FilledTonalIconButton(
            onClick = { node.value = (value + 1).toString() }, enabled = value < (node.int("max") ?: Int.MAX_VALUE),
            modifier = Modifier.semantics { contentDescription = "Increase $label" },
        ) { Text("+", style = MaterialTheme.typography.titleLarge) }
    }
}
