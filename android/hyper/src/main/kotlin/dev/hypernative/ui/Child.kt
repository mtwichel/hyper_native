package dev.hypernative.ui

import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import dev.hypernative.core.Element
import dev.hypernative.core.Screen
import dev.hypernative.core.keyed

/** An element inside another one, for a component that draws them one by one. See [Node.children]. */
class Child internal constructor(
    /** Different from its siblings', and the same after a swap that keeps the element. */
    val key: String,
    val element: Element,
    private val screen: Screen,
) {
    /** Its native view. */
    @Composable
    fun Content() = CompositionLocalProvider(LocalIsRow provides false) { ElementView(element, screen) }
}
