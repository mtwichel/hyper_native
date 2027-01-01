package dev.hypernative.ui

import androidx.compose.material3.Icon
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import dev.hypernative.core.isTappable

/** Shows that something is chosen without a color. Read aloud only where no control says so already. */
@Composable
internal fun Checkmark(node: Node, color: Color, modifier: Modifier = Modifier) =
    Icon(node.iconNamed("check"), if (node.element.isTappable) null else node.words.selected, modifier, tint = color)

/** For the control that a screen reader finds. */
internal fun Modifier.selectable(node: Node) =
    if (node.isSelectable) semantics { selected = node.isSelected } else this
