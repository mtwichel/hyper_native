package dev.hypernative.ui

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.rotate
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.collapse
import androidx.compose.ui.semantics.expand
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.unit.dp
import dev.hypernative.core.Element
import dev.hypernative.core.Screen

private val chevron = pathIcon("expand", "M16.59,8.59L12,13.17 7.41,8.59 6,10l6,6 6,-6z")

/** The header of a collapsible section, which opens and closes it. */
@Composable
internal fun SectionHeader(section: Element, screen: Screen, style: TextStyle, color: Color, modifier: Modifier = Modifier) {
    val isOpen = screen.sections.isOpen(section)
    fun toggle() = screen.sections.toggle(section)
    Row(
        modifier.fillMaxWidth().clip(RoundedCornerShape(12.dp))
            .clickable(role = Role.Button) { toggle() }
            .semantics {
                heading()
                // TalkBack says from these whether it is open.
                if (isOpen) collapse { toggle(); true } else expand { toggle(); true }
            }
            .heightIn(min = 48.dp).padding(horizontal = 12.dp),
        Arrangement.spacedBy(8.dp), Alignment.CenterVertically,
    ) {
        Text(section["header"].orEmpty(), Modifier.weight(1f), color, style = style)
        Icon(chevron, contentDescription = null, Modifier.rotate(if (isOpen) 180f else 0f), tint = color)
    }
}
