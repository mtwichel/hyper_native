package dev.hypernative.ui

import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.graphics.vector.ImageVector
import dev.hypernative.core.Element
import dev.hypernative.core.HyperApp
import dev.hypernative.core.Screen
import kotlin.time.Duration

/**
 * The native views the server can name.
 *
 * Starts with the core catalog. [catalog] names yours, such as `coffee/1`, so the server can
 * tell which components this version of the app has.
 */
class Registry(catalog: String? = null, build: Registry.() -> Unit = {}) {
    internal class Component(val handlesTaps: Boolean, val content: @Composable (Node) -> Unit)

    internal val catalogs = listOfNotNull("core/1", catalog)
    internal val components = mutableMapOf<String, Component>()
    internal val inputs = mutableMapOf<String, (Element) -> String>("search" to { "" })
    internal val icons = coreIcons.toMutableMap()

    init {
        registerCore()
        build()
    }

    /**
     * Draws a tag with a composable of yours.
     *
     * If the server gives the element something to do, the whole of it becomes clickable.
     * Pass [handlesTaps] to call [Node.perform] yourself instead.
     */
    fun component(tag: String, handlesTaps: Boolean = false, content: @Composable (Node) -> Unit) {
        components[tag] = Component(handlesTaps, content)
    }

    /** Draws a tag that has a value, sent with the form it is in. Use [Node.value]. */
    fun input(tag: String, default: (Element) -> String = { "" }, content: @Composable (Node) -> Unit) {
        inputs[tag] = default
        component(tag, handlesTaps = true, content)
    }

    fun icon(name: String, image: ImageVector) {
        icons[name] = image
    }
}

internal class Session(val app: HyperApp, val registry: Registry, val isDebug: Boolean)

internal val LocalSession = staticCompositionLocalOf<Session> { error("Not inside a HyperView") }

/** What a component gets: its element, and the one thing it can do. */
class Node internal constructor(val element: Element, internal val screen: Screen, internal val session: Session) {
    fun string(name: String): String? = element[name]
    fun int(name: String): Int? = element[name]?.toIntOrNull()
    fun float(name: String): Float? = element[name]?.toFloatOrNull()
    fun bool(name: String): Boolean = element[name] == "true"
    val text: String get() = element.text

    /** Whether this element's request is running. */
    val isBusy: Boolean get() = element.uid in screen.busy

    /** Runs what the server gave this element to do. */
    fun perform() {
        session.app.tap(element, screen)
    }

    /** The native views for the elements inside this one. */
    @Composable
    fun Children() = CompositionLocalProvider(LocalIsRow provides false) { Elements(element.children, screen) }

    /** An input's value, as the server will get it. */
    var value: String
        get() = session.app.value(element, screen)
        set(value) = session.app.enter(value, element, screen)

    internal fun fillIn(value: String) = session.app.fillIn(value, element, screen)

    internal fun enter(value: String, delay: Duration) = session.app.enter(value, element, screen, delay)

    internal fun icon(attribute: String): ImageVector? =
        element[attribute]?.let { session.registry.icons[it] ?: session.registry.icons["question"] }
}
