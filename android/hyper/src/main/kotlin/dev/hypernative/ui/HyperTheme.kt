package dev.hypernative.ui

import androidx.compose.material3.ButtonDefaults
import androidx.compose.runtime.Composable
import androidx.compose.runtime.Immutable
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.graphics.Shape

/**
 * What a `MaterialTheme` has no place for. Whatever is left out looks as Material has it.
 *
 * [buttonShape] is that of buttons that are filled or have an outline.
 */
@Immutable
data class HyperTheme(val buttonShape: Shape? = null)

internal val LocalHyperTheme = staticCompositionLocalOf { HyperTheme() }

internal val buttonShape: Shape @Composable get() = LocalHyperTheme.current.buttonShape ?: ButtonDefaults.shape
