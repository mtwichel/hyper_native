package dev.hypernative.core

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import java.net.URI
import java.util.concurrent.atomic.AtomicInteger
import kotlinx.coroutines.Deferred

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

    /**
     * Where the content came from. [groups] are the cache groups the server put it in. [isCopy] is
     * for one that the server has not confirmed.
     */
    data class Origin(
        val groups: Set<String> = emptySet(),
        val madeAt: Long = 0,
        val etag: String? = null,
        val isCopy: Boolean = false,
        /** Of the answer, unless it is a copy. */
        val status: Int? = null,
    )
    var origin = Origin()

    /** Whether the content is still just as the server sent it. */
    var isUntouched = true
    var isStale = false

    /** When the content was made, if the server can't be reached for anything newer. */
    var outdatedSince by mutableStateOf<Long?>(null)

    /** What the user entered, by the input's `uid`. */
    val drafts = mutableStateMapOf<Int, String>()

    /** The files the user chose, by the input's `uid`. Its draft is the file's name. */
    val files = mutableStateMapOf<Int, PickedFile>()

    /** Images that are being made smaller, by field key. False once one turns out to be too large. */
    val shrinking = mutableMapOf<String, Deferred<Boolean>>()

    /** How much of them has been sent, from 0 to 1, by the input's `uid`. */
    val progress = mutableStateMapOf<Int, Float>()

    /** Input from before the app was restored, by field key, until the inputs arrive. */
    var restoredInput: Map<String, String> = emptyMap()

    /** What the inputs held when the screen loaded, by field key. */
    var loadedInput: Map<String, String> = emptyMap()

    /** Inputs that the user has changed since the form was last saved, by field key. */
    var edited by mutableStateOf<Set<String>>(emptySet())

    /** Which sections the user has opened and closed. */
    val sections = OpenSections()

    /** What a form held when it was last sent with success since the screen loaded, by field key. */
    var savedInput by mutableStateOf<Map<String, String>>(emptyMap())

    /** What to do once the user agrees to lose that, and the `uid` of the button that says so. */
    var leaving: Pair<Int, () -> Unit>? = null

    /** Controls with a request running, by `uid`. */
    val busy = mutableStateListOf<Int>()

    /** What controls with `select` show until they are answered. */
    val guesses = Guesses()

    /** Elements whose `appear` has already fired, by `uid`. */
    val appeared = mutableSetOf<Int>()

    /** Elements that do something when their time is up, by `uid`. */
    val timers = ScreenTimers()
    var latestLoad = 0

    /** Whether it was opened by its address, and so may stand in for a sheet. */
    var isLinked = false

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

/** [url] is where the server said it starts. */
internal class AppTab(val id: String, val url: URI, element: Element, val layer: Layer) {
    var element by mutableStateOf(element)
}
