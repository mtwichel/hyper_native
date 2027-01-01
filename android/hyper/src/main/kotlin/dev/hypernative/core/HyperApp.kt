package dev.hypernative.core

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import java.io.IOException
import java.net.URI
import java.net.URISyntaxException
import kotlin.time.Duration
import kotlin.time.Duration.Companion.milliseconds
import kotlin.time.Duration.Companion.minutes
import kotlin.time.Duration.Companion.seconds
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.Deferred
import kotlinx.coroutines.Job
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withTimeoutOrNull

private const val MIME_TYPE = "application/vnd.hyper+xml"
private const val FORM_TYPE = "application/x-www-form-urlencoded"

/** Answers that mean the server can't do its work now. */
private val OUTAGES = setOf(500, 502, 503, 504)

/**
 * The whole app: its shell, every live screen, and the rules in docs/protocol.md for what a
 * response does to them. Everything here runs on one thread, [scope]'s.
 *
 * [inputs] maps each input's tag to the value it has when the server gave none. [saved] is
 * what [save] returned before the system ended the app. [token], [push] and [onEvent]
 * are `HyperView`'s.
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
    var onEvent: ((HyperEvent) -> Unit)? = null,
    private val cache: ScreenCache,
    /** How long to wait for the server before a copy is shown instead. */
    private val patience: Duration = 5.seconds,
    private val uploader: Uploader = uploadFile,
    /** Makes an image fit a number of pixels, or returns null to leave it as it is. */
    private val shrink: suspend (PickedFile, Int) -> PickedFile? = ::shrink,
    schemes: Set<String> = emptySet(),
    private val share: (Shared) -> Unit = {},
    /** False if the system has told the user already. */
    private val copy: (String) -> Boolean = { true },
    /** Opens a page for signing in. Without an address, waits for the one that [save] told about. */
    private val signIn: suspend (URI?) -> SignIn.Result = { SignIn.Result.Failed },
    private val device: () -> Device = { Device() },
    /** Whether there is no server. Then nothing is asked, and no screen opens. */
    private val isPreview: Boolean = false,
    private val signal: (Signal) -> Unit = {},
    private val locate: suspend (isPrecise: Boolean) -> Location = { Location.Unavailable },
    /** Null in an app that can't remind the user. */
    private val reminders: ReminderCenter? = null,
) {
    var tabs by mutableStateOf<List<AppTab>>(emptyList())
        private set

    /** Set instead of [tabs] by an app that has none. */
    var single by mutableStateOf<Layer?>(null)
        private set

    /**
     * What stays beside the tabs. Its elements are drawn as those of a screen, but it is not one: it is in no
     * layer, and what its controls open, close or say is about the visible screen.
     */
    var accessory by mutableStateOf<Screen?>(null)
        private set
    var shellError by mutableStateOf<String?>(null)
        private set
    var selectedTab by mutableStateOf("")
        private set

    /** The latest thing to tell the user briefly. */
    var message by mutableStateOf<Message?>(null)
        private set

    /** What the server has changed about the app's own theme. */
    var theme by mutableStateOf(ServerTheme())
        private set

    /** The tags that have a component, whose `<fallback>` is not shown. */
    var components: Set<String> = emptySet()

    private val schemes = Schemes(schemes)
    /** An address to open, until the server has answered it with something else than a way to sign in. */
    private class Link(val url: URI, val isRefused: Boolean = false)
    private var link: Link? = null

    private val catalogs = catalogs.joinToString(", ")
    private val changes = mutableMapOf<Int, Job>()

    /** The last suggestion with a request that the user chose, by the `uid` of its field. */
    private val choices = mutableMapOf<Int, Int>()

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

    /** Where this shell has its theme, the last one that arrived, and how many were asked for. */
    private var themeUrl: URI? = null
    private var savedTheme: SavedTheme? = null
    private var themeCount = 0

    /** The last screen that [onEvent] was told about. */
    private var shown: Screen? = null

    // What the app is told

    private fun tell(kind: HyperEvent.Kind, url: URI, method: String? = null, status: Int? = null, id: String? = null) {
        val tell = onEvent ?: return
        // On its own, so that a mistake in there is not taken for one of a request.
        scope.launch { tell(HyperEvent(kind, url.withoutQuery, method, status, id)) }
    }

    /** Tells about the visible screen once it has something to show, and again after another one did. */
    private fun tellShown() {
        val screen = visibleScreen
        if (screen?.content == null || screen === shown) return
        shown = screen
        tell(HyperEvent.Kind.Screen, screen.url, status = screen.origin.status)
    }

    private fun tellUsed(element: Element, control: Element, screen: Screen) {
        val request = control.request
        // Not every address is one without its query, such as "mailto:?subject=Hi".
        val url = request?.second?.let { absolute(it, screen.url) }?.let { runCatching { it.withoutQuery }.getOrNull() } ?: under(screen).url
        tell(HyperEvent.Kind.Control, url, request?.first, id = element.id)
    }

    /** For an answer that says it is fine but isn't. */
    private fun <E : Exception> unusable(response: Response, error: E): E {
        if (response.status < 400) tell(HyperEvent.Kind.Failure, response.url, status = response.status)
        return error
    }

    // What is live

    private val baseLayers get() = single?.let(::listOf) ?: tabs.map { it.layer }
    private val baseLayer get() = single ?: tabs.find { it.id == selectedTab }?.layer
    private val liveScreens get() = baseLayers.flatMap { it.stack }.flatMap { it.screens }
    val visibleScreen get() = baseLayer?.top?.visibleScreen

    /** The visible screen for the accessory, or else the screen itself. */
    private fun under(screen: Screen) = visibleScreen?.takeIf { screen === accessory } ?: screen

    /** Null once the screen has been closed. */
    private fun layerOf(screen: Screen) = baseLayers.flatMap { it.stack }.find { under(screen) in it.screens }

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
        if (themeCount == 0) cache.theme()?.let { if (themeCount == 0) show(it) }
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

    /** Shows markup that came from no server, which is a `<screen>` or what one can hold. */
    fun preview(markup: String) {
        val root = Element.parse("<screen>$markup</screen>".toByteArray())
        val screen = Screen(home)
        single = Layer(screen)
        show(root.children.firstOrNull()?.takeIf { it.tag == "screen" } ?: root, screen, Screen.Origin(), changeCount, isLoad = true)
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
            if (root.tag != "app") throw unusable(response, ProtocolException("$home did not answer with an <app>."))
            when {
                response.status == 401 -> {
                    forgetUser()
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

    /** Nothing of theirs stays on the device. */
    private fun forgetUser() {
        cache.clear()
        reminders?.removeAll()
    }

    private suspend fun replace(shell: Element, response: Response) {
        // Someone else may be signed in now.
        forgetUser()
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
        accessory = accessoryIn(shell, base)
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
        findTheme(shell["theme"]?.let { resolve(it, base) })
        SignIn.restored(waiting?.get("callback")?.let { resolve(it, home) }, waiting?.get("state"))?.let { signIn(it) }
    }

    private fun accessoryIn(shell: Element, base: URI) =
        shell.children.find { it.tag == "accessory" }?.let { element -> Screen(base).also { it.content = element } }

    private fun tabsIn(shell: Element, base: URI): List<Pair<Element, URI>> {
        val ids = mutableSetOf<String>()
        return shell.children.filter { it.tag == "tab" }.mapNotNull { element ->
            val id = element.id
            val url = element["href"]?.let { resolve(it, base) }
            if (id == null || url == null) {
                log("A <tab> needs an id and an href on this server.")
                null
            } else if (!ids.add(id)) {
                log("Two tabs have the id $id, so only the first is shown.")
                null
            } else {
                element to url
            }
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
        val beside = accessoryIn(shell, base)
        val old = accessory
        if (old == null || beside == null) accessory = beside
        // One that has changed meanwhile is newer than this answer.
        else if (old.isUntouched) old.content = beside.content
        val push = shell["push"]?.let { resolve(it, base) }
        if (push != pushUrl) {
            pushUrl = push
            pushToken = null
            refreshPush()
        }
        val theme = shell["theme"]?.let { resolve(it, base) }
        if (theme != themeUrl) findTheme(theme)
        settle()
    }

    // The theme

    /** Fetches the theme at [url] behind what shows. Null goes back to the app's own. */
    private fun findTheme(url: URI?) {
        themeUrl = url
        val count = ++themeCount
        if (url == null) {
            savedTheme = null
            theme = ServerTheme()
            cache.keepTheme(null)
            return
        }
        scope.launch {
            try {
                loadTheme(url, count)
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                log("No new theme: $e")
            }
        }
    }

    /** If anything is wrong with the answer, the last theme stays. */
    private suspend fun loadTheme(url: URI, count: Int) {
        val response = send("GET", url, kind = "theme", etag = savedTheme?.takeIf { it.url == url }?.etag)
        // Another shell may have come in the meantime, for another user.
        if (count != themeCount || response.status == 304) return
        if (response.status != 200) throw IOException("Status ${response.status}")
        if (document(response).tag != "theme") {
            throw unusable(response, ProtocolException("$url did not answer with a <theme>."))
        }
        val new = SavedTheme(url, response.headers["etag"], response.body)
        show(new)
        cache.keepTheme(new)
    }

    private fun show(saved: SavedTheme) {
        val root = try {
            Element.parse(saved.markup).takeIf { it.tag == "theme" }
        } catch (_: ProtocolException) {
            null
        } ?: return
        savedTheme = saved
        theme = ServerTheme.of(root)
    }

    // Links

    /** Opens a link from outside the app. Null if it leads to another server. */
    fun openLink(text: String): Job? {
        val url = address(text)
        if (url == null) {
            log("Not a link to this server: $text")
            return null
        }
        // If there is nothing yet, it opens with the shell.
        if (baseLayers.isEmpty()) {
            link = Link(url)
            return scope.launch { }
        }
        val place = placeOf(url)
        val closing = if (place?.isRoot == true) place.layer.stack.flatMap { it.screens }.drop(1) else emptyList()
        return askToLeave(closing) {
            link = Link(url)
            follow(url)
            // Also if it was there already, since something may have happened to it.
            if (link != null) visibleScreen?.isStale = true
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
        val place = placeOf(url)
        if (place == null) {
            link = null
            return
        }
        val layer = place.layer
        if (place.tab != null) selectedTab = place.tab.id
        if (place.isRoot) {
            layer.path = emptyList()
            layer.presented = null
        } else if (layer.top.visibleScreen.url.screen != url.screen) {
            layer.top.path += Screen(url).also { it.isLinked = true }
        }
    }

    private class LinkPlace(val tab: AppTab?, val layer: Layer, val isRoot: Boolean)

    /** Where a link opens, and whether that is the first screen there. Null for the app itself. */
    private fun placeOf(url: URI): LinkPlace? {
        if (url.screen == home.screen) return null
        fun closeness(tab: AppTab): Int {
            val folder = tab.url.rawPath.removeSuffix("/") + "/"
            return if (tab.url.screen == url.screen) Int.MAX_VALUE else if (url.rawPath.startsWith(folder)) folder.length else 0
        }
        var tab = tabs.find { it.id == selectedTab }
        for (each in tabs) if (closeness(each) > (tab?.let(::closeness) ?: 0)) tab = each
        val layer = single ?: tab?.layer ?: return null
        return LinkPlace(tab, layer, (tab?.url ?: layer.root.url).screen == url.screen)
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
    private val reader get() = (listOf(catalogs) + device().headers("android", canPush = push != null, canRemind = reminders != null).values).joinToString("\n")

    /** What the cache has, unless the user it was for has gone. */
    private suspend fun copy(kind: String, url: URI): Found? {
        cache.keepFor(reader)
        if (!cache.contains(kind, url)) return null
        if (cache.hasToken && isTokenGone()) {
            forgetUser()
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

    private fun savesItself(input: Element) = (input.request?.first ?: "GET") != "GET" && input["include"] != "form"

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
            !savesItself(field.element) && field.element["kind"] != "password" && field.element.tag !in setOf("hidden", "file-field") &&
                value(field.element, screen) != screen.loadedInput[field.key]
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
        tellShown()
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
                val origin = Screen.Origin(copy.groups, copy.madeAt, copy.etag, status = 200)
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
                throw unusable(response, ProtocolException("${screen.url} answered with <${root.tag}>, not a <screen>."))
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
            perform(search, screen, replacesEarlier = true, isAutomatic = true)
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
        Screen.Origin(response.quotedList("cache-groups"), cache.now(), response.headers["etag"], status = response.status)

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
        var files = emptyMap<String, PickedFile>()
        if (isLoad && old != null) {
            val byKey = fields(old).mapNotNull { field ->
                // An input that saves itself has nothing to keep once the server has answered.
                val isSaved = savesItself(field.element) && field.element.uid !in changes
                screen.drafts[field.element.uid]?.takeUnless { isSaved }?.let { field.key to it }
            }.toMap()
            for (field in fields(root)) byKey[field.key]?.let { drafts[field.element.uid] = it }
            files = filesOn(screen).filterKeys { it in byKey }
        }
        if (old == null) {
            for (field in fields(root)) screen.restoredInput[field.key]?.let { drafts[field.element.uid] = it }
            screen.edited = screen.restoredInput.keys
            screen.restoredInput = emptyMap()
        }
        // The new drafts go in first, so an input never shows its old value in between.
        screen.drafts += drafts
        screen.content = root
        track(screen)
        screen.drafts.keys.retainAll(drafts.keys)
        keepFiles(files, screen)
        screen.isUntouched = true
        screen.phase = Screen.Phase.Loaded
        if (isLoad) screen.savedInput = emptyMap()
        if (isLoad) screen.loadedInput = fields(root).associate { it.key to initialValue(it.element) }
        arrived(screen, origin, start)
        if (isLoad) tellShown()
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
        if (isDisabled(element, screen)) return scope.launch { }
        val control = guarded(element, screen)
        val asks = control.question != null && !isPreview
        if (asks) under(screen).confirming = control
        return scope.launch { if (!asks) perform(element, screen) }
    }

    fun confirm(element: Element, screen: Screen): Job {
        screen.confirming = null
        return scope.launch { perform(element, screen) }
    }

    /** Whether an element is off now, which an update may have changed since it was drawn. */
    private fun isDisabled(element: Element, screen: Screen) =
        (screen.content?.first { it.uid == element.uid } ?: element).isDisabled

    /** Stores what the user entered, and runs the input's control if it has one. */
    fun enter(value: String, element: Element, screen: Screen, delay: Duration = Duration.ZERO) {
        if (screen.drafts[element.uid] == value || isDisabled(element, screen)) return
        keyOf(element, screen)?.let { screen.edited += it }
        screen.drafts[element.uid] = value
        if (element.request != null && (element.trigger == null || element.trigger == Trigger.Change)) {
            schedule(element, screen, delay)
        }
        formFor("", element, screen)?.let { if (it.request != null && it.trigger == Trigger.Change) schedule(it, screen, delay) }
    }

    /**
     * Stores the file that the user chose, unless it is too large. Null takes it away again.
     * An image is made smaller first if it has to be.
     */
    fun pick(file: PickedFile?, element: Element, screen: Screen) {
        if (isDisabled(element, screen)) return
        val key = keyOf(element, screen)
        screen.shrinking -= key.orEmpty()
        val pixels = element["max-pixels"]?.toIntOrNull() ?: 0
        if (file == null || key == null || pixels <= 0 || !file.canShrink) {
            store(file, element, screen)
            return
        }
        lateinit var task: Deferred<Boolean>
        task = scope.async(start = CoroutineStart.LAZY) {
            val smaller = shrink(file, pixels) ?: file
            // The user has chosen again meanwhile.
            if (screen.shrinking[key] !== task) return@async true
            screen.shrinking -= key
            // An answer may have replaced the input.
            val field = inputsOf(screen).find { it.key == key } ?: return@async true
            store(smaller, field.element, screen)
        }
        screen.shrinking[key] = task
        task.start()
    }

    /** False if the file is too large. */
    private fun store(file: PickedFile?, element: Element, screen: Screen): Boolean {
        val limit = element["max-size"]?.toLongOrNull()
        if (file != null && limit != null && file.size > limit) {
            under(screen).errorMessage = "That file is too large. Choose one of at most ${sizeText(limit)}."
            return false
        }
        // Another file can have the same name.
        screen.drafts.remove(element.uid)
        if (file == null) screen.files.remove(element.uid) else screen.files[element.uid] = file
        enter(file?.name ?: initialValue(element), element, screen)
        return true
    }

    /** Runs an input's or a form's control after a change, unless another one follows within [delay]. */
    private fun schedule(element: Element, screen: Screen, delay: Duration) {
        val key = keyOf(element, screen)
        changes[element.uid]?.cancel()
        changes[element.uid] = scope.launch {
            delay(delay)
            val current = current(element, key, screen)
            // The new one may have been changed too, and then has a job of its own.
            if (current != null && (current.uid == element.uid || current.uid !in changes)) {
                perform(current, screen, replacesEarlier = true)
            }
            changes -= element.uid
        }
    }

    private fun keyOf(element: Element, screen: Screen): String? =
        if (element.tag == "form") element.id ?: "form" else inputsOf(screen).find { it.element.uid == element.uid }?.key

    /** What stands for an element now, if it sends a form that an answer has replaced meanwhile. */
    private fun current(element: Element, key: String?, screen: Screen): Element? {
        val isForm = element.tag == "form"
        if (!isForm && element["include"] != "form") return element
        val content = screen.content ?: return null
        content.first { it.uid == element.uid }?.let { return it }
        if (isForm) return content.first { it.tag == "form" && (it.id ?: "form") == key }
        return inputsOf(screen).find { it.key == key }?.element
    }

    /** Stores a suggestion that the user chose, and runs its control if it has one. */
    fun choose(option: Option, element: Element, screen: Screen) {
        if (isDisabled(element, screen)) return
        choices.remove(element.uid)?.let { changes.remove(it)?.cancel() }
        fillIn(option.value, element, screen)
        val control = element.controlOf(option) ?: return
        choices[element.uid] = control.uid
        schedule(control, screen, Duration.ZERO)
    }

    /** Stores a suggestion. That is no reason to ask for more of them. */
    private fun fillIn(value: String, element: Element, screen: Screen) {
        if (!element.fetchesSuggestions) return enter(value, element, screen)
        changes.remove(element.uid)?.cancel()
        keyOf(element, screen)?.let { screen.edited += it }
        screen.drafts[element.uid] = value
        val form = formFor("", element, screen)
        if (form?.request != null && form.trigger == Trigger.Change) schedule(form, screen, Duration.ZERO)
    }

    fun appear(element: Element, screen: Screen) {
        // It counts once it is no longer disabled.
        if (isDisabled(element, screen)) return
        if (screen.appeared.add(element.uid)) scope.launch { perform(element, screen) }
    }

    /** The time that [ScreenTimer.at] counts in. */
    fun now() = cache.now()

    private fun track(screen: Screen) = screen.timers.track(screen.content, cache.now(), components)

    /** How long until something on a screen is due. Null if nothing is, or if the user doesn't see the screen. */
    fun untilDue(screen: Screen): Duration? =
        if (screen === visibleScreen) screen.timers.untilDue(cache.now())?.milliseconds else null

    /** Runs what is due on a screen. */
    fun runDue(screen: Screen) {
        if (screen !== visibleScreen) return
        for (uid in screen.timers.takeDue(cache.now())) {
            val element = screen.content?.first { it.uid == uid } ?: continue
            scope.launch { perform(element, screen, isAutomatic = true) }
        }
    }

    /** One round of `trigger="every 5s"`. */
    fun poll(element: Element, screen: Screen) = scope.launch {
        if (under(screen) === visibleScreen) perform(element, screen)
    }

    // These change at once, since the UI reads the value back straight away. The job ends
    // when the screen they reveal is up to date.

    fun select(tab: String): Job {
        if (tabs.any { it.id == tab }) selectedTab = tab
        return scope.launch { settle() }
    }

    /** For native gestures: swiping back, or the back button. */
    fun setPath(path: List<Screen>, layer: Layer): Job = askToLeave(layer.path - path.toSet()) { layer.path = path }

    /** For native gestures: swiping a sheet down. */
    fun dismiss(over: Layer): Job =
        askToLeave(over.presented?.stack.orEmpty().flatMap { it.screens }) { over.presented = null }

    // Unsaved changes

    /** The question of a form with changes that would be lost with these screens. */
    fun guardQuestion(closing: List<Screen>): String? = closing.asReversed().firstNotNullOfOrNull { screen ->
        screen.content?.first { form ->
            form.tag == "form" && !form["guard"].isNullOrEmpty() && fields(form).any {
                it.key in screen.edited && !savesItself(it.element) &&
                    value(it.element, screen) != (screen.savedInput[it.key] ?: screen.loadedInput[it.key] ?: initialValue(it.element))
            }
        }?.get("guard")
    }

    /** A control with a `guard` asks what the forms that it may close ask, unless it has a question of its own. */
    private fun guarded(element: Element, screen: Screen): Element {
        val scope = element.guard
        if (scope == null || element.question != null) return element
        val question = guardQuestion(listOf(under(screen)) + closedBy(scope, screen)) ?: return element
        return element.with(element.attributes + mapOf("confirm" to question, "confirm-label" to "Discard", "role" to "destructive"))
    }

    /** Closes screens for the user, who is asked first if that loses anything. */
    private fun askToLeave(closing: List<Screen>, go: () -> Unit): Job {
        val question = guardQuestion(closing)
        val screen = visibleScreen
        if (question == null || screen == null) {
            go()
            return scope.launch { settle() }
        }
        val button = element("button", mapOf("label" to "Discard", "role" to "destructive", "confirm" to question))
        screen.leaving = button.uid to go
        screen.confirming = button
        return scope.launch { }
    }

    /** A form that was sent has nothing left to lose, except what the user changed since. */
    private fun markSaved(form: Element, sent: Map<String, String>, screen: Screen) {
        val saved = fields(form).filter { value(it.element, screen) == sent[it.key] }
        screen.edited -= saved.map { it.key }.toSet()
        screen.savedInput += saved.map { it.key to value(it.element, screen) }
    }

    // Running a control

    /** [isAutomatic] when it was not the user who did it. */
    suspend fun perform(
        element: Element, on: Screen, replacesEarlier: Boolean = false,
        isAutomatic: Boolean = element.trigger == Trigger.Appear || element.trigger is Trigger.Every,
    ) {
        // Its question was on the visible screen.
        val screen = accessory?.takeIf { it.content?.first { inside -> inside.uid == element.uid } != null } ?: on
        screen.leaving?.takeIf { it.first == element.uid }?.let { (_, go) ->
            screen.leaving = null
            go()
            return settle()
        }
        if (isDisabled(element, screen)) return
        fun tellUsed(control: Element = element) {
            if (!isAutomatic) tellUsed(element, control, screen)
        }
        element.close?.let {
            // Someone who has just answered its own question is not asked another.
            val closing = if (element.question == null) closedBy(it, screen) else emptyList()
            return askToLeave(closing) {
                tellUsed()
                close(it, screen)
            }.join()
        }
        if (element.isShared || element.copy != null || element.asksForPush) tellUsed()
        if (element.isShared) {
            val shared = Shared.of(element, screen.url)
            if (element["share-url"] != null && shared?.url == null) log("Not an address to share: ${element["share-url"]}")
            shared?.let(share)
            return
        }
        element.copy?.let {
            if (copy(it)) say(Message("Copied"))
            return
        }
        if (element.asksForPush) return askForPush(element, screen)

        var control = element
        // What has the values.
        var source = element
        val id = element["submit"]
        if (id != null) {
            source = formFor(id, element, screen) ?: return log("No form to submit: $id")
            if (source.isDisabled) return
            // Sending a form makes the request for its last change pointless.
            changes.remove(source.uid)?.cancel()
            if (element.request == null) control = source
        } else if (element["include"] == "form") {
            source = formFor("", element, screen) ?: element
        }
        val (method, address) = control.request ?: return

        if (control.isSignIn || control.open == OpenStyle.Browser) tellUsed(control)
        if (control.isSignIn) return startSignIn(address, control["callback"], screen.url, screen)
        if (control.open == OpenStyle.Browser) return leave(address, screen.url)
        var url = resolve(address, screen.url) ?: return log("Not on this server: $address")

        // While a form is filled in, the names of its files are enough.
        val withFiles = if (method == "GET" || (replacesEarlier && source.tag == "form")) emptyList()
        else sentFields(source).filter { it.element.tag == "file-field" }
        withFiles.firstNotNullOfOrNull { screen.shrinking[it.key] }?.let {
            return if (it.await()) perform(element, screen, replacesEarlier, isAutomatic) else Unit
        }

        val values = encodeForm(submitted(source, screen))
        if (method == "GET" && values.isNotEmpty()) {
            url = URI(url.toString().substringBefore('#') + (if (url.rawQuery == null) "?" else "&") + values)
        }

        val opensScreen = method == "GET" && (control.open != null || (control["target"] == null && control.tag != "option"))
        val reminds = element["remind"] != null
        if ((element.asksForLocation || reminds) && (opensScreen || !element.isRunByHand)) {
            return log("Only a control that the user runs, and that opens no screen with its request, can have `ask` or `remind`.")
        }
        if (opensScreen) {
            // A second tap while the first is still animating.
            if (under(screen) !== visibleScreen) return
            tellUsed(control)
            open(url, control.open ?: OpenStyle.Push, screen, element["loading-title"])
            return
        }

        // One that selects itself is never busy, so that the last of several taps counts.
        val guess = if (element.selectsItself && !replacesEarlier) {
            screen.guesses.start(screen.content?.first { it.uid == element.uid } ?: element)
        } else null
        if (guess == null) {
            if (!replacesEarlier && element.uid in screen.busy) return
            screen.busy += element.uid
        }
        tellUsed(control)
        var start = changeCount
        val shell = shellVersion
        val sent = inputsOf(screen).associate { it.key to value(it.element, screen) }
        try {
            // The server gets one change after the other, so that it ends with the last too.
            if (guess != null && method != "GET") {
                guess.turn()
                start = changeCount
            }
            val headers = mutableMapOf<String, String>()
            if (element.asksForLocation) {
                val isPrecise = element.asksForPreciseLocation
                headers["Hyper-Location"] = locate(isPrecise).header(isPrecise)
            }
            val reminder = if (reminds) Reminder.of(element, screen.url, cache.now()) else null
            if (reminds) {
                val permission = reminder?.let { reminders?.allow() } ?: ReminderPermission.Unavailable
                headers["Hyper-Reminder"] = permission.name.lowercase()
            }
            // Closed while the system was asking.
            if (headers.isNotEmpty() && layerOf(screen) == null) return
            fun report(fields: List<Part>, sent: Float) {
                scope.launch { if (element.uid in screen.busy) fields.forEach { screen.progress[it.uid] = sent } }
            }
            val parts = if (withFiles.isEmpty()) emptyList() else parts(source, screen)
            if (parts.any { it.upload != null }) {
                upload(parts, screen) { part, sent -> report(listOf(part), sent) }
                    ?.let { return apply(it, method, start, control, screen, sent = null) }
                // Closed while the files were on their way.
                if (layerOf(screen) == null) return
            }
            val body = when {
                method == "GET" -> null
                withFiles.isEmpty() -> RequestBody(FORM_TYPE, values)
                withFiles.all { it.element["upload"] != null } -> RequestBody(FORM_TYPE, encodeForm(parts.map { it.name to it.text.orEmpty() }))
                else -> multipart(parts) { sent -> report(parts.filter { it.text == null }, sent) }
            }
            val response = send(method, url, kind = "fragment", body, extra = headers)
            if (method != "GET" && response.status < 400) cache.invalidate(response.quotedList("cache-group-invalidation"), url)
            if (response.status < 400) parts.forEach { it.file?.reference = null }
            // Not for someone who has signed out meanwhile.
            if (response.status < 400 && shell == shellVersion) {
                if (reminder != null && headers["Hyper-Reminder"] == "granted") reminders?.set(reminder)
                element["forget"]?.let { reminders?.remove(it) }
            }
            if (id != null && method != "GET" && response.status < 400) markSaved(source, sent, screen)
            if (guess != null) {
                if (!screen.guesses.counts(guess, isSuccess = response.status < 400)) return
                if (response.status < 400) screen.content?.let { change(screen, screen.guesses.confirm(guess, it)) }
                screen.guesses.end(guess)
            }
            apply(response, method, start, control, screen, sent.takeIf { replacesEarlier })
            if (response.headers["hyper-ask"] == "push") {
                visibleScreen?.let { askForPush(Element("button", emptyMap(), emptyList(), ""), it) }
            }
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            val message = describe(e)
            // A failed poll will try again by itself, and suggestions only help.
            val isQuiet = control.trigger is Trigger.Every || control.fetchesSuggestions
            if (!isQuiet && (guess == null || screen.guesses.counts(guess, isSuccess = false))) under(screen).errorMessage = message
        } finally {
            if (guess != null) screen.guesses.end(guess) else screen.busy -= element.uid
            withFiles.forEach { screen.progress.remove(it.element.uid) }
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
            register(mayAsk = true)?.let { apply(it, "POST", start, element, screen, sent = null) }
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            under(screen).errorMessage = describe(e)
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
            val body = RequestBody(FORM_TYPE, encodeForm(listOfNotNull((token ?: old)?.let { "token" to it }, permission)))
            val response = send("POST", url, kind = "fragment", body = body)
            isDone = response.status < 400
            if (isDone) cache.invalidate(response.quotedList("cache-group-invalidation"), url)
            return response
        } finally {
            // It is sent again next time.
            if (!isDone && isSame()) pushToken = old
        }
    }

    /** [sent] is what the inputs held, if a change sent the request. */
    private suspend fun apply(
        response: Response, method: String, sentAt: Int, control: Element, screen: Screen, sent: Map<String, String>?,
    ) {
        val succeeded = response.status < 400
        val updates = mutableListOf<Element>()
        val content = mutableListOf<Element>()
        var newScreen: Element? = null
        val message = Message.of(response.headers["nav-message"])
        var isNothing = false
        val files = if (succeeded && sent == null) emptyMap() else filesOn(screen)
        Signal.of(response)?.let(signal)

        if (response.status == 413 && !response.isMarkup) throw TooLarge()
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

        val typed = sent?.let { typedSince(it, screen) }

        // 1. The control's own target, then out-of-band updates.
        val style = SwapStyle.of(control["swap"]) ?: SwapStyle.Outer
        val target = Target.of(control["target"], on = control)
        val empties = succeeded && (style == SwapStyle.Delete || (style == SwapStyle.Inner && method == "GET" && isNothing))
        if (target != null && (content.isNotEmpty() || empties)) {
            val swapped = screen.content?.swap(target, style, content)
            if (swapped != null) change(screen, swapped) else log("No target ${control["target"]} on ${screen.url}")
        }
        updates.forEach { applyEverywhere(it, typed?.newer.orEmpty()) }
        (liveScreens + screen).distinct().forEach(::track)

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
            val destination = control.open?.let { place(it, screen, response.url) } ?: under(screen)
            show(newScreen, destination, origin(response).copy(etag = null), start, isLoad = false)
        }

        if (typed != null) keep(typed, screen)
        keepFiles(files, screen)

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

    /** [newer] are the inputs that the user has changed since the request. They keep that. */
    private fun applyEverywhere(update: Element, newer: Set<Int>) {
        val setsValue = update.children.isEmpty() && update["swap"] == null && update["value"] != null
        val target = if (setsValue) Target.of(update["target"], on = update) else null
        for (screen in liveScreens + listOfNotNull(accessory)) {
            val input = target?.let { target -> screen.content?.first { target.matches(it) } }
            if (input != null && input.tag != "file-field" && input.uid !in newer) screen.drafts.remove(input.uid)
            screen.content?.apply(update)?.let { change(screen, it) }
        }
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
        val from = screen?.takeIf { layerOf(it) != null } ?.let(::under) ?: visibleScreen ?: return
        val start = changeCount
        try {
            val response = send("GET", url, kind = "fragment")
            if (response.status < 400) cache.invalidate(response.quotedList("cache-group-invalidation"), url)
            // A GET only because the way back is one. It changes things like a form.
            apply(response, "POST", start, element("sign-in", emptyMap()), from, sent = null)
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
        if (isPreview) {
            send("GET", url, kind = "screen")
            return
        }
        place(style, from, url, title)?.let { load(it) }
    }

    /** Makes room for a screen that opens from another one. Null if that one has closed. */
    private fun place(style: OpenStyle, opener: Screen, url: URI, title: String? = null): Screen? {
        val from = under(opener)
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
                if (from === shown) shown = null
                return from
            }
            OpenStyle.Browser -> return null
        }
        return destination
    }

    /** The screens that [close] would close. */
    private fun closedBy(scope: CloseScope, closer: Screen): List<Screen> {
        val from = under(closer)
        val layer = layerOf(from) ?: return emptyList()
        val all = layer.stack.flatMap { it.screens }
        val index = layer.path.indexOf(from)
        return when {
            scope == CloseScope.Root -> generateSequence(layer) { it.parent }.last().stack.flatMap { it.screens }.drop(1)
            scope == CloseScope.Screen && index >= 0 -> all.drop(index + 1)
            layer.parent != null -> all
            else -> emptyList()
        }
    }

    private fun close(scope: CloseScope, closer: Screen) {
        val from = under(closer)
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
        element.normalized(screen.drafts[element.uid] ?: initialValue(element))

    private fun initialValue(element: Element): String =
        element.normalized(element["value"] ?: inputs[element.tag]?.invoke(element).orEmpty())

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

    /** Those with a value to send. As in HTML, a disabled input has none. */
    private fun sentFields(root: Element) = fields(root).filter { !it.element.isDisabled }

    private fun inputsOf(screen: Screen) = screen.content?.let { fields(it) }.orEmpty()

    /** Input that an answer must not replace. [uids] are the inputs from before the answer. */
    private class Typed(val uids: Set<Int>, val newer: Set<Int>, val values: Map<String, Value>) {
        class Value(val value: String, val isNewer: Boolean)
    }

    /** What is newer than the request, and passwords, which no answer repeats. */
    private fun typedSince(sent: Map<String, String>, screen: Screen): Typed {
        val inputs = inputsOf(screen)
        val values = inputs.associate { it.key to Typed.Value(value(it.element, screen), value(it.element, screen) != sent[it.key]) }
        val kept = inputs.filter { it.element["kind"] == "password" || values.getValue(it.key).isNewer }.map { it.key }
        val newer = inputs.filter { values.getValue(it.key).isNewer }.mapTo(mutableSetOf()) { it.element.uid }
        return Typed(inputs.mapTo(mutableSetOf()) { it.element.uid }, newer, values.filterKeys { it in kept })
    }

    private fun keep(typed: Typed, screen: Screen) {
        for ((element, key) in inputsOf(screen).map { it.element to it.key }) {
            val old = typed.values[key] ?: continue
            if (element.uid in typed.uids || element.tag == "hidden") continue
            if (old.isNewer || element["value"] == null) screen.drafts[element.uid] = old.value
        }
    }

    private fun filesOn(screen: Screen): Map<String, PickedFile> = if (screen.files.isEmpty()) emptyMap() else
        inputsOf(screen).mapNotNull { field -> screen.files[field.element.uid]?.let { field.key to it } }.toMap()

    /** No answer brings a file back, so it stays chosen when markup replaces its input. */
    private fun keepFiles(files: Map<String, PickedFile>, screen: Screen) {
        if (files.isEmpty() && screen.files.isEmpty()) return
        val kept = inputsOf(screen).filter { it.element.tag == "file-field" }
            .mapNotNull { field -> (screen.files[field.element.uid] ?: files[field.key])?.let { field.element.uid to it } }.toMap()
        screen.files.keys.retainAll(kept.keys)
        screen.files += kept
        screen.drafts += kept.mapValues { it.value.name }
    }

    private fun parts(source: Element, screen: Screen): List<Part> = sentFields(source).flatMap { field ->
        val (element, name) = field.element to field.name
        val uid = element.uid
        if (element.tag == "file-field") listOfNotNull(screen.files[uid]).map { Part(name, null, it, element["upload"], uid) }
        else element.sentAs(name, value(element, screen)).map { (name, value) -> Part(name, value, null, null, uid) }
    }

    /**
     * Sends files to where the server wants them, and puts what it calls them in their place.
     * Returns the server's answer if that is something else, such as an error in the form.
     */
    private suspend fun upload(parts: List<Part>, screen: Screen, onProgress: (Part, Float) -> Unit): Response? {
        for (part in parts) {
            val file = part.file ?: continue
            val address = part.upload ?: continue
            if (file.reference == null) {
                val url = resolve(address, screen.url) ?: throw UploadException(IOException("Not on this server: $address"))
                val about = encodeForm(listOf("name" to file.name, "type" to file.type, "size" to "${file.size}"))
                val response = send("POST", url, kind = "upload", RequestBody(FORM_TYPE, about))
                if (response.body.isEmpty()) throw UploadException(IOException("Status ${response.status}"))
                val root = document(response)
                if (root.tag != "upload") return response
                val upload = parseUpload(root, response.url, file.type)
                val status = try {
                    uploader.send(upload, file) { onProgress(part, it) }
                } catch (e: CancellationException) {
                    throw e
                } catch (e: Exception) {
                    tell(HyperEvent.Kind.Failure, upload.url, "PUT")
                    throw UploadException(e)
                }
                if (status !in 200..299) {
                    tell(HyperEvent.Kind.Failure, upload.url, "PUT", status)
                    throw UploadException(IOException("Status $status"))
                }
                file.reference = upload.reference
            }
            part.text = file.reference
        }
        return null
    }

    private fun submitted(control: Element, screen: Screen): List<Pair<String, String>> =
        sentFields(if (control.tag == "form") control else control.with(children = emptyList()))
            .flatMap { it.element.sentAs(it.name, value(it.element, screen)) }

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

    private suspend fun send(
        method: String, url: URI, kind: String, body: RequestBody? = null, etag: String? = null,
        extra: Map<String, String> = emptyMap(),
    ): Response {
        val response = try {
            exchange(method, url, kind, body, etag, extra)
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            tell(HyperEvent.Kind.Failure, url, method)
            throw e
        }
        if (response.status >= 400) tell(HyperEvent.Kind.Failure, url, method, response.status)
        return response
    }

    private suspend fun exchange(method: String, url: URI, kind: String, body: RequestBody?, etag: String?, extra: Map<String, String>): Response {
        val headers = buildMap {
            put("Accept", MIME_TYPE)
            put("Hyper-Request", kind)
            put("Hyper-Platform", "android")
            put("Hyper-Catalogs", catalogs)
            putAll(device().headers("android", canPush = push != null, canRemind = reminders != null))
            pushToken?.takeIf { method != "GET" && it.all { char -> char in '!'..'~' } }?.let { put("Hyper-Push-Token", it) }
            putAll(extra)
            if (etag != null) put("If-None-Match", etag)
            if (body != null) put("Content-Type", body.type)
        }
        suspend fun send(token: String?): Response {
            sentToken = token != null
            val all = if (token == null) headers else headers + ("Authorization" to "Bearer $token")
            return try {
                transport.send(Request(method, url, all, body?.text, body?.bytes, body?.onProgress))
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
        if (token == null && cache.hasToken) forgetUser()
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
        if (!response.isMarkup) {
            val error = IOException("Status ${response.status}, without markup")
            // A page that isn't from this server, such as a hotel's sign-in page.
            throw unusable(response, if (response.status < 400) Outage(error) else error)
        }
        return try {
            Element.parse(response.body)
        } catch (e: ProtocolException) {
            throw unusable(response, e)
        }
    }

    private val Response.isMarkup get() = headers["content-type"]?.substringBefore(';')?.trim() == MIME_TYPE

    private class TooLarge : Exception()

    /** The server can't be reached, or can't do its work now. */
    private class Outage(override val cause: Exception? = null) : Exception(cause)

    private fun describe(error: Exception): String {
        log((error.cause ?: error).toString())
        return when {
            error is ProtocolException && isDebug -> error.message.orEmpty()
            error is Outage && error.cause is IOException ->
                "Can't reach the server. Check your connection and try again."
            error is UploadException -> "The file could not be uploaded. Please try again."
            error is TooLarge -> "That is too large to send."
            else -> "Something went wrong. Please try again."
        }
    }
}
