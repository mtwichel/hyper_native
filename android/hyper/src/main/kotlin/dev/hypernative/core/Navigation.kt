package dev.hypernative.core

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import java.net.URI
import java.util.concurrent.atomic.AtomicInteger

/** One live screen: what the server sent, and what the user has done to it since. */
internal class Screen(url: URI, loadingTitle: String? = null, savedKey: Int? = null) {
    sealed interface Phase {
        data object Idle : Phase
        data object Loading : Phase
        data object Loaded : Phase
        data class Failed(val message: String) : Phase
    }

    /** The same after the app is restored, since Compose keeps scroll positions under it. */
    val key = savedKey?.also { saved -> lastKey.updateAndGet { maxOf(it, saved) } } ?: lastKey.incrementAndGet()

    /** The last URL in the chain, when the server redirected. */
    var url by mutableStateOf(url)
    var phase by mutableStateOf<Phase>(Phase.Idle)
    var content by mutableStateOf<Element?>(null)

    /** Shown until the server's own title arrives. */
    var loadingTitle by mutableStateOf(loadingTitle)
    var isRefreshing by mutableStateOf(false)

    /** The cache groups the server put this screen in. */
    var groups: Set<String> = emptySet()
    var isStale = false

    /** What the user entered, by the input's `uid`. */
    val drafts = mutableStateMapOf<Int, String>()

    /** Input from before the app was restored, by field key, until the inputs arrive. */
    var restoredInput: Map<String, String> = emptyMap()

    /** What the inputs held when the screen loaded, by field key. */
    var loadedInput: Map<String, String> = emptyMap()

    /** Controls with a request running, by `uid`. */
    val busy = mutableStateListOf<Int>()

    /** Elements whose `appear` has already fired, by `uid`. */
    val appeared = mutableSetOf<Int>()
    var latestLoad = 0

    /** A control waiting for the user to answer its `confirm` question. */
    var confirming by mutableStateOf<Element?>(null)
    var errorMessage by mutableStateOf<String?>(null)

    val title: String get() = content?.get("title") ?: loadingTitle.orEmpty()

    private companion object {
        val lastKey = AtomicInteger()
    }
}

/** A navigation stack, and the sheet on top of it, which is another layer. */
internal class Layer(val root: Screen, val style: Style = Style.Base, val parent: Layer? = null) {
    enum class Style { Base, Sheet, Cover }

    var path by mutableStateOf<List<Screen>>(emptyList())
    var presented by mutableStateOf<Layer?>(null)

    val screens get() = listOf(root) + path
    val top: Layer get() = presented?.top ?: this
    val visibleScreen get() = path.lastOrNull() ?: root

    /** This layer and every sheet above it. */
    val stack: List<Layer> get() = listOf(this) + presented?.stack.orEmpty()
}

internal class AppTab(val id: String, element: Element, val layer: Layer) {
    var element by mutableStateOf(element)
}
