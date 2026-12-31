package dev.hypernative.ui

import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.WindowInsetsSides
import androidx.compose.foundation.layout.consumeWindowInsets
import androidx.compose.foundation.layout.navigationBars
import androidx.compose.foundation.layout.only
import androidx.compose.foundation.layout.union
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Badge
import androidx.compose.material3.BadgedBox
import androidx.compose.material3.Icon
import androidx.compose.material3.NavigationBar
import androidx.compose.material3.NavigationBarItem
import androidx.compose.material3.NavigationRail
import androidx.compose.material3.NavigationRailDefaults
import androidx.compose.material3.NavigationRailItem
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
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

/** Whether the tabs fit at the side, by Material's own limits. A phone on its side is wide enough, but not high enough. */
internal fun hasRail(width: Dp, height: Dp) = width >= 600.dp && height >= 480.dp

/**
 * The tabs with [content] beside them: a rail at the side of a large window, or else a bar at the bottom.
 *
 * The content has the same place in both, so it keeps its state when the window is resized.
 */
@Composable
internal fun TabShell(tabs: List<AppTab>, selected: AppTab, choose: (AppTab) -> Unit, content: @Composable () -> Unit) {
    val window = LocalWindowInfo.current.containerSize
    val isLarge = with(LocalDensity.current) { hasRail(window.width.toDp(), window.height.toDp()) }
    val side = if (isLarge) NavigationRailDefaults.windowInsets.only(WindowInsetsSides.Start) else WindowInsets(0)

    Row {
        if (isLarge) {
            NavigationRail {
                Column(Modifier.verticalScroll(rememberScrollState())) {
                    for (tab in tabs) {
                        NavigationRailItem(
                            selected = tab === selected, onClick = { choose(tab) },
                            icon = { TabIcon(tab) }, label = { Text(tab.element["title"].orEmpty()) },
                        )
                    }
                }
            }
        }
        Column(Modifier.weight(1f).consumeWindowInsets(side)) {
            var below by remember { mutableIntStateOf(0) }
            // What is at the bottom of the window takes the place of its insets, and of a part of the keyboard's.
            val bottom = if (isLarge) WindowInsets(0) else WindowInsets.navigationBars.union(WindowInsets(bottom = below))
            Box(Modifier.weight(1f).consumeWindowInsets(bottom)) { content() }
            if (!isLarge) {
                NavigationBar(Modifier.onSizeChanged { below = it.height }) {
                    for (tab in tabs) {
                        NavigationBarItem(
                            selected = tab === selected, onClick = { choose(tab) },
                            icon = { TabIcon(tab) }, label = { Text(tab.element["title"].orEmpty()) },
                        )
                    }
                }
            }
        }
    }
}

@Composable
private fun TabIcon(tab: AppTab) {
    val icons = LocalSession.current.registry.icons
    BadgedBox(badge = { tab.element["badge"]?.let { Badge { Text(it) } } }) {
        Icon(icons[tab.element["icon"]] ?: icons.getValue("question"), contentDescription = null)
    }
}
