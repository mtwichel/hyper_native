package dev.hypernative.ui

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.Checkbox
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.InputChip
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.layout.LocalPinnableContainer
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.unit.dp
import dev.hypernative.core.customValue
import dev.hypernative.core.options
import dev.hypernative.core.valuesOf

private val Node.chosen get() = element.valuesOf(value)
private val Node.isFull get() = int("max")?.let { chosen.size >= it } ?: false

private fun Node.choose(option: String, isOn: Boolean) {
    if (!allows(option)) return
    enter((chosen - option + listOfNotNull(option.takeIf { isOn })).joinToString("\n"), Node.typingDelay)
}

/** Chips for what is chosen, and a button that opens the list. */
@Composable
internal fun MultiPickerView(node: Node) {
    if (node.string("style") in setOf("chips", "cards")) return ChoicesView(node)
    var isOpen by remember { mutableStateOf(false) }
    Column(Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 10.dp)) {
        InputLabel(node, Modifier.semantics(mergeDescendants = true) {})
        FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            for (value in node.chosen) {
                val label = node.element.options.find { it.value == value }?.label ?: value
                val remove = node.words.remove(label)
                InputChip(
                    selected = true, enabled = node.allows(value), onClick = { node.choose(value, false) }, label = { Text(label) },
                    modifier = Modifier.semantics { contentDescription = remove },
                    trailingIcon = { Icon(node.session.registry.icons.getValue("close"), contentDescription = null) },
                )
            }
        }
        TextButton(onClick = { isOpen = true }, enabled = !node.isDisabled) { Text(node.string("placeholder") ?: node.words.choose) }
    }
    if (isOpen) {
        // The keyboard makes the list behind this one shorter, which could end the row that this belongs to.
        val row = LocalPinnableContainer.current
        DisposableEffect(row) {
            val pin = row?.pin()
            onDispose { pin?.release() }
        }
        MultiPickerSheet(node) { isOpen = false }
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun MultiPickerSheet(node: Node, onDismiss: () -> Unit) {
    var text by remember { mutableStateOf("") }
    val isSearch = node.bool("search")
    val chosen = node.chosen
    val isFull = node.isFull
    val custom = node.element.customValue(text, chosen)
    val add = {
        if (custom != null && !isFull) {
            node.choose(custom, true)
            text = ""
        }
    }
    ModalBottomSheet(onDismissRequest = onDismiss, sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true)) {
        Column(Modifier.fillMaxHeight(0.9f).imePadding()) {
            Row(Modifier.padding(start = 16.dp, end = 8.dp), verticalAlignment = Alignment.CenterVertically) {
                Text(node.string("label").orEmpty(), Modifier.weight(1f), style = MaterialTheme.typography.titleLarge)
                TextButton(onClick = onDismiss) { Text(stringResource(android.R.string.ok)) }
            }
            if (isSearch || node.bool("custom")) {
                OutlinedTextField(
                    text, onValueChange = { text = it },
                    Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 8.dp),
                    label = { Text(if (isSearch) node.words.search else node.words.add) }, singleLine = true,
                    keyboardOptions = KeyboardOptions(imeAction = ImeAction.Done),
                    keyboardActions = KeyboardActions(onDone = { if (custom != null) add() else defaultKeyboardAction(ImeAction.Done) }),
                )
            }
            if (custom != null) {
                TextButton(onClick = add, Modifier.padding(horizontal = 4.dp), enabled = !isFull) { Text(node.words.addValue(custom)) }
            }
            LazyColumn(Modifier.weight(1f)) {
                items(node.options.zip(node.element.options).filter { !isSearch || text in it.second }) { (view, option) ->
                    val isOn = option.value in chosen
                    val isEnabled = node.allows(option.value)
                    Row(
                        Modifier.fillMaxWidth()
                            .toggleable(isOn, enabled = isEnabled, role = Role.Checkbox) { node.choose(option.value, it) }
                            .heightIn(min = 48.dp).padding(horizontal = 16.dp),
                        Arrangement.spacedBy(16.dp), Alignment.CenterVertically,
                    ) {
                        Checkbox(isOn, onCheckedChange = null, enabled = isEnabled)
                        OptionPicture(view, MaterialTheme.colorScheme.primary)
                        OptionText(view, Modifier.dimmed(!isEnabled))
                    }
                }
            }
        }
    }
}
