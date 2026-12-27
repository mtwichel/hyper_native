package example.hypercoffee

import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.animateDpAsState
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.unit.dp
import dev.hypernative.ui.pathIcon

// Ordinary composables. None of them knows about the server.

private val cup = pathIcon("cup", "M20,3H4v10c0,2.21 1.79,4 4,4h6c2.21,0 4,-1.79 4,-4v-3h2c1.11,0 2,-0.9 2,-2V5c0,-1.11 -0.89,-2 -2,-2zM20,8h-2V5h2v3zM2,21h18v-2H2v2z")
private val heart = pathIcon("heart", "M12,21.35l-1.45,-1.32C5.4,15.36 2,12.28 2,8.5 2,5.42 4.42,3 7.5,3c1.74,0 3.41,0.81 4.5,2.09C13.09,3.81 14.76,3 16.5,3 19.58,3 22,5.42 22,8.5c0,3.78 -3.4,6.86 -8.55,11.54L12,21.35z")

private fun Color.gradient() = Brush.verticalGradient(listOf(copy(alpha = 0.75f), this))

@Composable
fun DrinkCard(name: String, note: String, price: String, color: Color, isFavorite: Boolean) {
    Row(
        Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 12.dp).semantics(mergeDescendants = true) {},
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(16.dp),
    ) {
        Box(Modifier.size(48.dp).background(color.gradient(), RoundedCornerShape(14.dp)), contentAlignment = Alignment.Center) {
            Icon(cup, contentDescription = null, tint = Color.White)
        }
        Column(Modifier.weight(1f)) {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                Text(name, style = MaterialTheme.typography.titleMedium)
                if (isFavorite) Icon(heart, contentDescription = "Favorite", Modifier.size(16.dp), tint = Color(0xFFD81B60))
            }
            Text(note, style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
        }
        Text(price, color = MaterialTheme.colorScheme.onSurfaceVariant)
    }
}

@Composable
fun DrinkHero(color: Color, price: String) {
    Box(Modifier.fillMaxWidth().height(180.dp).background(color.gradient())) {
        Icon(cup, contentDescription = null, Modifier.size(88.dp).align(Alignment.Center), tint = Color.White)
        Text(
            price,
            Modifier.align(Alignment.BottomEnd).padding(12.dp)
                .background(MaterialTheme.colorScheme.surface.copy(alpha = 0.9f), CircleShape)
                .padding(horizontal = 14.dp, vertical = 6.dp),
            style = MaterialTheme.typography.titleMedium,
        )
    }
}

private val stepIcons = listOf(
    pathIcon("received", "M9,16.17L4.83,12l-1.42,1.41L9,19 21,7l-1.41,-1.41z"),
    cup,
    pathIcon("ready", "M12,22c1.1,0 2,-0.9 2,-2h-4c0,1.1 0.9,2 2,2zM18,16v-5c0,-3.07 -1.63,-5.64 -4.5,-6.32V4c0,-0.83 -0.67,-1.5 -1.5,-1.5s-1.5,0.67 -1.5,1.5v0.68C7.64,5.36 6,7.92 6,11v5l-2,2v1h16v-1l-2,-2z"),
    heart,
)

/** Animates from one step to the next when the server sends a new `step`. */
@Composable
fun OrderProgress(step: Int, label: String) {
    val scheme = MaterialTheme.colorScheme
    Column(
        Modifier.fillMaxWidth().padding(20.dp).clearAndSetSemantics {
            contentDescription = "Order status"
            stateDescription = label
        },
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(16.dp),
    ) {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
            stepIcons.forEachIndexed { index, icon ->
                val isDone = index <= step
                val fill by animateColorAsState(if (isDone) scheme.primary else scheme.surfaceContainerHighest)
                val size by animateDpAsState(if (index == step) 42.dp else 34.dp)
                if (index > 0) Box(Modifier.weight(1f).height(4.dp).background(fill, CircleShape))
                Box(Modifier.size(size).background(fill, CircleShape), contentAlignment = Alignment.Center) {
                    Icon(icon, contentDescription = null, Modifier.size(18.dp), tint = if (isDone) scheme.onPrimary else scheme.onSurfaceVariant)
                }
            }
        }
        AnimatedContent(label) { Text(it, style = MaterialTheme.typography.titleLarge) }
    }
}

/** A custom input. Its value is submitted with the form, like a built-in one. */
@Composable
fun CupSizePicker(size: String, onSelect: (String) -> Unit) {
    val scheme = MaterialTheme.colorScheme
    Row(Modifier.fillMaxWidth().padding(12.dp).selectableGroup(), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
        for ((value, label, height) in listOf(Triple("s", "Small", 24.dp), Triple("m", "Medium", 32.dp), Triple("l", "Large", 40.dp))) {
            val isSelected = size == value
            val color = if (isSelected) scheme.onPrimaryContainer else scheme.onSurfaceVariant
            Column(
                Modifier.weight(1f).clip(RoundedCornerShape(14.dp))
                    .background(if (isSelected) scheme.primaryContainer else Color.Transparent)
                    .selectable(isSelected, role = Role.RadioButton) { onSelect(value) }
                    .padding(vertical = 12.dp),
                horizontalAlignment = Alignment.CenterHorizontally,
                verticalArrangement = Arrangement.spacedBy(6.dp),
            ) {
                Box(Modifier.height(40.dp), contentAlignment = Alignment.BottomCenter) {
                    Icon(cup, contentDescription = null, Modifier.size(height), tint = color)
                }
                Text(label, style = MaterialTheme.typography.labelLarge, color = color)
            }
        }
    }
}
