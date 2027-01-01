package dev.hypernative.ui

import androidx.annotation.DrawableRes
import androidx.annotation.RawRes
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.graphics.vector.ImageVector
import dev.hypernative.core.Element
import dev.hypernative.core.HyperWords
import dev.hypernative.core.Option
import dev.hypernative.core.HyperApp
import dev.hypernative.core.PickedFile
import dev.hypernative.core.Screen
import dev.hypernative.core.drawn
import dev.hypernative.core.isTappable
import dev.hypernative.core.keyed
import dev.hypernative.core.isDisabled
import dev.hypernative.core.selectsItself
import java.net.URI
import kotlin.time.Duration
import kotlin.time.Duration.Companion.milliseconds

/**
 * The native views the server can name.
 *
 * Starts with the core catalog. [catalog] names yours, such as `coffee/1`, so the server can
 * tell which components this version of the app has.
 */
class Registry(catalog: String? = null, build: Registry.() -> Unit = {}) {
    /** [isCore] is for those that show by themselves that they are disabled. */
    internal class Component(val handlesTaps: Boolean, val isCore: Boolean, val content: @Composable (Node) -> Unit)

    internal val catalogs = listOfNotNull("core/1", catalog)
    internal val components = mutableMapOf<String, Component>()
    internal val inputs = mutableMapOf<String, (Element) -> String>("search" to { "" }, "hidden" to { "" })
    internal val icons = IconSet()
    internal val images = mutableMapOf<String, Int>()
    internal val sounds = mutableMapOf<String, Int>()

    /** Whether the app has a `grid` of its own, which is then no list. */
    internal var hasOwnGrid = false
        private set

    private var isCore = true

    init {
        registerCore()
        hasOwnGrid = false
        isCore = false
        build()
    }

    /**
     * Draws a tag with a composable of yours.
     *
     * If the server gives the element something to do, the whole of it becomes clickable.
     * Pass [handlesTaps] to call [Node.perform] yourself instead.
     */
    fun component(tag: String, handlesTaps: Boolean = false, content: @Composable (Node) -> Unit) {
        components[tag] = Component(handlesTaps, isCore, content)
        if (tag == "grid") hasOwnGrid = true
    }

    /** Draws a tag that has a value, sent with the form it is in. Use [Node.value]. */
    fun input(tag: String, default: (Element) -> String = { "" }, content: @Composable (Node) -> Unit) {
        inputs[tag] = default
        component(tag, handlesTaps = true, content)
    }

    fun icon(name: String, image: ImageVector) {
        icons[name] = image
    }

    /** Names a picture that is built into the app, such as `R.drawable.logo`. */
    fun image(name: String, @DrawableRes id: Int) {
        images[name] = id
    }

    /** A sound the server can name, such as `R.raw.paid`. */
    fun sound(name: String, @RawRes resource: Int) {
        sounds[name] = resource
    }
}

internal class Session(val app: HyperApp, val registry: Registry, val isDebug: Boolean)

internal val LocalSession = staticCompositionLocalOf<Session> { error("Not inside a HyperView") }

/** What the client says by itself. */
internal val words: HyperWords @Composable get() = LocalSession.current.app.words

/** What a component gets: its element, and the one thing it can do. */
class Node internal constructor(
    val element: Element,
    internal val screen: Screen,
    internal val session: Session,
    /** Whether it is a row of a list itself, rather than inside one. */
    val isRow: Boolean = false,
) {
    fun string(name: String): String? = element[name]
    fun int(name: String): Int? = element[name]?.toIntOrNull()
    fun float(name: String): Float? = element[name]?.toFloatOrNull()
    fun bool(name: String): Boolean = element[name] == "true"
    val text: String get() = element.text

    /** Resolves an address against the screen's own. Null unless it is `http` or `https`. */
    fun url(name: String): URI? = element[name]?.let { runCatching { screen.url.resolve(it) }.getOrNull() }
        ?.takeIf { it.scheme?.lowercase() in setOf("http", "https") }

    /** The icon that an attribute names, or a question mark if this version of the app lacks it. */
    fun icon(name: String): ImageVector? = element[name]?.let(::iconNamed)

    /** The same for a name of your own. */
    fun iconNamed(name: String): ImageVector = session.registry.run { icons[name] ?: icons.getValue("question") }

    /** The built-in picture that an attribute names, for `painterResource`. Null if this version of the app lacks it. */
    @DrawableRes
    fun image(name: String): Int? = element[name]?.let { asset ->
        session.registry.images[asset].also {
            if (it == null) session.warn("No picture is registered as \"$asset\", for the $name of <${element.tag}>.")
        }
    }

    /** What the client says by itself, in the app's own words. */
    val words: HyperWords get() = session.app.words

    /** Whether this element's request is running. */
    val isBusy: Boolean get() = element.uid in screen.busy

    /** Whether the server has turned this element off. It then looks so, and does nothing, without any code. */
    val isDisabled: Boolean get() = element.isDisabled

    /** Whether this element is chosen, also if only the user has said so and the server has yet to answer. */
    val isSelected: Boolean get() = screen.guesses.isSelected(element)

    /** Whether it says so either way. */
    internal val isSelectable: Boolean get() = element["selected"] != null || element.selectsItself

    /** Runs what the server gave this element to do. */
    fun perform() {
        session.app.tap(element, screen)
    }

    /** Whether a tap on it does something. */
    val isTappable: Boolean get() = element.isTappable

    /**
     * The elements with a tag inside this one, also in a `slot`, for a component that draws them itself, such
     * as the pins of a map. Each can do what the server gave it.
     */
    fun nodes(tag: String): List<Node> = element.children.drawn().filter { it.tag == tag }.map { Node(it, screen, session) }

    /** The native views for the elements inside this one. */
    @Composable
    fun Children() = CompositionLocalProvider(LocalIsRow provides false) { Elements(element.children, screen) }

    /**
     * The same one by one, for a lazy layout of your own, which then draws only those in view:
     *
     * `LazyRow { items(node.children, key = { it.key }) { it.Content() } }`
     */
    val children: List<Child> get() = element.children.keyed().map { (key, element) -> Child(key, element, screen) }

    /** An input's value, as the server will get it. */
    var value: String
        get() = session.app.value(element, screen)
        set(value) = session.app.enter(value, element, screen)

    /** The file the user chose, in a component that takes the place of `file-field`. Its [value] is the name. */
    val file: PickedFile? get() = screen.files[element.uid]

    /** Chooses another file, unless it is larger than `max-size`, or none. An image is made to fit `max-pixels` first. */
    fun pick(file: PickedFile?) = session.app.pick(file, element, screen)

    /** How much of the file has been sent, from 0 to 1. Null while it is not being sent. */
    val progress: Float? get() = screen.progress[element.uid]

    internal fun choose(option: Option) = session.app.choose(option, element, screen)

    /** Sets the value, and waits [delay] for another one before it saves itself. */
    fun enter(value: String, delay: Duration = Duration.ZERO) = session.app.enter(value, element, screen, delay)

    companion object {
        /** How long `text-field` waits for the next key. */
        val typingDelay: Duration = 300.milliseconds
    }
}
