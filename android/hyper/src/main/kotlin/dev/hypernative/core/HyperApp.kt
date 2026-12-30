package dev.hypernative.core

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import java.io.IOException
import java.net.URI
import java.net.URISyntaxException
import kotlin.time.Duration
import kotlin.time.Duration.Companion.minutes
import kotlin.time.Duration.Companion.seconds
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withTimeoutOrNull

private const val MIME_TYPE = "application/vnd.hyper+xml"

/** Answers that mean the server can't do its work now. */
private val OUTAGES = setOf(500, 502, 503, 504)

/**
 * The whole app: its shell, every live screen, and the rules in docs/protocol.md for what a
 * response does to them. Everything here runs on one thread, [scope]'s.
 *
 * [inputs] maps each input's tag to the value it has when the server gave none. [saved] is
 * what [save] returned before the system ended the app. [token] and [push] are `HyperView`'s.
 */
internal class HyperApp(
    private val home: URI,
    private val transport: Transport,
    private val inputs: Map<String, (Element) -> String>,
    catalogs: List<String>,
    private val scope: CoroutineScope,
    private val isDebug: Boolean = false,
    private val log: (String) -> Unit = {},
    /** False if nothing could open it. */
    private val openExternally: (URI) -> Boolean = { true },
    private var saved: String? = null,
    var token: (suspend (isRejected: Boolean) -> String?)? = null,
    var push: (suspend (mayAsk: Boolean) -> String?)? = null,
    private val cache: ScreenCache,
    /** How long to wait for the server before a copy is shown instead. */
    private val patience: Duration = 5.seconds,
    schemes: Set<String> = emptySet(),
    private val share: (String) -> Unit = {},
    /** False if the system has told the user already. */
    private val copy: (String) -> Boolean = { true },
    /** Opens a page for signing in. Without an address, waits for the one that [save] told about. */
    private val signIn: suspend (URI?) -> SignIn.Result = { SignIn.Result.Failed },
    private val device: () -> Device = { Device() },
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

    /** The latest thing to tell the user briefly. */
    var message by mutableStateOf<Message?>(null)
        private set

    private val schemes = Schemes(schemes)
    /** An address to open, until the server has answered it with something else than a way to sign in. */
    private class Link(val url: URI, val isRefused: Boolean = false)
    private var link: Link? = null

    private val catalogs = catalogs.joinToString(", ")
    private val changes = mutableMapOf<Int, Job>()

    /** How many changes the server has reported, and the latest one of each cache group. */
    private var changeCount = 0
    private val changedGroups = mutableMapOf<String, Int>()

    private var signingIn: SignIn? = null
    private var signInJob: Job? = null

    /** The change that made everything out of date. */
    private var expiry = 0

    /** Whether the last request had a token. */
    private var sentToken = false

    /** Counts shells, and says which of them came from the cache. */
    private var shellVersion = 0
    private var copiedShell = -1

    /** Where [single] started. */
    private var singleUrl: URI? = null

    /** Where this shell takes the token for notifications, and the one it has. */
    private var pushUrl: URI? = null
    private var pushToken: String? = null

    // What is live

    private val baseLayers get() = single?.let(::listOf) ?: tabs.map { it.layer }
    private val baseLayer get() = single ?: tabs.find { it.id == selectedTab }?.layer
    private val liveScreens get() = baseLayers.flatMap { it.stack }.flatMap { it.screens }
    val visibleScreen get() = baseLayer?.top?.visibleScreen

    /** Null once the screen has been closed. */
    private fun layerOf(screen: Screen) = baseLayers.flatMap { it.stack }.find { screen in it.screens }

    private fun say(message: Message?) {
        if (message != null) this.message = message
    }

    /** The message has been on screen long enough. */
    fun finish(message: Message) {
        if (this.message === message) this.message = null
    }

    // Loading

    suspend fun start() = coroutineScope {
        shellError = null
        if (link == null) link = saved?.let(::readSaved)?.get("link")?.let(::address)?.let { Link(it) }
        cache.open(reader)
        val found = copy("app", home)
        val use = found?.copy?.use(cache.now())
        if (found != null && (use == Copy.Use.Fresh || use == Copy.Use.WhileRevalidating) && showShell(found)) {
            launch { settle() }
            if (use == Copy.Use.WhileRevalidating) loadShell(found)
        } else {
            val cover = launch {
                delay(patience)
                // Loads on its own, so that it goes on when the shell arrives.
                if (baseLayers.isEmpty() && coverShell(found)) scope.launch { settle() }
            }
            loadShell(found)
            cover.cancel()
        }
    }

    /** Fetches the shell. If a copy of it is showing already, the user keeps their place. */
    private suspend fun loadShell(found: Found?) {
        // Whether what shows is a copy. If it is neither that nor nothing, someone has signed in or out.
        fun isCopy() = shellVersion == copiedShell && baseLayers.isNotEmpty()
        val since = cache.clock
        try {
            val response = send("GET", home, kind = "app", etag = found?.copy?.etag)
            if (!isCopy() && baseLayers.isNotEmpty()) return
            val root: Element
            if (response.status == 304 && found != null) {
                cache.confirm(found.copy, response, since)
                root = Element.parse(found.data)
            } else {
                if (response.status in OUTAGES && (isCopy() || found?.copy?.canCover(cache.now()) == true)) throw Outage()
                root = document(response)
            }
            if (root.tag != "app") throw ProtocolException("$home did not answer with an <app>.")
            when {
                response.status == 401 -> {
                    cache.clear()
                    if (isCopy()) return replace(root, response)
                }
                response.status >= 400 -> cache.delete("app", home)
                else -> {
                    if (response.status == 200) cache.store("app", home, response, since, sentToken)
                    if (isCopy()) return update(root, response.url)
                }
            }
            // With an error, it is not the app that was saved, but a way to sign in.
            val isSignedOut = response.status >= 400
            build(root, response.url, saved?.takeUnless { isSignedOut }?.let(::readSaved), isSignedOut)
            settle()
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            if (!isCopy() && baseLayers.isNotEmpty()) return
            if (e is Outage) {
                if (isCopy()) return
                if (coverShell(found)) return settle()
            } else {
                cache.delete("app", home)
                tabs = emptyList()
                single = null
            }
            shellError = describe(e)
        }
    }

    private fun coverShell(found: Found?) = found != null && found.copy.canCover(cache.now()) && showShell(found)

    /** False if the copy can't be read. */
    private fun showShell(found: Found): Boolean {
        val root = parse(found, "app") ?: return false
        build(root, found.copy.url, saved?.let(::readSaved))
        copiedShell = shellVersion
        return true
    }

    private fun parse(found: Found, tag: String): Element? = try {
        Element.parse(found.data).takeIf { it.tag == tag }
    } catch (_: ProtocolException) {
        null
    }

    /** Whether the first screen of a new shell is loading. That may not answer with yet another shell. */
    private var isReplaced = false

    private suspend fun replace(shell: Element, response: Response) {
        // Someone else may be signed in now.
        cache.clear()
        build(shell, response.url, isSignedOut = response.status >= 400)
        isReplaced = true
        try {
            settle()
        } finally {
            isReplaced = false
        }
    }

    private fun build(shell: Element, base: URI, old: Element? = null, isSignedOut: Boolean = false) {
        // Also when the shell is only a way to sign in. That is where it began.
        val waiting = saved?.let(::readSaved)
        saved = null
        shellVersion++
        fun layer(url: URI, tab: String?, title: String? = null): Layer {
            val old = old?.children?.find { it["tab"] == tab }
            // The shell knows best where a tab starts.
            val root = old?.children?.firstOrNull()?.let { restoreScreen(it, url) } ?: Screen(url, title)
            return Layer(root).also { if (old != null) restore(it, old) }
        }
        singleUrl = shell["href"]?.let { resolve(it, base) }
        single = singleUrl?.let { layer(it, tab = null) }
        tabs = tabsIn(shell, base).map { (element, url) ->
            AppTab(element.id!!, url, element, layer(url, tab = element.id, title = element["title"]))
        }
        selectedTab = (tabs.find { it.id == old?.get("tab") } ?: tabs.firstOrNull())?.id.orEmpty()
        val link = link
        if (link != null) {
            // The server has the last word on who may see an address, so it is asked once, whoever is signed in.
            if (!isSignedOut || !link.isRefused) follow(link.url)
        } else if (old == null) {
            shell["start"]?.let { resolve(it, base) }?.let(::follow)
        }
        pushUrl = shell["push"]?.let { resolve(it, base) }
        pushToken = null
        refreshPush()
        SignIn.restored(waiting?.get("callback")?.let { resolve(it, home) }, waiting?.get("state"))?.let { signIn(it) }
    }

    private fun tabsIn(shell: Element, base: URI): List<Pair<Element, URI>> =
        shell.children.filter { it.tag == "tab" }.mapNotNull { element ->
            val url = element["href"]?.let { resolve(it, base) }
            if (element.id == null || url == null) {
                log("A <tab> needs an id and an href on this server.")
                null
            } else {
                element to url
            }
        }

    /** Puts a newer shell in place of a copy. Tabs that are still there keep their stacks. */
    private suspend fun update(shell: Element, base: URI) {
        val url = shell["href"]?.let { resolve(it, base) }
        if (url != singleUrl) {
            build(shell, base)
        } else if (url == null) {
            tabs = tabsIn(shell, base).map { (element, url) ->
                tabs.find { it.id == element.id && it.url == url }?.also { it.element = element }
                    ?: AppTab(element.id!!, url, element, Layer(Screen(url, element["title"])))
            }
            if (tabs.none { it.id == selectedTab }) selectedTab = tabs.firstOrNull()?.id.orEmpty()
        }
        val push = shell["push"]?.let { resolve(it, base) }
        if (push != pushUrl) {
            pushUrl = push
            pushToken = null
            refreshPush()
        }
        settle()
    }

    // Links

    /** Opens a link from outside the app. Null if it leads to another server. */
    fun openLink(text: String): Job? {
        val url = address(text)
        if (url == null) {
            log("Not a link to this server: $text")
            return null
        }
        link = Link(url)
        return scope.launch {
            // If there is nothing yet, it opens with the shell.
            if (baseLayers.isEmpty() || link?.url != url) return@launch
            follow(url)
            // Also if it was there already, since something may have happened to it.
            if (link != null) visibleScreen?.let { load(it) }
        }
    }

    /** An address on this server, written as the app's own are. Null for any other, however much it looks like one. */
    private fun address(text: String): URI? {
        val url = absolute(text, home)?.takeIf { it.host != null && it.hasSameOrigin(home) && it.rawUserInfo == null }
        return url?.let { URI("${home.scheme}://${home.rawAuthority}${it.screen}") }
    }

    /** What tells two screens on this server apart. */
    private val URI.screen get() = rawPath.orEmpty().ifEmpty { "/" } + rawQuery?.let { "?$it" }.orEmpty()

    /** Shows the screen at an address: in the tab that starts there, or on top of the closest one. */
    private fun follow(url: URI) {
        if (url.screen == home.screen) {
            link = null
            return
        }
        fun closeness(tab: AppTab): Int {
            val folder = tab.url.rawPath.removeSuffix("/") + "/"
            return if (tab.url.screen == url.screen) Int.MAX_VALUE else if (url.rawPath.startsWith(folder)) folder.length else 0
        }
        var tab = tabs.find { it.id == selectedTab }
        for (each in tabs) if (closeness(each) > (tab?.let(::closeness) ?: 0)) tab = each
        val layer = single ?: tab?.layer ?: return
        if (tab != null) selectedTab = tab.id
        if ((tab?.url ?: layer.root.url).screen == url.screen) {
            layer.path = emptyList()
            layer.presented = null
        } else if (layer.top.visibleScreen.url.screen != url.screen) {
            layer.top.path += Screen(url).also { it.isLinked = true }
        }
    }

    /** Moves a screen that was opened by its address to the tab that the server says it belongs to. */
    private fun move(screen: Screen, id: String?) {
        val tab = tabs.find { it.id == id } ?: return
        val layer = layerOf(screen)?.takeIf { screen in it.path && it !in tab.layer.stack } ?: return
        val isVisible = screen === visibleScreen
        layer.path -= screen
        tab.layer.top.path += screen
        if (isVisible) selectedTab = tab.id
    }

    // Copies

    /** Everything the server may have made an answer for. A copy for another is not shown. */
    private val reader get() = (listOf(catalogs) + device().headers("android", canPush = push != null).values).joinToString("\n")

    /** What the cache has, unless the user it was for has gone. */
    private suspend fun copy(kind: String, url: URI): Found? {
        cache.keepFor(reader)
        if (!cache.contains(kind, url)) return null
        if (cache.hasToken && isTokenGone()) {
            cache.clear()
            return null
        }
        return cache.find(kind, url)
    }

    private suspend fun isTokenGone(): Boolean {
        val token = token ?: return true
        val asked = scope.async {
            try {
                token(false) == null
            } catch (e: CancellationException) {
                throw e
            } catch (_: Exception) {
                false
            }
        }
        // One that takes its time is being renewed, so there is a user.
        return withTimeoutOrNull(1.seconds) { asked.await() } ?: false
    }

    // Saving

    /** Where the user is and what they have entered, to pass to a new [HyperApp] later. */
    fun save(): String? {
        // Not restored yet, such as when the server could not be reached.
        if (baseLayers.isEmpty()) return saved
        val layers = single?.let { listOf(it.saved(tab = null, ::unsent)) } ?: tabs.map { it.layer.saved(it.id, ::unsent) }
        val attributes = mapOf(
            "tab" to selectedTab, "link" to link?.url?.toString(),
            "callback" to signingIn?.callback?.toString(), "state" to signingIn?.state,
        )
        return element("saved", attributes, layers).toXml()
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
            screen.isLinked = saved["linked"] == "true"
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
        // The user may have been in the settings.
        refreshPush()
        if (after >= 1.minutes) {
            expiry = ++changeCount
            liveScreens.forEach { it.isStale = true }
        } else if (visibleScreen?.outdatedSince == null) {
            return null
        }
        return scope.launch { settle() }
    }

    /** Fetches a screen, keeping what it shows and what the user has typed meanwhile. */
    suspend fun load(screen: Screen) {
        val load = ++screen.latestLoad
        if (screen.content == null) screen.phase = Screen.Phase.Loading
        val isLink = link?.url?.screen == screen.url.screen

        // A copy is only for a screen with nothing to show. For others, its ETag may save a download.
        val found = copy("screen", screen.url)
        if (load != screen.latestLoad) return
        val use = found?.copy?.use(cache.now())
        if (found != null && screen.content == null && (use == Copy.Use.Fresh || use == Copy.Use.WhileRevalidating)) {
            if (show(found, screen) && use == Copy.Use.Fresh) {
                if (isLink) link = null
                return finish(screen)
            }
        }
        val cover = scope.launch {
            delay(patience)
            if (load == screen.latestLoad && screen.content == null) showOutdated(found, screen)
        }
        val start = changeCount
        val since = cache.clock
        try {
            val response = send("GET", screen.url, kind = "screen", etag = found?.copy?.etag)
            if (load != screen.latestLoad) return
            if (isLink && response.status != 401 && response.status !in OUTAGES) link = null
            if (response.status == 304 && found != null) {
                val copy = cache.confirm(found.copy, response, since)
                val origin = Screen.Origin(copy.groups, copy.madeAt, copy.etag)
                // What is on screen may be exactly this. Drawing it again would start everything in it anew.
                if (screen.content != null && screen.origin.etag == copy.etag && screen.isUntouched && screen.drafts.isEmpty()) {
                    arrived(screen, origin, start)
                } else {
                    show(Element.parse(found.data), screen, origin, start, isLoad = true)
                }
                screen.url = response.url
                return finish(screen)
            }
            if (response.status in OUTAGES && (screen.content != null || found?.copy?.canCover(cache.now()) == true)) {
                throw Outage()
            }
            val root = document(response)
            val isRefused = isLink && root.tag == "app" && response.status == 401
            if (isRefused) link = Link(screen.url, isRefused = true)
            if (root.tag == "app" && (isRefused || !isReplaced)) {
                // An older screen may still be loading when the user has already signed in again.
                if (layerOf(screen) != null) replace(root, response)
                return
            }
            if (root.tag != "screen") {
                throw ProtocolException("${screen.url} answered with <${root.tag}>, not a <screen>.")
            }
            if (response.status >= 400) {
                cache.delete("screen", screen.url)
                if (screen.origin.isCopy) screen.content = null
                if (screen.content != null) throw IOException("Status ${response.status}")
            }
            if (response.status == 200) cache.store("screen", screen.url, response, since, sentToken)
            screen.url = response.url
            show(root, screen, origin(response), start, isLoad = true)
            finish(screen)
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            if (load != screen.latestLoad) return
            val message = describe(e)
            if (e is Outage) {
                if (screen.content != null) {
                    screen.outdatedSince = screen.origin.madeAt
                    screen.isStale = true
                    return
                }
                if (showOutdated(found, screen)) return
            } else if (screen.origin.isCopy) {
                cache.delete("screen", screen.url)
                screen.content = null
            }
            if (screen.content == null) screen.phase = Screen.Phase.Failed(message)
        } finally {
            cover.cancel()
        }
    }

    /** What comes after a screen has loaded. */
    private suspend fun finish(screen: Screen) {
        // Something changed on the way here.
        if (screen.isStale && screen === visibleScreen) return load(screen)
        // The screen lists everything, but the user is still searching.
        val search = screen.content?.first { it.tag == "search" }
        if (search != null && !screen.drafts[search.uid].isNullOrEmpty()) {
            perform(search, screen, replacesEarlier = true)
        }
    }

    /** False if the copy can't be read. */
    private fun show(found: Found, screen: Screen): Boolean {
        val root = parse(found, "screen") ?: return false
        val origin = Screen.Origin(found.copy.groups, found.copy.madeAt, found.copy.etag, isCopy = true)
        show(root, screen, origin, changeCount, isLoad = true)
        return true
    }

    /** Shows a copy because the server can't be reached. False if there is none for that. */
    private fun showOutdated(found: Found?, screen: Screen): Boolean {
        if (found == null || !found.copy.canCover(cache.now()) || !show(found, screen)) return false
        screen.outdatedSince = found.copy.madeAt
        screen.isStale = true
        return true
    }

    private fun origin(response: Response) =
        Screen.Origin(response.quotedList("cache-groups"), cache.now(), response.headers["etag"])

    /** [start] is the [changeCount] when the request was sent. */
    private fun arrived(screen: Screen, origin: Screen.Origin, start: Int) {
        screen.origin = origin
        screen.outdatedSince = null
        screen.isStale = expiry > start || origin.groups.any { (changedGroups[it] ?: 0) > start }
    }

    /** [isLoad] keeps what the user has typed. */
    private fun show(root: Element, screen: Screen, origin: Screen.Origin, start: Int, isLoad: Boolean) {
        val old = screen.content
        if (isLoad && screen.isLinked && old == null) move(screen, root["tab"])
        val drafts = mutableMapOf<Int, String>()
        if (isLoad && old != null) {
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
        screen.isUntouched = true
        screen.phase = Screen.Phase.Loaded
        if (isLoad) screen.loadedInput = fields(root).associate { it.key to initialValue(it.element) }
        arrived(screen, origin, start)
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

    /** Runs a control, asking its question first. */
    fun tap(element: Element, screen: Screen): Job {
        if (element.question != null) screen.confirming = element
        return scope.launch { if (element.question == null) perform(element, screen) }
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

    /** Stores a suggestion that the user chose. That is no reason to ask for more of them. */
    fun fillIn(value: String, element: Element, screen: Screen) {
        if (!element.fetchesSuggestions) return enter(value, element, screen)
        changes.remove(element.uid)?.cancel()
        screen.drafts[element.uid] = value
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
        element.share?.let { return share(it) }
        element.copy?.let {
            if (copy(it)) say(Message("Copied"))
            return
        }
        if (element.asksForPush) return askForPush(element, screen)

        val control = when (val id = element["submit"]) {
            null -> element
            else -> formFor(id, element, screen) ?: return log("No form to submit: $id")
        }
        val (method, address) = control.request ?: return

        if (control.isSignIn) return startSignIn(address, control["callback"], screen.url, screen)
        if (control.open == OpenStyle.Browser) return leave(address, screen.url)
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
            if (method != "GET" && response.status < 400) cache.invalidate(response.quotedList("cache-group-invalidation"), url)
            apply(response, method, start, control, screen)
            if (response.headers["hyper-ask"] == "push") {
                visibleScreen?.let { askForPush(Element("button", emptyMap(), emptyList(), ""), it) }
            }
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            val message = describe(e)
            // A failed poll will try again by itself, and suggestions only help.
            if (control.trigger !is Trigger.Every && !control.fetchesSuggestions) screen.errorMessage = message
        } finally {
            screen.busy -= element.uid
        }
    }

    // Notifications

    /** Gives the server the token, if it is another one than it has. Never asks the user. */
    fun refreshPush() {
        if (push == null || pushUrl == null) return
        scope.launch {
            try {
                register(mayAsk = false)
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                log(e.toString())
            }
        }
    }

    private suspend fun askForPush(element: Element, screen: Screen) {
        if (element.uid in screen.busy) return
        screen.busy += element.uid
        val start = changeCount
        try {
            register(mayAsk = true)?.let { apply(it, "POST", start, element, screen) }
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            screen.errorMessage = describe(e)
        } finally {
            screen.busy -= element.uid
        }
    }

    /** Null if there was nothing to tell the server. */
    private suspend fun register(mayAsk: Boolean): Response? {
        val push = push
        val url = pushUrl
        if (push == null || url == null) {
            log("Notifications need a push function, and an <app push>.")
            return null
        }
        val shell = shellVersion
        fun isSame() = shell == shellVersion && url == pushUrl
        val token = push(mayAsk)
        // Someone has signed in or out meanwhile.
        if (!isSame()) {
            refreshPush()
            return null
        }
        val old = pushToken
        if (!mayAsk && token == old) return null
        pushToken = token
        var isDone = false
        try {
            val permission = "permission" to if (token == null) "denied" else "granted"
            val body = encodeForm(listOfNotNull((token ?: old)?.let { "token" to it }, permission))
            val response = send("POST", url, kind = "fragment", body = body)
            isDone = response.status < 400
            if (isDone) cache.invalidate(response.quotedList("cache-group-invalidation"), url)
            return response
        } finally {
            // It is sent again next time.
            if (!isDone && isSame()) pushToken = old
        }
    }

    private suspend fun apply(response: Response, method: String, sentAt: Int, control: Element, screen: Screen) {
        val succeeded = response.status < 400
        val updates = mutableListOf<Element>()
        val content = mutableListOf<Element>()
        var newScreen: Element? = null
        val message = Message.of(response.headers["nav-message"])
        var isNothing = false

        if (response.body.isEmpty()) {
            if (!succeeded && !response.navigates) throw IOException("Status ${response.status}")
        } else {
            val root = document(response)
            when (root.tag) {
                "app" -> {
                    if (response.status != 401 || layerOf(screen) != null) {
                        say(message)
                        replace(root, response)
                    }
                    return
                }
                "screen" -> newScreen = root
                "response" -> {
                    flatten(root, updates, content)
                    isNothing = root.children.isEmpty()
                }
                "update" -> updates += root
                else -> content += root
            }
        }

        // 1. The control's own target, then out-of-band updates.
        val style = SwapStyle.of(control["swap"]) ?: SwapStyle.Outer
        val target = Target.of(control["target"], on = control)
        val empties = succeeded && (style == SwapStyle.Delete || (style == SwapStyle.Inner && method == "GET" && isNothing))
        if (target != null && (content.isNotEmpty() || empties)) {
            val swapped = screen.content?.swap(target, style, content)
            if (swapped != null) change(screen, swapped) else log("No target ${control["target"]} on ${screen.url}")
        }
        updates.forEach(::applyEverywhere)

        var start = sentAt
        if (succeeded && method != "GET") {
            val groups = response.quotedList("cache-group-invalidation")
            // What it brings along already has the change.
            start = ++changeCount
            groups.forEach { changedGroups[it] = start }
            liveScreens.filter { live -> live.origin.groups.any { it in groups } }.forEach { it.isStale = true }
        }

        // 2. A whole screen.
        if (newScreen != null) {
            val destination = control.open?.let { place(it, screen, response.url) } ?: screen
            show(newScreen, destination, origin(response).copy(etag = null), start, isLoad = false)
        }

        // 3. The message, and navigation: close, tab, open.
        say(message)
        CloseScope.of(response.headers["nav-close"])?.let { close(it, screen) }
        response.headers["nav-tab"]?.let { tab -> if (tabs.any { it.id == tab }) selectedTab = tab }
        response.headers["nav-open"]?.split(" ", limit = 3)?.takeIf { it.size == 3 && it[0] == "auth" }?.let { (_, callback, page) ->
            startSignIn(page, callback, response.url, screen)
        }
        response.headers["nav-open"]?.split(" ", limit = 2)?.takeIf { it.size == 2 }?.let { (name, address) ->
            val open = OpenStyle.of(name)
            if (open == OpenStyle.Browser) leave(address, response.url)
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

    private fun change(screen: Screen, content: Element) {
        screen.content = content
        screen.isUntouched = false
    }

    private fun applyEverywhere(update: Element) {
        for (screen in liveScreens) screen.content?.apply(update)?.let { change(screen, it) }
        tabs.find { "#tab-${it.id}" == update["target"] }?.let { it.element = it.element.withAttributesOf(update) }
    }

    // Signing in

    private fun startSignIn(address: String, callback: String?, base: URI, screen: Screen) {
        val page = schemes.resolve(address, base)
        val started = SignIn.of(page, callback?.let { resolve(it, base) })
            ?: return log("Signing in needs a web address with a state, and a callback on this server: $address")
        signIn(started, page, screen)
    }

    /** [page] is null if it is open already, from before this app started. */
    private fun signIn(started: SignIn, page: URI? = null, screen: Screen? = null) {
        signingIn = started
        // Only the latest one counts, and only once.
        signInJob?.cancel()
        signInJob = scope.launch {
            val result = signIn(page)
            signingIn = null
            finish(started, result, screen)
        }
    }

    private suspend fun finish(started: SignIn, result: SignIn.Result, screen: Screen?) {
        if (result == SignIn.Result.Failed) return say(Message("Couldn't open the page to sign in.", Message.Tone.Danger))
        // Without one, it is someone else's link, which could sign this user in to their account.
        val url = started.answer(result) ?: return say(Message("Signing in didn't work. Please try again.", Message.Tone.Danger))
        val from = screen?.takeIf { layerOf(it) != null } ?: visibleScreen ?: return
        val start = changeCount
        try {
            val response = send("GET", url, kind = "fragment")
            if (response.status < 400) cache.invalidate(response.quotedList("cache-group-invalidation"), url)
            // A GET only because the way back is one. It changes things like a form.
            apply(response, "POST", start, element("sign-in", emptyMap()), from)
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            // Nobody waits for the answer to that.
            if (result != SignIn.Result.Cancelled) from.errorMessage = describe(e)
        }
    }

    // Navigation

    private fun leave(address: String, base: URI) {
        val url = schemes.resolve(address, base)
        if (url == null) {
            if (isDebug) log("Not an allowed scheme: $address")
        } else if (!openExternally(url)) {
            say(Message("No app on this device can open this."))
        }
    }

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
            CloseScope.Sheet -> {
                val linked = layer.path.indexOfFirst { it.isLinked }
                if (layer.parent != null) {
                    layer.parent.presented = null
                } else if (linked in 0..layer.path.indexOf(from)) {
                    // The address of a sheet opens as a screen, and has to close as one.
                    layer.path = layer.path.take(linked)
                }
            }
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
            .flatMap { field -> field.element.valuesOf(value(field.element, screen)).map { field.name to it } }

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

    private suspend fun send(method: String, url: URI, kind: String, body: String? = null, etag: String? = null): Response {
        val headers = buildMap {
            put("Accept", MIME_TYPE)
            put("Hyper-Request", kind)
            put("Hyper-Platform", "android")
            put("Hyper-Catalogs", catalogs)
            putAll(device().headers("android", canPush = push != null))
            pushToken?.takeIf { method != "GET" && it.all { char -> char in '!'..'~' } }?.let { put("Hyper-Push-Token", it) }
            if (etag != null) put("If-None-Match", etag)
            if (body != null) put("Content-Type", "application/x-www-form-urlencoded")
        }
        suspend fun send(token: String?): Response {
            sentToken = token != null
            val all = if (token == null) headers else headers + ("Authorization" to "Bearer $token")
            return try {
                transport.send(Request(method, url, all, body))
            } catch (e: RedirectException) {
                throw e
            } catch (e: IOException) {
                throw Outage(e)
            }
        }
        val token = try {
            token?.invoke(false)
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            // Such as a service that can't be reached to renew it.
            throw Outage(e)
        }
        if (token == null && cache.hasToken) cache.clear()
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
        if (resolve(response.url.toString(), home) == null) throw RedirectException("Redirected to ${response.url}")
        return response
    }

    /** Markup is used whatever its status. Other bodies, such as a proxy's error page, are not. */
    private fun document(response: Response): Element {
        if (response.headers["content-type"]?.substringBefore(';')?.trim() != MIME_TYPE) {
            val error = IOException("Status ${response.status}, without markup")
            // A page that isn't from this server, such as a hotel's sign-in page.
            throw if (response.status < 400) Outage(error) else error
        }
        return Element.parse(response.body)
    }

    /** The server can't be reached, or can't do its work now. */
    private class Outage(override val cause: Exception? = null) : Exception(cause)

    private fun describe(error: Exception): String {
        log((error.cause ?: error).toString())
        return when {
            error is ProtocolException && isDebug -> error.message.orEmpty()
            error is Outage && error.cause is IOException ->
                "Can't reach the server. Check your connection and try again."
            else -> "Something went wrong. Please try again."
        }
    }
}
