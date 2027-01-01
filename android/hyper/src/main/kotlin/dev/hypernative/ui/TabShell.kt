package dev.hypernative.ui

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.WindowInsetsSides
import androidx.compose.foundation.layout.consumeWindowInsets
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.navigationBars
import androidx.compose.foundation.layout.only
import androidx.compose.foundation.layout.safeDrawing
import androidx.compose.foundation.layout.union
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Badge
import androidx.compose.material3.BadgedBox
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.NavigationBar
import androidx.compose.material3.NavigationBarDefaults
import androidx.compose.material3.NavigationBarItem
import androidx.compose.material3.NavigationRail
import androidx.compose.material3.NavigationRailDefaults
import androidx.compose.material3.NavigationRailItem
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalWindowInfo
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import dev.hypernative.core.AppTab
import dev.hypernative.core.HyperApp
import dev.hypernative.core.Screen
import dev.hypernative.core.drawn

/** Whether the tabs fit at the side, by Material's own limits. A phone on its side is wide enough, but not high enough. */
internal fun hasRail(width: Dp, height: Dp) = width >= 600.dp && height >= 480.dp

/**
 * The tabs with [content] beside them: a rail at the side of a large window, or else a bar at the bottom. The app's
 * accessory is under the content.
 *
 * The content has the same place in both, so it keeps its state when the window is resized.
 */
@Composable
internal fun TabShell(app: HyperApp, selected: AppTab? = null, choose: (AppTab) -> Unit = {}, content: @Composable () -> Unit) {
    val tabs = app.tabs
    val window = LocalWindowInfo.current.containerSize
    val isLarge = with(LocalDensity.current) { hasRail(window.width.toDp(), window.height.toDp()) }
    val hasRail = isLarge && tabs.isNotEmpty()
    val hasBar = !isLarge && tabs.isNotEmpty()

    Row {
        if (hasRail) {
            NavigationRail(containerColor = LocalHyperTheme.current.bar ?: NavigationRailDefaults.ContainerColor) {
                Column(Modifier.verticalScroll(rememberScrollState()), Arrangement.spacedBy(4.dp)) {
                    for (tab in tabs) {
                        NavigationRailItem(
                            selected = tab === selected, onClick = { choose(tab) },
                            icon = { TabIcon(tab) }, label = { Text(tab.element["title"].orEmpty()) }, colors = railColors(),
                        )
                    }
                }
            }
        }
        val side = if (hasRail) NavigationRailDefaults.windowInsets.only(WindowInsetsSides.Start) else WindowInsets(0)
        Column(Modifier.weight(1f).consumeWindowInsets(side)) {
            var below by remember { mutableIntStateOf(0) }
            // What is at the bottom of the window takes the place of its insets, and of a part of the keyboard's.
            val taken = WindowInsets(bottom = below)
            val bottom = if (hasBar) WindowInsets.navigationBars.union(taken) else taken
            Box(Modifier.weight(1f).consumeWindowInsets(bottom)) { content() }
            Column(Modifier.onSizeChanged { below = it.height }) {
                app.accessory?.let { key(it.key) { Accessory(it, isLast = !hasBar) } }
                if (hasBar) {
                    NavigationBar(containerColor = LocalHyperTheme.current.bar ?: NavigationBarDefaults.containerColor) {
                        for (tab in tabs) {
                            NavigationBarItem(
                                selected = tab === selected, onClick = { choose(tab) },
                                icon = { TabIcon(tab) }, label = { Text(tab.element["title"].orEmpty()) }, colors = tabColors(),
                            )
                        }
                    }
                }
            }
        }
    }
}

/** What stays while the user moves around. [isLast] if there is nothing between it and the edge of the window. */
@Composable
private fun Accessory(screen: Screen, isLast: Boolean) {
    val elements = screen.content?.children.orEmpty()
    if (elements.drawn().isEmpty()) return
    val sides = WindowInsetsSides.Horizontal
    val insets = WindowInsets.safeDrawing.only(sides).union(if (isLast) WindowInsets.navigationBars else WindowInsets(0))
    Surface(Modifier.fillMaxWidth(), color = MaterialTheme.colorScheme.surfaceContainer) {
        Column(Modifier.windowInsetsPadding(insets)) { Elements(elements, screen) }
    }
}

@Composable
private fun TabIcon(tab: AppTab) {
    val icons = LocalSession.current.registry.icons
    BadgedBox(badge = { tab.element["badge"]?.let { Badge { Text(it) } } }) {
        Icon(icons[tab.element["icon"]] ?: icons.getValue("question"), contentDescription = null)
    }
}
