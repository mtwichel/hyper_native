package dev.hypernative.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.compositionLocalOf
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.luminance
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import dev.hypernative.core.Corner
import dev.hypernative.core.badges
import dev.hypernative.core.progressBar
import dev.hypernative.core.progressValue

/** Whether a component is on top of a picture, and so must be readable on any color. */
private val LocalIsOnPicture = compositionLocalOf { false }

private val barHeight = 4.dp

/** The badges on an `image`. They are part of it: it has the taps, and TalkBack reads them with it. */
@Composable
internal fun CornerBadges(node: Node, modifier: Modifier) = OnPicture(modifier) {
    for (corner in Corner.entries) {
        val badges = node.element.badges(corner)
        if (badges.isEmpty()) continue
        val alignment = when (corner) {
            Corner.TopLeading -> Alignment.TopStart
            Corner.TopTrailing -> Alignment.TopEnd
            Corner.BottomLeading -> Alignment.BottomStart
            Corner.BottomTrailing -> Alignment.BottomEnd
        }
        val bar = if (node.element.progressBar == null) 0.dp else barHeight
        Row(Modifier.align(alignment).padding(8.dp).padding(bottom = bar), Arrangement.spacedBy(4.dp)) {
            Elements(badges, node.screen)
        }
    }
}

@Composable
internal fun PictureProgress(node: Node, modifier: Modifier) {
    val bar = node.element.progressBar ?: return
    OnPicture(modifier) { Elements(listOf(bar), node.screen) }
}

@Composable
private fun OnPicture(modifier: Modifier, content: @Composable BoxScope.() -> Unit) =
    CompositionLocalProvider(LocalIsOnPicture provides true, LocalIsRow provides false) {
        Box(modifier.clearAndSetSemantics {}, content = content)
    }

@Composable
internal fun BadgeView(node: Node) {
    val scheme = MaterialTheme.colorScheme
    val (text, ground) = if (LocalIsOnPicture.current) {
        node.tone()?.let { it.contrast() to it } ?: (Color.White to Color.Black.copy(alpha = 0.72f))
    } else {
        val color = node.tone() ?: scheme.onSurfaceVariant
        color to color.copy(alpha = 0.15f)
    }
    Text(
        node.text,
        Modifier.background(ground, CircleShape).padding(horizontal = 8.dp, vertical = 3.dp),
        color = text, style = MaterialTheme.typography.labelMedium,
        maxLines = if (LocalIsOnPicture.current) 1 else Int.MAX_VALUE, overflow = TextOverflow.Ellipsis,
    )
}

@Composable
internal fun ProgressComponent(node: Node) {
    val value = node.element.progressValue
    when {
        value == null -> CircularProgressIndicator()
        !LocalIsOnPicture.current -> LinearProgressIndicator({ value }, Modifier.fillMaxWidth())
        else -> {
            val color = MaterialTheme.colorScheme.primary
            Box(Modifier.fillMaxWidth().height(barHeight).background(color.contrast())) {
                Box(Modifier.fillMaxWidth(value).fillMaxHeight().background(color))
            }
        }
    }
}

/** Black or white, whichever can be read on this color. The contrast is always over 4.5 to 1. */
internal fun Color.contrast(): Color = if (luminance() > 0.179f) Color.Black else Color.White
