package dev.hypernative.ui

import androidx.compose.material3.ColorScheme
import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.remember
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.compositeOver
import androidx.compose.ui.graphics.luminance
import dev.hypernative.core.ServerTheme

/** The server's colors for tones that a [ColorScheme] has no place for. */
internal class ServerTones(val success: Color? = null, val warning: Color? = null)

internal val LocalServerTones = staticCompositionLocalOf { ServerTones() }

/** Puts the server's colors in place of those of the `MaterialTheme` around it, and of [hyper]. */
@Composable
internal fun ServerColors(theme: ServerTheme, hyper: HyperTheme, content: @Composable () -> Unit) {
    val own = MaterialTheme.colorScheme
    val tones = remember(theme, own) { ServerTones(own.pick(theme, "success"), own.pick(theme, "warning")) }
    val bars = remember(theme, own, hyper) { hyper.merge(theme, own.isDark) }
    CompositionLocalProvider(LocalServerTones provides tones, LocalHyperTheme provides bars) {
        MaterialTheme(remember(theme, own) { own.merge(theme) }, content = content)
    }
}

internal val ColorScheme.isDark get() = surface.luminance() < 0.5f

internal fun ServerTheme.pick(name: String, isDark: Boolean) = colors[name]?.let { Color(if (isDark) it.dark else it.light) }

private fun ColorScheme.pick(theme: ServerTheme, name: String) = theme.pick(name, isDark)

/** Black or white, whichever is easier to read on this. */
internal val Color.readable get() = if (luminance() > 0.179f) Color.Black else Color.White

/** The accent and danger bring the colors that Material pairs with them, or the old ones would show next to them. */
internal fun ColorScheme.merge(theme: ServerTheme): ColorScheme {
    val accent = pick(theme, "accent")
    val danger = pick(theme, "danger")
    val row = pick(theme, "row")
    val accentFill = accent?.copy(alpha = 0.2f)?.compositeOver(surface)
    val dangerFill = danger?.copy(alpha = 0.2f)?.compositeOver(surface)
    return copy(
        primary = accent ?: primary,
        onPrimary = accent?.readable ?: onPrimary,
        primaryContainer = accentFill ?: primaryContainer,
        onPrimaryContainer = accentFill?.readable ?: onPrimaryContainer,
        // Such as the label of the selected tab.
        secondary = accent ?: secondary,
        onSecondary = accent?.readable ?: onSecondary,
        secondaryContainer = accentFill ?: secondaryContainer,
        onSecondaryContainer = accentFill?.readable ?: onSecondaryContainer,
        surfaceTint = accent ?: surfaceTint,
        surfaceContainerLow = pick(theme, "background") ?: surfaceContainerLow,
        // See `rowColor`.
        surfaceContainerLowest = row?.takeUnless { isDark } ?: surfaceContainerLowest,
        surfaceContainerHigh = row?.takeIf { isDark } ?: surfaceContainerHigh,
        onSurfaceVariant = pick(theme, "secondary") ?: onSurfaceVariant,
        error = danger ?: error,
        onError = danger?.readable ?: onError,
        errorContainer = dangerFill ?: errorContainer,
        onErrorContainer = dangerFill?.readable ?: onErrorContainer,
    )
}
