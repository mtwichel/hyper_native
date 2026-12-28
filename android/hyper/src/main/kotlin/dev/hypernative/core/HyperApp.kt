package dev.hypernative.core

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import java.io.IOException
import java.net.URI
import java.net.URISyntaxException
import kotlin.time.Duration
import kotlin.time.Duration.Companion.minutes
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

private const val MIME_TYPE = "application/vnd.hyper+xml"

/**
 * The whole app: its shell, every live screen, and the rules in docs/protocol.md for what a
 * response does to them. Everything here runs on one thread, [scope]'s.
 *
 * [inputs] maps each input's tag to the value it has when the server gave none. [saved] is
 * what [save] returned before the system ended the app. [token] is `HyperView`'s.
 */
internal class HyperApp(
    private val home: URI,
    private val transport: Transport,
    private val inputs: Map<String, (Element) -> String>,
    catalogs: List<String>,
    private val scope: CoroutineScope,
    private val isDebug: Boolean = false,
    private val log: (String) -> Unit = {},
    private val openExternally: (URI) -> Unit = {},
    private var saved: String? = null,
    var token: (suspend (isRejected: Boolean) -> String?)? = null,
) {
    var tabs by mutableStateOf<List<AppTab>>(emptyList())
        private set

    /** Set instead of [tabs] by an app that has none. */
    var single by mutableStateOf<Layer?>(null)
        private set
    var shellError by mutableStateOf<String?>(null)
        private set
    var selectedTab by mutableStateOf("")
        private set

    private val catalogs = catalogs.joinToString(", ")
    private val changes = mutableMapOf<Int, Job>()

    /** How many changes the server has reported, and the latest one of each cache group. */
    private var changeCount = 0
    private val changedGroups = mutableMapOf<String, Int>()

    /** The change that made everything out of date. */
    private var expiry = 0

    // What is live

    private val baseLayers get() = single?.let(::listOf) ?: tabs.map { it.layer }
    private val baseLayer get() = single ?: tabs.find { it.id == selectedTab }?.layer
    private val liveScreens get() = baseLayers.flatMap { it.stack }.flatMap { it.screens }
    val visibleScreen get() = baseLayer?.top?.visibleScreen

    /** Null once the screen has been closed. */
    private fun layerOf(screen: Screen) = baseLayers.flatMap { it.stack }.find { screen in it.screens }

    // Loading

    suspend fun start() {
        shellError = null
        try {
            val response = send("GET", home, kind = "app")
            val root = document(response)
            if (root.tag != "app") throw ProtocolException("$home did not answer with an <app>.")
            // With an error, it is not the app that was saved, but a way to sign in.
            show(shell = root, base = response.url, saved = saved?.takeIf { response.status < 400 }?.let(::readSaved))
            saved = null
            settle()
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            shellError = describe(e)
        }
    }

    /** Whether the first screen of a new shell is loading. That may not answer with yet another shell. */
    private var isReplaced = false

    private suspend fun replace(shell: Element, response: Response) {
        show(shell, base = response.url)
        isReplaced = true
        try {
            settle()
        } finally {
            isReplaced = false
        }
    }

    private fun show(shell: Element, base: URI, saved: Element? = null) {
        fun layer(url: URI, tab: String?, title: String? = null): Layer {
            val old = saved?.children?.find { it["tab"] == tab }
            // The shell knows best where a tab starts.
            val root = old?.children?.firstOrNull()?.let { restoreScreen(it, url) } ?: Screen(url, title)
            return Layer(root).also { if (old != null) restore(it, old) }
        }
        single = shell["href"]?.let { resolve(it, base) }?.let { layer(it, tab = null) }
        tabs = shell.children.filter { it.tag == "tab" }.mapNotNull { element ->
            val id = element.id
            val url = element["href"]?.let { resolve(it, base) }
            if (id == null || url == null) {
                log("A <tab> needs an id and an href on this server.")
                null
            } else {
                AppTab(id, element, layer(url, tab = id, title = element["title"]))
            }
        }
        selectedTab = (tabs.find { it.id == saved?.get("tab") } ?: tabs.firstOrNull())?.id.orEmpty()
    }

    // Saving

    /** Where the user is and what they have entered, to pass to a new [HyperApp] later. */
    fun save(): String? {
        // Not restored yet, such as when the server could not be reached.
        if (baseLayers.isEmpty()) return saved
        val layers = single?.let { listOf(it.saved(tab = null, ::unsent)) } ?: tabs.map { it.layer.saved(it.id, ::unsent) }
        return element("saved", mapOf("tab" to selectedTab), layers).toXml()
    }

    /** Input the server does not have. Passwords are never saved. */
    private fun unsent(screen: Screen): Map<String, String> {
        val content = screen.content ?: return screen.restoredInput
        return fields(content).filter { field ->
            val isSent = (field.element.request ?: ("GET" to "")).first != "GET"
            !isSent && field.element["kind"] != "password" && value(field.element, screen) != screen.loadedInput[field.key]
        }.associate { it.key to value(it.element, screen) }
    }

    private fun readSaved(xml: String): Element? = try {
        Element.parse(xml.toByteArray())
    } catch (e: ProtocolException) {
        log("Could not restore: ${e.message}")
        null
    }

    private fun restore(layer: Layer, saved: Element) {
        layer.path = saved.children.filter { it.tag == "screen" }.drop(1).mapNotNull { restoreScreen(it) }
        val sheet = saved.children.find { it.tag == "layer" } ?: return
        val root = sheet.children.firstOrNull()?.let { restoreScreen(it) } ?: return
        val style = if (sheet["style"] == "cover") Layer.Style.Cover else Layer.Style.Sheet
        layer.presented = Layer(root, style, layer).also { restore(it, sheet) }
    }

    /** Loads when the user sees it, like any other screen. */
    private fun restoreScreen(saved: Element, url: URI? = saved["url"]?.let { resolve(it, home) }): Screen? {
        if (url == null) return null
        return Screen(url, loadingTitle = saved["title"], savedKey = saved["key"]?.toIntOrNull()).also { screen ->
            screen.restoredInput = saved.children.associate { it["key"].orEmpty() to it["value"].orEmpty() }
        }
    }

    /**
     * Loads the visible screen if it never was, or if a change made it out of date. Runs
     * after everything that can reveal a screen.
     */
    private suspend fun settle() {
        val screen = visibleScreen ?: return
        if (screen.phase == Screen.Phase.Idle || screen.isStale) load(screen)
    }

    /**
     * Pass how long the app was in the background. After a while, other people and devices have
     * changed things that no response told this app about.
     */
    fun comeBack(after: Duration): Job? {
        if (after < 1.minutes) return null
        expiry = ++changeCount
        liveScreens.forEach { it.isStale = true }
        return scope.launch { settle() }
    }

    /** Fetches a screen, keeping what it shows and what the user has typed meanwhile. */
    suspend fun load(screen: Screen) {
        val load = ++screen.latestLoad
        val start = changeCount
        val isRefresh = screen.content != null
        if (!isRefresh) screen.phase = Screen.Phase.Loading
        try {
            val response = send("GET", screen.url, kind = "screen")
            if (load != screen.latestLoad) return
            val root = document(response)
            if (root.tag == "app" && !isReplaced) {
                // An older screen may still be loading when the user has already signed in again.
                if (layerOf(screen) != null) replace(root, response)
                return
            }
            if (root.tag != "screen") {
                throw ProtocolException("${screen.url} answered with <${root.tag}>, not a <screen>.")
            }
            if (isRefresh && response.status >= 400) throw IOException("Status ${response.status}")
            show(root, screen, response, start, keepingDrafts = isRefresh)
            screen.loadedInput = fields(root).associate { it.key to initialValue(it.element) }
            // Something changed on the way here.
            if (screen.isStale && screen === visibleScreen) return load(screen)
            // The screen lists everything, but the user is still searching.
            val search = root.first { it.tag == "search" }
            if (search != null && !screen.drafts[search.uid].isNullOrEmpty()) {
                perform(search, screen, replacesEarlier = true)
            }
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            if (load != screen.latestLoad) return
            val message = describe(e)
            if (isRefresh) log(message) else screen.phase = Screen.Phase.Failed(message)
        }
    }

    /** [start] is the [changeCount] when the request was sent. */
    private fun show(root: Element, screen: Screen, response: Response, start: Int, keepingDrafts: Boolean) {
        val old = screen.content
        val drafts = mutableMapOf<Int, String>()
        if (keepingDrafts && old != null) {
            val byKey = fields(old).mapNotNull { field ->
                // An input that saves itself has nothing to keep once the server has answered.
                val isSaved = (field.element.request?.first ?: "GET") != "GET" && field.element.uid !in changes
                screen.drafts[field.element.uid]?.takeUnless { isSaved }?.let { field.key to it }
            }.toMap()
            for (field in fields(root)) byKey[field.key]?.let { drafts[field.element.uid] = it }
        }
        if (old == null) {
            for (field in fields(root)) screen.restoredInput[field.key]?.let { drafts[field.element.uid] = it }
            screen.restoredInput = emptyMap()
        }
        // The new drafts go in first, so an input never shows its old value in between.
        screen.drafts += drafts
        screen.content = root
        screen.drafts.keys.retainAll(drafts.keys)
        screen.groups = response.quotedList("cache-groups")
        screen.isStale = expiry > start || screen.groups.any { (changedGroups[it] ?: 0) > start }
        screen.phase = Screen.Phase.Loaded
    }

    // What the user does

    fun refresh(screen: Screen): Job {
        screen.isRefreshing = true
        return scope.launch {
            try {
                load(screen)
            } finally {
                screen.isRefreshing = false
            }
        }
    }

    /** Runs a control, asking its `confirm` question first. */
    fun tap(element: Element, screen: Screen): Job {
        if (element["confirm"] != null) screen.confirming = element
        return scope.launch { if (element["confirm"] == null) perform(element, screen) }
    }

    fun confirm(element: Element, screen: Screen): Job {
        screen.confirming = null
        return scope.launch { perform(element, screen) }
    }

    /** Stores what the user entered, and runs the input's control if it has one. */
    fun enter(value: String, element: Element, screen: Screen, delay: Duration = Duration.ZERO) {
        if (screen.drafts[element.uid] == value) return
        screen.drafts[element.uid] = value
        if (element.request == null || (element.trigger != null && element.trigger != Trigger.Change)) return
        changes[element.uid]?.cancel()
        changes[element.uid] = scope.launch {
            delay(delay)
            perform(element, screen, replacesEarlier = true)
            changes -= element.uid
        }
    }

    fun appear(element: Element, screen: Screen) {
        if (screen.appeared.add(element.uid)) scope.launch { perform(element, screen) }
    }

    /** One round of `trigger="every 5s"`. */
    fun poll(element: Element, screen: Screen) = scope.launch {
        if (screen === visibleScreen) perform(element, screen)
    }

    // These change at once, since the UI reads the value back straight away. The job ends
    // when the screen they reveal is up to date.

    fun select(tab: String): Job {
        if (tabs.any { it.id == tab }) selectedTab = tab
        return scope.launch { settle() }
    }

    /** For native gestures: swiping back, or the back button. */
    fun setPath(path: List<Screen>, layer: Layer): Job {
        layer.path = path
        return scope.launch { settle() }
    }

    /** For native gestures: swiping a sheet down. */
    fun dismiss(over: Layer): Job {
        over.presented = null
        return scope.launch { settle() }
    }

    // Running a control

    suspend fun perform(element: Element, screen: Screen, replacesEarlier: Boolean = false) {
        element.close?.let {
            close(it, screen)
            settle()
            return
        }

        val control = when (val id = element["submit"]) {
            null -> element
            else -> formFor(id, element, screen) ?: return log("No form to submit: $id")
        }
        val (method, address) = control.request ?: return

        if (control.open == OpenStyle.Browser) {
            absolute(address, screen.url)?.takeIf { it.scheme == "http" || it.scheme == "https" }?.let(openExternally)
            return
        }
        var url = resolve(address, screen.url) ?: return log("Not on this server: $address")

        val values = encodeForm(submitted(control, screen))
        if (method == "GET" && values.isNotEmpty()) {
            url = URI(url.toString().substringBefore('#') + (if (url.rawQuery == null) "?" else "&") + values)
        }

        if (method == "GET" && (control.open != null || control["target"] == null)) {
            // A second tap while the first is still animating.
            if (screen !== visibleScreen) return
            open(url, control.open ?: OpenStyle.Push, screen, element["loading-title"])
            return
        }

        if (!replacesEarlier && element.uid in screen.busy) return
        screen.busy += element.uid
        val start = changeCount
        try {
            val response = send(method, url, kind = "fragment", body = values.takeIf { method != "GET" })
            apply(response, method, start, control, screen)
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            val message = describe(e)
            // A failed poll will try again by itself.
            if (control.trigger !is Trigger.Every) screen.errorMessage = message
        } finally {
            screen.busy -= element.uid
        }
    }

    private suspend fun apply(response: Response, method: String, sentAt: Int, control: Element, screen: Screen) {
        val succeeded = response.status < 400
        val updates = mutableListOf<Element>()
        val content = mutableListOf<Element>()
        var newScreen: Element? = null

        if (response.body.isEmpty()) {
            if (!succeeded) throw IOException("Status ${response.status}")
        } else {
            val root = document(response)
            when (root.tag) {
                "app" -> {
                    if (response.status != 401 || layerOf(screen) != null) replace(root, response)
                    return
                }
                "screen" -> newScreen = root
                "response" -> flatten(root, updates, content)
                "update" -> updates += root
                else -> content += root
            }
        }

        // 1. The control's own target, then out-of-band updates.
        val style = SwapStyle.of(control["swap"]) ?: SwapStyle.Outer
        val target = Target.of(control["target"], on = control)
        if (target != null && (content.isNotEmpty() || (style == SwapStyle.Delete && succeeded))) {
            val swapped = screen.content?.swap(target, style, content)
            if (swapped != null) screen.content = swapped else log("No target ${control["target"]} on ${screen.url}")
        }
        updates.forEach(::applyEverywhere)

        var start = sentAt
        if (succeeded && method != "GET") {
            val groups = response.quotedList("cache-group-invalidation")
            // What it brings along already has the change.
            start = ++changeCount
            groups.forEach { changedGroups[it] = start }
            liveScreens.filter { live -> live.groups.any { it in groups } }.forEach { it.isStale = true }
        }

        // 2. A whole screen.
        if (newScreen != null) {
            val destination = control.open?.let { place(it, screen, response.url) } ?: screen
            show(newScreen, destination, response, start, keepingDrafts = false)
        }

        // 3. Navigation: close, tab, open.
        CloseScope.of(response.headers["nav-close"])?.let { close(it, screen) }
        response.headers["nav-tab"]?.let { tab -> if (tabs.any { it.id == tab }) selectedTab = tab }
        response.headers["nav-open"]?.split(" ", limit = 2)?.takeIf { it.size == 2 }?.let { (name, address) ->
            val open = OpenStyle.of(name)
            val url = resolve(address, response.url)
            val from = visibleScreen
            if (open != null && url != null && from != null) open(url, open, from, title = null)
        }
        settle()
    }

    /** A `<response>` may hold others, so servers can compose them. */
    private fun flatten(response: Element, updates: MutableList<Element>, content: MutableList<Element>) {
        for (child in response.children) {
            when (child.tag) {
                "response" -> flatten(child, updates, content)
                "update" -> updates += child
                else -> content += child
            }
        }
    }

    private fun applyEverywhere(update: Element) {
        for (screen in liveScreens) screen.content?.apply(update)?.let { screen.content = it }
        tabs.find { "#tab-${it.id}" == update["target"] }?.let { it.element = it.element.withAttributesOf(update) }
    }

    // Navigation

    private suspend fun open(url: URI, style: OpenStyle, from: Screen, title: String?) {
        place(style, from, url, title)?.let { load(it) }
    }

    /** Makes room for a screen that opens from another one. Null if that one has closed. */
    private fun place(style: OpenStyle, from: Screen, url: URI, title: String? = null): Screen? {
        val layer = layerOf(from) ?: return null
        val destination = Screen(url, title)
        when (style) {
            OpenStyle.Push -> layer.path += destination
            OpenStyle.Sheet -> layer.presented = Layer(destination, Layer.Style.Sheet, layer)
            OpenStyle.Cover -> layer.presented = Layer(destination, Layer.Style.Cover, layer)
            OpenStyle.Replace -> {
                from.url = url
                from.content = null
                from.loadingTitle = title
                return from
            }
            OpenStyle.Browser -> return null
        }
        return destination
    }

    private fun close(scope: CloseScope, from: Screen) {
        val layer = layerOf(from) ?: return
        when (scope) {
            CloseScope.Screen -> {
                val index = layer.path.indexOf(from)
                if (index >= 0) {
                    layer.path = layer.path.take(index)
                    layer.presented = null
                } else {
                    layer.parent?.presented = null
                }
            }
            CloseScope.Sheet -> layer.parent?.presented = null
            CloseScope.Root -> generateSequence(layer) { it.parent }.last().let {
                it.presented = null
                it.path = emptyList()
            }
        }
    }

    // Forms

    /** What an input shows: the user's draft, or else the server's value. */
    fun value(element: Element, screen: Screen): String =
        screen.drafts[element.uid] ?: initialValue(element)

    private fun initialValue(element: Element): String =
        element["value"] ?: inputs[element.tag]?.invoke(element).orEmpty()

    /** [key] is the same after the server sends the form again. */
    private class Field(val element: Element, val name: String, val key: String)

    private fun fields(root: Element, form: String = ""): List<Field> = buildList {
        val name = root["name"]
        if (root.tag in inputs && name != null) add(Field(root, name, "$form/$name"))
        val inner = if (root.tag == "form") root.id ?: "form" else form
        for (child in root.children) {
            // Not on screen, since the app knows the input it stands in for.
            if (child.tag == "fallback" && root.tag in inputs) continue
            addAll(fields(child, inner))
        }
    }

    private fun submitted(control: Element, screen: Screen): List<Pair<String, String>> =
        fields(if (control.tag == "form") control else control.with(children = emptyList()))
            .map { it.name to value(it.element, screen) }

    /** The form with an id, or the closest one around an element when [id] is empty or "true". */
    private fun formFor(id: String, element: Element, screen: Screen): Element? {
        val isAround = id.isEmpty() || id == "true"
        fun search(root: Element): Element? {
            root.children.firstNotNullOfOrNull(::search)?.let { return it }
            val matches = if (isAround) root.first { it.uid == element.uid } != null else root.id == id
            return root.takeIf { it.tag == "form" && matches }
        }
        return screen.content?.let(::search)
    }

    // Requests

    private fun absolute(address: String, base: URI): URI? = try {
        // java.net.URI drops the path when the address is only a query.
        if (address.startsWith("?")) URI(base.toString().substringBefore('?') + address) else base.resolve(address)
    } catch (_: URISyntaxException) {
        null
    } catch (_: IllegalArgumentException) {
        null
    }

    /** Null for anything outside the app's own origin. */
    private fun resolve(address: String, base: URI): URI? = absolute(address, base)?.takeIf {
        it.scheme == home.scheme && it.host == home.host && it.port == home.port
    }

    private suspend fun send(method: String, url: URI, kind: String, body: String? = null): Response {
        val headers = buildMap {
            put("Accept", MIME_TYPE)
            put("Hyper-Request", kind)
            put("Hyper-Platform", "android")
            put("Hyper-Catalogs", catalogs)
            if (body != null) put("Content-Type", "application/x-www-form-urlencoded")
        }
        suspend fun send(token: String?) = transport.send(
            Request(method, url, if (token == null) headers else headers + ("Authorization" to "Bearer $token"), body),
        )
        val token = token?.invoke(false)
        var response = send(token)
        if (response.status == 401) {
            val new = try {
                this.token?.invoke(true)
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                // The user has to sign in again, which is what the response is about.
                log("No new token: $e")
                null
            }
            if (new != null && new != token) response = send(new)
        }
        // A redirect may have led away from the app's own server.
        if (resolve(response.url.toString(), home) == null) throw IOException("Redirected to ${response.url}")
        return response
    }

    /** Markup is used whatever its status. Other bodies, such as a proxy's error page, are not. */
    private fun document(response: Response): Element {
        if (response.headers["content-type"]?.substringBefore(';')?.trim() != MIME_TYPE) {
            throw IOException("Status ${response.status}, without markup")
        }
        return Element.parse(response.body)
    }

    private fun describe(error: Exception): String {
        log(error.toString())
        return when {
            error is ProtocolException && isDebug -> error.message.orEmpty()
            error is java.net.ConnectException || error is java.net.UnknownHostException ||
                error is java.net.SocketException || error is java.net.SocketTimeoutException ->
                "Can't reach the server. Check your connection and try again."
            else -> "Something went wrong. Please try again."
        }
    }
}
