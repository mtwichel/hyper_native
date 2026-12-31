package dev.hypernative.ui

import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.content.pm.ApplicationInfo
import android.os.Bundle
import android.os.SystemClock
import android.util.Log
import androidx.activity.compose.BackHandler
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts.RequestMultiplePermissions
import androidx.compose.animation.ContentTransform
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInHorizontally
import androidx.compose.animation.slideOutHorizontally
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.consumeWindowInsets
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.navigationBars
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.material3.Badge
import androidx.compose.material3.BadgedBox
import androidx.compose.material3.Button
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.NavigationBar
import androidx.compose.material3.NavigationBarItem
import androidx.compose.material3.SheetValue
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.SideEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveableStateHolder
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.luminance
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import androidx.compose.ui.window.DialogWindowProvider
import androidx.core.net.toUri
import androidx.core.view.WindowCompat
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.SavedStateHandle
import androidx.lifecycle.ViewModel
import androidx.lifecycle.compose.LifecycleEventEffect
import androidx.lifecycle.createSavedStateHandle
import androidx.lifecycle.viewModelScope
import androidx.lifecycle.viewmodel.compose.viewModel
import androidx.navigation3.runtime.NavEntry
import androidx.navigation3.ui.NavDisplay
import dev.hypernative.core.CookieJar
import dev.hypernative.core.Device
import dev.hypernative.core.HttpTransport
import dev.hypernative.core.HyperApp
import dev.hypernative.core.Layer
import dev.hypernative.core.ScreenCache
import dev.hypernative.core.Shared
import dev.hypernative.core.Signal
import dev.hypernative.core.Transport
import java.net.URI
import kotlin.time.Duration.Companion.milliseconds
import kotlinx.coroutines.launch

/**
 * Keeps every live screen when the activity is recreated, such as on rotation. [state] outlives
 * the process, so the user returns to the same place after Android ends the app.
 */
private class HyperViewModel(
    url: String,
    registry: Registry,
    transport: Transport,
    token: (suspend (Boolean) -> String?)?,
    push: (suspend (Boolean) -> String?)?,
    isDebug: Boolean,
    cache: ScreenCache,
    schemes: Set<String>,
    copy: (String) -> Boolean,
    device: () -> Device,
    private val sounds: Sounds,
    context: Context,
    val permissions: Permissions,
    reminders: Boolean,
    state: SavedStateHandle,
) : ViewModel() {
    var openExternally: (URI) -> Boolean = { false }
    var share: (Shared) -> Unit = {}
    var openSignIn: (URI) -> Unit = {}
    var vibrate: (Signal.Haptic) -> Unit = {}
    private var leftAt: Long? = null

    val session = Session(
        HyperApp(
            home = URI(url), transport = transport, inputs = registry.inputs, catalogs = registry.catalogs,
            scope = viewModelScope, isDebug = isDebug, log = { Log.w("HyperNative", it) },
            openExternally = { openExternally(it) }, saved = state.get<Bundle>("app")?.getString("xml"),
            token = token, push = push, cache = cache, schemes = schemes, share = { share(it) }, copy = copy,
            signIn = { page -> signIn(page) { openSignIn(it) } }, device = device,
            signal = { signal ->
                signal.haptic?.let { vibrate(it) }
                signal.sound?.let(sounds::play)
            },
            locate = Locator(context, permissions)::locate,
            reminders = if (reminders) SystemReminders(context, permissions) else null,
        ),
        registry,
        isDebug,
    )

    init {
        session.app.components = registry.components.keys
        state.setSavedStateProvider("app") { Bundle().apply { putString("xml", session.app.save()) } }
        start()
    }

    fun start() = viewModelScope.launch { session.app.start() }

    override fun onCleared() = sounds.release()

    fun leave() {
        leftAt = SystemClock.elapsedRealtime()
    }

    fun comeBack() {
        leftAt?.let { session.app.comeBack((SystemClock.elapsedRealtime() - it).milliseconds) }
        leftAt = null
    }
}

/**
 * A whole app, driven by the server at [url]. Theme it with a `MaterialTheme` around it.
 * The page is `surfaceContainerLow`. A row is `surfaceContainerLowest`, or `surfaceContainerHigh` when
 * `surface` is dark. The accent is `primary`. The server can replace some of these colors.
 *
 * [token] is for signing in with a library such as Firebase or Supabase. It returns the token
 * to send as `Authorization: Bearer`, or null when nobody is signed in. `isRejected` is true
 * after a 401: then get a new one, even if the old one looks valid. Runs on the main thread.
 *
 * [push] is for notifications. It returns the token that the server needs to send this device one, or null
 * without the user's permission. Only when `mayAsk` is true may it ask the user for that.
 *
 * [reminders] lets the server have the device remind the user, for which the app's manifest needs some lines.
 *
 * [controller] opens links from outside the app.
 *
 * Cookies need nothing. The default [transport] keeps them in `CookieJar.shared`.
 *
 * [schemes] is what `open="browser"` may open besides `http` and `https`, such as `setOf("mailto", "webcal")`.
 */
@Composable
fun HyperView(
    url: String,
    registry: Registry,
    token: (suspend (isRejected: Boolean) -> String?)? = null,
    transport: Transport? = null,
    schemes: Set<String> = emptySet(),
    controller: HyperController? = null,
    push: (suspend (mayAsk: Boolean) -> String?)? = null,
    reminders: Boolean = false,
) {
    val context = LocalContext.current
    // The app's own setting, since a published library is always a release build.
    val isDebug = context.applicationInfo.flags and ApplicationInfo.FLAG_DEBUGGABLE != 0
    val model = viewModel(key = url) {
        val sender = transport ?: HttpTransport(CookieJar.shared(context.applicationContext))
        val cache = ScreenCache.shared(context.applicationContext, url)
        HyperViewModel(
            url, registry, sender, token, push, isDebug, cache, schemes, copier(context.applicationContext),
            Device.reader(context.applicationContext), Sounds(context.applicationContext, registry.sounds),
            context.applicationContext, Permissions(context.applicationContext), reminders, createSavedStateHandle(),
        )
    }
    // The newest one, since the first may hold on to an activity that has gone.
    model.session.app.token = token
    model.session.app.push = push
    model.openExternally = {
        try {
            context.startActivity(Intent(Intent.ACTION_VIEW, it.toString().toUri()))
            true
        } catch (_: ActivityNotFoundException) {
            false
        } catch (_: SecurityException) {
            // Such as an app that keeps it to itself.
            false
        }
    }
    model.share = { share(context, it) }
    model.openSignIn = { openSignIn(context, it) }
    val view = LocalView.current
    model.vibrate = { view.give(it) }
    val permissions = rememberLauncherForActivityResult(RequestMultiplePermissions()) { model.permissions.answered() }
    model.permissions.ask = { permissions.launch(it) }

    LifecycleEventEffect(Lifecycle.Event.ON_STOP) { model.leave() }
    LifecycleEventEffect(Lifecycle.Event.ON_START) { model.comeBack() }

    val app = model.session.app
    DisposableEffect(controller, app) {
        controller?.attach(app)
        onDispose { controller?.detach(app) }
    }
    CompositionLocalProvider(LocalSession provides model.session) {
        ServerColors(app.theme) {
            Surface(Modifier.fillMaxSize(), color = MaterialTheme.colorScheme.surfaceContainerLow) {
                val single = app.single
                val error = app.shellError
                when {
                    single != null -> LayerView(single)
                    app.tabs.isNotEmpty() -> Tabs(app)
                    error != null -> LoadFailure(error) { model.start() }
                    else -> Loading()
                }
            }
        }
    }
}

@Composable
private fun Tabs(app: HyperApp) {
    val tab = app.tabs.find { it.id == app.selectedTab } ?: return
    // As usual on Android, back from another tab's first screen returns to the first tab.
    BackHandler(enabled = tab !== app.tabs.first()) { app.select(app.tabs.first().id) }

    // Keeps scroll positions in the tabs that are not showing.
    val saved = rememberSaveableStateHolder()
    Column {
        Box(Modifier.weight(1f).consumeWindowInsets(WindowInsets.navigationBars)) {
            saved.SaveableStateProvider(tab.id) { key(tab.id) { LayerView(tab.layer) } }
        }
        NavigationBar {
            for (each in app.tabs) {
                val title = each.element["title"].orEmpty()
                NavigationBarItem(
                    selected = each === tab,
                    onClick = {
                        // Tapping the current tab goes back to its start.
                        if (each === tab) app.setPath(emptyList(), each.layer) else app.select(each.id)
                    },
                    icon = {
                        val icons = LocalSession.current.registry.icons
                        BadgedBox(badge = { each.element["badge"]?.let { Badge { Text(it) } } }) {
                            Icon(icons[each.element["icon"]] ?: icons.getValue("question"), contentDescription = null)
                        }
                    },
                    label = { Text(title) },
                )
            }
        }
    }
}

/** A short slide with a fade, as Android moves between screens. The back gesture has its own. */
private fun slide(forward: Boolean): ContentTransform {
    fun shift(width: Int) = if (forward) width / 5 else -width / 5
    return (slideInHorizontally { shift(it) } + fadeIn()) togetherWith (slideOutHorizontally { -shift(it) } + fadeOut())
}

@Composable
internal fun LayerView(layer: Layer) {
    val app = LocalSession.current.app
    NavDisplay(
        backStack = layer.screens,
        onBack = { app.setPath(layer.path.dropLast(1), layer) },
        transitionSpec = { slide(forward = true) },
        popTransitionSpec = { slide(forward = false) },
        entryProvider = { screen ->
            NavEntry(screen, contentKey = screen.key) { ScreenView(screen, layer) }
        },
    )
    Presented(layer)
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun Presented(layer: Layer) {
    val app = LocalSession.current.app
    // Stays a moment longer than `presented`, so that a sheet the server closes slides away.
    var shown by remember { mutableStateOf<Layer?>(null) }
    val presented = layer.presented
    val sheet = shown ?: presented ?: return
    fun dismiss() {
        if (layer.presented === sheet) app.dismiss(over = layer)
    }
    // A sheet that asks first comes back up.
    fun mayHide(): Boolean {
        if (layer.presented !== sheet || app.guardQuestion(sheet.stack.flatMap { it.screens }) == null) return true
        if (app.visibleScreen?.confirming == null) dismiss()
        return false
    }

    key(sheet.root.key) {
        if (sheet.style == Layer.Style.Cover) {
            LaunchedEffect(presented) { shown = presented }
            Dialog(
                onDismissRequest = ::dismiss,
                properties = DialogProperties(usePlatformDefaultWidth = false, decorFitsSystemWindows = false),
            ) {
                val background = MaterialTheme.colorScheme.surfaceContainerLow
                // A dialog has a window of its own, which knows nothing of the activity's bars.
                val view = LocalView.current
                SideEffect {
                    val window = (view.parent as? DialogWindowProvider)?.window ?: return@SideEffect
                    WindowCompat.getInsetsController(window, view).run {
                        isAppearanceLightStatusBars = background.luminance() > 0.5f
                        isAppearanceLightNavigationBars = background.luminance() > 0.5f
                    }
                }
                Surface(Modifier.fillMaxSize(), color = background) { LayerView(sheet) }
            }
        } else {
            val state = rememberModalBottomSheetState(
                skipPartiallyExpanded = true, confirmValueChange = { it != SheetValue.Hidden || mayHide() },
            )
            LaunchedEffect(presented) {
                if (presented !== sheet) state.hide()
                shown = presented
            }
            ModalBottomSheet(
                onDismissRequest = ::dismiss,
                sheetState = state,
                containerColor = MaterialTheme.colorScheme.surfaceContainerLow,
            ) {
                Box(Modifier.fillMaxHeight(0.94f)) { LayerView(sheet) }
            }
        }
    }
}

@Composable
internal fun Loading() {
    Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) { CircularProgressIndicator() }
}

@Composable
internal fun LoadFailure(message: String, retry: () -> Unit) {
    Column(
        Modifier.fillMaxSize().padding(32.dp),
        verticalArrangement = Arrangement.spacedBy(12.dp, Alignment.CenterVertically),
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        Text("Couldn't load this", style = MaterialTheme.typography.titleLarge)
        Text(message, textAlign = TextAlign.Center, color = MaterialTheme.colorScheme.onSurfaceVariant)
        Button(onClick = retry) { Text("Try again") }
    }
}
