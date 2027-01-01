package dev.hypernative.ui

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.toggleable
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.FilledTonalIconButton
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.LocalContentColor
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.RadioButton
import androidx.compose.material3.SegmentedButton
import androidx.compose.material3.SegmentedButtonDefaults
import androidx.compose.material3.SingleChoiceSegmentedButtonRow
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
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
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.text.input.VisualTransformation
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import dev.hypernative.core.isCollapsible
import dev.hypernative.core.isDisabled
import dev.hypernative.core.keyed
import dev.hypernative.core.limited
import dev.hypernative.core.suggestions

/** The side that lines of a `text` align to, which is that of the column around it. */
internal val LocalTextAlign = compositionLocalOf { TextAlign.Start }

internal val rowPadding = Modifier.padding(horizontal = 16.dp, vertical = 10.dp)

internal fun Registry.registerCore() {
    // Layout
    component("column") { node ->
        Column(
            (if (LocalIsCompact.current) Modifier else Modifier.fillMaxWidth()).padding((node.float("padding") ?: 0f).dp),
            verticalArrangement = Arrangement.spacedBy((node.float("spacing") ?: 8f).dp),
            horizontalAlignment = when (node.string("align")) {
                "center" -> Alignment.CenterHorizontally
                "trailing" -> Alignment.End
                else -> Alignment.Start
            },
        ) {
            val lines = when (node.string("align")) {
                "center" -> TextAlign.Center
                "trailing" -> TextAlign.End
                else -> TextAlign.Start
            }
            CompositionLocalProvider(LocalTextAlign provides lines) { node.Children() }
        }
    }
    component("row") { node ->
        if (node.bool("wrap")) return@component WrappingRow(node)
        Row(
            // A list gives its rows no padding, and what is inside one gives itself none.
            if (node.isRow) rowPadding else Modifier,
            horizontalArrangement = Arrangement.spacedBy((node.float("spacing") ?: 8f).dp),
            verticalAlignment = when (node.string("align")) {
                "top" -> Alignment.Top
                "bottom" -> Alignment.Bottom
                else -> Alignment.CenterVertically
            },
        ) {
            for ((key, child) in node.element.children.keyed()) key(key) {
                if (child.tag == "spacer") {
                    Spacer(Modifier.weight(1f))
                } else {
                    CompositionLocalProvider(LocalIsRow provides false) { Elements(listOf(child), node.screen) }
                }
            }
        }
    }
    // Those in a place where they can scroll are drawn by the screen.
    component("list") { MisplacedList(it) }
    component("grid") { MisplacedGrid(it) }
    component("section") { node ->
        Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
            if (node.element.isCollapsible) {
                SectionHeader(node.element, node.screen, MaterialTheme.typography.titleSmall, LocalContentColor.current)
            } else {
                node.string("header")?.let { Text(it, style = MaterialTheme.typography.titleSmall) }
            }
            if (node.screen.sections.isOpen(node.element)) {
                CompositionLocalProvider(LocalTextAlign provides TextAlign.Start) { node.Children() }
                node.string("footer")?.let { Text(it, style = MaterialTheme.typography.bodySmall) }
            }
        }
    }
    // Whatever draws elements puts what is in a slot in its place.
    component("slot") { it.Children() }
    component("card") { CardView(it) }
    component("carousel") { CarouselView(it) }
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
    component("image") { ImageView(it) }
    component("video") { VideoView(it) }
    component("code-image") { CodeImageView(it) }
    component("avatar") { AvatarView(it) }
    component("avatar-stack") { AvatarStackView(it) }
    component("item") { ItemView(it) }
    component("badge") { BadgeView(it) }
    component("chip", handlesTaps = true) { ChipView(it) }
    component("banner") { BannerView(it) }
    component("progress") { ProgressComponent(it) }
    component("countdown") { CountdownView(it) }
    component("empty") { EmptyView(it) }

    // Actions
    component("button", handlesTaps = true) { node ->
        // In a list, a button is a row like any other.
        Box(if (LocalIsRow.current && node.string("style") in setOf("primary", "outlined")) Modifier.padding(16.dp) else Modifier) { ButtonView(node) }
    }
    component("menu", handlesTaps = true) { node ->
        OverflowMenu(node.string("label").orEmpty(), node.icon("icon") ?: icons.getValue("more"), node.element.children, node.screen, !node.isDisabled)
    }

    // Input
    component("form") { it.Children() }
    input("text-field") { TextFieldView(it) }
    input("text-area") { TextFieldView(it, isArea = true) }
    input("date-field") { DateFieldView(it) }
    input("file-field") { FileFieldView(it) }
    input("toggle", default = { "false" }) { ToggleView(it) }
    input("picker", default = { picker -> picker.children.find { it.tag == "option" && !it.isDisabled }?.get("value").orEmpty() }) { PickerView(it) }
    input("multi-picker") { MultiPickerView(it) }
    input("stepper", default = { it["min"] ?: "0" }) { StepperView(it) }
}

@Composable
internal fun Node.tone(): Color? = when (string("tone")) {
    "accent" -> MaterialTheme.colorScheme.primary
    "secondary" -> MaterialTheme.colorScheme.onSurfaceVariant
    "success" -> LocalServerTones.current.success ?: Color(0xFF2E7D32)
    "warning" -> LocalServerTones.current.warning ?: Color(0xFFB26A00)
    "danger" -> MaterialTheme.colorScheme.error
    else -> null
}

@Composable
private fun TextView(node: Node) {
    val type = MaterialTheme.typography
    val isQuote = node.string("style") == "quote"
    val color = node.tone() ?: MaterialTheme.colorScheme.run { if (isQuote) onSurfaceVariant else onSurface }
    Text(
        inlineText(node),
        // In a list, text needs the padding of a row. Elsewhere its container spaces it.
        (if (LocalIsRow.current) rowPadding else Modifier).then(if (isQuote) Modifier.quoted(color) else Modifier),
        color = color,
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
        textAlign = LocalTextAlign.current,
        maxLines = node.int("max-lines")?.takeIf { it > 0 } ?: Int.MAX_VALUE,
        overflow = TextOverflow.Ellipsis,
    )
}

/** A bar in front of the words. */
private fun Modifier.quoted(color: Color) = drawBehind {
    val width = 3.dp.toPx()
    val x = if (layoutDirection == LayoutDirection.Ltr) 0f else size.width - width
    drawRect(color.copy(alpha = 0.5f), Offset(x, 0f), Size(width, size.height))
}.padding(start = 14.dp)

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
                node.choose(it)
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
    val phone = if (kind == "phone") rememberPhone(node) else null
    OutlinedTextField(
        value = phone?.digits ?: node.value,
        onValueChange = {
            onType()
            if (phone != null) return@OutlinedTextField phone.enter(it)
            node.enter(it.limited(node.int("max-length"), old = node.value), delay = Node.typingDelay)
        },
        modifier = Modifier.fillMaxWidth()
            .then(if (LocalIsCompact.current) Modifier else Modifier.padding(horizontal = 16.dp, vertical = 12.dp))
            .textHints(node, kind),
        enabled = !node.isDisabled,
        label = (node.string("label") ?: node.string("placeholder"))?.let { { Text(it) } },
        placeholder = node.string("placeholder")?.takeIf { node.string("label") != null }?.let { { Text(it) } },
        isError = error != null,
        supportingText = error?.let { { Text(it) } },
        singleLine = !isArea,
        minLines = minLines,
        maxLines = if (isArea) maxOf(minLines, node.int("max-lines") ?: 8) else 1,
        visualTransformation = phone ?: if (isPassword) PasswordVisualTransformation() else VisualTransformation.None,
        keyboardOptions = keyboardFor(node, kind),
    )
}

@Composable
private fun ToggleView(node: Node) {
    if (LocalIsCompact.current) return CompactToggle(node)
    val isOn = node.value == "true"
    Row(
        Modifier.fillMaxWidth()
            .toggleable(isOn, enabled = !node.isDisabled, role = Role.Switch) { node.value = it.toString() }
            .heightIn(min = 56.dp).padding(horizontal = 16.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        InputLabel(node, Modifier.weight(1f))
        Switch(isOn, onCheckedChange = null, enabled = !node.isDisabled)
    }
}

@Composable
private fun PickerView(node: Node) {
    val options = node.options
    val label = node.string("label").orEmpty()
    when (node.string("style")) {
        "chips", "cards" -> ChoicesView(node)
        "segmented" -> Column(Modifier.fillMaxWidth().then(rowPadding)) {
            SingleChoiceSegmentedButtonRow(Modifier.fillMaxWidth()) {
                options.forEachIndexed { index, option ->
                    SegmentedButton(
                        selected = node.isChosen(option), onClick = { node.toggle(option) },
                        shape = SegmentedButtonDefaults.itemShape(index, options.size),
                        enabled = node.allows(option.optionValue),
                    ) { Text(option.optionLabel) }
                }
            }
            ErrorText(node)
        }
        "inline" -> Column {
            if (label.isNotEmpty()) Text(label, rowPadding.dimmed(node.isDisabled), style = MaterialTheme.typography.titleSmall)
            for (option in options) {
                val isEnabled = node.allows(option.optionValue)
                Row(
                    Modifier.fillMaxWidth().selectable(node.isChosen(option), enabled = isEnabled, role = Role.RadioButton) { node.toggle(option) }
                        .then(rowPadding),
                    Arrangement.spacedBy(16.dp), Alignment.CenterVertically,
                ) {
                    RadioButton(selected = node.isChosen(option), onClick = null, enabled = isEnabled)
                    OptionPicture(option, MaterialTheme.colorScheme.primary)
                    OptionText(option, Modifier.dimmed(!isEnabled))
                }
            }
            ErrorText(node, rowPadding)
        }
        else -> {
            if (LocalIsCompact.current) return CompactPicker(node)
            var isOpen by remember { mutableStateOf(false) }
            Row(
                Modifier.fillMaxWidth().clickable(enabled = !node.isDisabled, role = Role.DropdownList) { isOpen = true }
                    .heightIn(min = 56.dp).then(rowPadding).semantics(mergeDescendants = true) {},
                verticalAlignment = Alignment.CenterVertically,
            ) {
                InputLabel(node, Modifier.weight(1f))
                Box(Modifier.dimmed(node.isDisabled)) {
                    Text(options.find(node::isChosen)?.optionLabel.orEmpty(), color = MaterialTheme.colorScheme.primary)
                    DropdownMenu(expanded = isOpen, onDismissRequest = { isOpen = false }) {
                        OptionMenuItems(node) { isOpen = false }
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
    val isCompact = LocalIsCompact.current
    val decrease = node.words.decrease(label)
    val increase = node.words.increase(label)
    Row(
        if (isCompact) Modifier else Modifier.fillMaxWidth().heightIn(min = 56.dp).padding(start = 16.dp, end = 8.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        if (!isCompact) InputLabel(node, Modifier.weight(1f).semantics(mergeDescendants = true) {})
        FilledTonalIconButton(
            onClick = { node.value = (value - 1).toString() }, enabled = !node.isDisabled && value > (node.int("min") ?: 0),
            modifier = Modifier.semantics { contentDescription = decrease },
        ) { Text("−", style = MaterialTheme.typography.titleLarge) }
        Text("$value", Modifier.width(36.dp).dimmed(node.isDisabled), textAlign = TextAlign.Center)
        FilledTonalIconButton(
            onClick = { node.value = (value + 1).toString() }, enabled = !node.isDisabled && value < (node.int("max") ?: Int.MAX_VALUE),
            modifier = Modifier.semantics { contentDescription = increase },
        ) { Text("+", style = MaterialTheme.typography.titleLarge) }
    }
}
