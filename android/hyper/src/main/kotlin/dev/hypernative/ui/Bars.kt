package dev.hypernative.ui

import android.app.Activity
import android.content.Context
import android.content.ContextWrapper
import androidx.compose.material3.ButtonColors
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.NavigationBarItemColors
import androidx.compose.material3.NavigationBarItemDefaults
import androidx.compose.material3.NavigationRailItemColors
import androidx.compose.material3.NavigationRailItemDefaults
import androidx.compose.material3.TopAppBarColors
import androidx.compose.material3.TopAppBarDefaults
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalView
import androidx.core.view.WindowCompat

// The colors of the bars, from a `HyperTheme`.

@OptIn(ExperimentalMaterial3Api::class)
@Composable
internal fun topBarColors(): TopAppBarColors {
    val theme = LocalHyperTheme.current
    val content = theme.barContent ?: Color.Unspecified
    return TopAppBarDefaults.topAppBarColors(
        containerColor = theme.bar ?: Color.Transparent, scrolledContainerColor = theme.bar ?: Color.Unspecified,
        navigationIconContentColor = content, titleContentColor = content, actionIconContentColor = content,
    )
}

@Composable
internal fun barButtonColors(): ButtonColors {
    val content = LocalHyperTheme.current.barContent ?: return ButtonDefaults.textButtonColors()
    return ButtonDefaults.textButtonColors(contentColor = content, disabledContentColor = content.copy(alpha = 0.5f))
}

@Composable
internal fun tabColors(): NavigationBarItemColors {
    val content = LocalHyperTheme.current.barContent ?: return NavigationBarItemDefaults.colors()
    return NavigationBarItemDefaults.colors(
        selectedIconColor = content.readable, selectedTextColor = content, indicatorColor = content,
        unselectedIconColor = content, unselectedTextColor = content,
    )
}

/** The same for the tabs at the side of a large window. */
@Composable
internal fun railColors(): NavigationRailItemColors {
    val content = LocalHyperTheme.current.barContent ?: return NavigationRailItemDefaults.colors()
    return NavigationRailItemDefaults.colors(
        selectedIconColor = content.readable, selectedTextColor = content, indicatorColor = content,
        unselectedIconColor = content, unselectedTextColor = content,
    )
}

/** Draws anything but a plain button in the colors of the bar that it is on. */
@Composable
internal fun OnBar(content: @Composable () -> Unit) {
    val theme = LocalHyperTheme.current
    val color = theme.barContent ?: return content()
    val scheme = MaterialTheme.colorScheme
    val bar = theme.bar ?: scheme.surface
    MaterialTheme(
        scheme.copy(
            primary = color, onPrimary = color.readable, secondaryContainer = color, onSecondaryContainer = color.readable,
            onSurface = color, onSurfaceVariant = color, surface = bar, surfaceContainerLowest = bar, surfaceContainerLow = bar,
            surfaceContainer = bar, surfaceContainerHigh = bar, surfaceContainerHighest = bar,
        ),
        content = content,
    )
}

/** Makes the status bar one that can be read on [bar], for as long as there is one. */
@Composable
internal fun StatusBar(bar: Color?) {
    val view = LocalView.current
    val window = LocalContext.current.activity?.window ?: return
    DisposableEffect(window, view, bar) {
        val bars = WindowCompat.getInsetsController(window, view)
        val wasLight = bars.isAppearanceLightStatusBars
        if (bar != null) bars.isAppearanceLightStatusBars = bar.readable == Color.Black
        onDispose { if (bar != null) bars.isAppearanceLightStatusBars = wasLight }
    }
}

private val Context.activity: Activity? get() = this as? Activity ?: (this as? ContextWrapper)?.baseContext?.activity
