package dev.hypernative.ui

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import dev.hypernative.core.Option

/** The options under a text field that fit what the user types. */
@Composable
internal fun Suggestions(suggestions: List<Option>, onChoose: (Option) -> Unit) {
    Column(
        Modifier.fillMaxWidth().semantics {
            liveRegion = LiveRegionMode.Polite
            contentDescription = if (suggestions.size == 1) "1 suggestion" else "${suggestions.size} suggestions"
        },
    ) {
        for (option in suggestions) {
            HorizontalDivider()
            Box(
                Modifier.fillMaxWidth().clickable(role = Role.Button) { onChoose(option) }
                    .heightIn(min = 48.dp).padding(horizontal = 16.dp),
                contentAlignment = Alignment.CenterStart,
            ) { Text(option.label) }
        }
    }
}
