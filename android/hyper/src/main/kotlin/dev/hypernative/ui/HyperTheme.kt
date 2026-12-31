package dev.hypernative.ui

import androidx.compose.material3.ButtonDefaults
import androidx.compose.runtime.Composable
import androidx.compose.runtime.Immutable
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Shape
import dev.hypernative.core.ServerTheme

/**
 * What a `MaterialTheme` has no place for. Whatever is left out looks as Material has it.
 *
 * [buttonShape] is that of buttons that are filled or have an outline.
 *
 * [bar] is behind the title and buttons at the top of a screen, and behind the tabs. [onBar] is for what is on
 * it. Without one that is black or white, whichever is easier to read. The server can replace both.
 */
@Immutable
data class HyperTheme(val buttonShape: Shape? = null, val bar: Color? = null, val onBar: Color? = null) {
    /** What is on a bar, or null if Material decides that. */
    internal val barContent get() = onBar ?: bar?.readable

    /** The app's own [onBar] goes with its own [bar]. */
    internal fun merge(theme: ServerTheme, isDark: Boolean): HyperTheme {
        val bar = theme.pick("bar", isDark)
        val onBar = theme.pick("on-bar", isDark)
        return copy(bar = bar ?: this.bar, onBar = onBar ?: this.onBar.takeIf { bar == null })
    }
}

internal val LocalHyperTheme = staticCompositionLocalOf { HyperTheme() }

internal val buttonShape: Shape @Composable get() = LocalHyperTheme.current.buttonShape ?: ButtonDefaults.shape
