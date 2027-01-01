package dev.hypernative.ui

import android.text.format.DateUtils
import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.calculateEndPadding
import androidx.compose.foundation.layout.calculateStartPadding
import androidx.compose.foundation.layout.consumeWindowInsets
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.windowInsetsTopHeight
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.BottomAppBar
import androidx.compose.material3.BottomAppBarDefaults
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.ExtendedFloatingActionButton
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.LargeTopAppBar
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Scaffold
import androidx.compose.material3.SnackbarHost
import androidx.compose.material3.SnackbarHostState
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TextField
import androidx.compose.material3.TextFieldDefaults
import androidx.compose.material3.TopAppBar
import androidx.compose.material3.TopAppBarDefaults
import androidx.compose.material3.contentColorFor
import androidx.compose.material3.pulltorefresh.PullToRefreshBox
import androidx.compose.material3.pulltorefresh.PullToRefreshDefaults.Indicator
import androidx.compose.material3.pulltorefresh.rememberPullToRefreshState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.input.nestedscroll.nestedScroll
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.semantics.disabled
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import dev.hypernative.core.Element
import dev.hypernative.core.Layer
import dev.hypernative.core.Screen
import dev.hypernative.core.drawn
import dev.hypernative.core.hidesBar
import dev.hypernative.core.question
import dev.hypernative.core.reachesTop

@OptIn(ExperimentalMaterial3Api::class)
@Composable
internal fun ScreenView(screen: Screen, layer: Layer) {
    val session = LocalSession.current
    val app = session.app
    val content = screen.content
    val items = content?.children.orEmpty().filter { it.tag == "toolbar" }.flatMap { it.children }.drawn()
    fun placed(vararg placements: String) = items.filter { (it["placement"] ?: "primary") in placements }

    val hidesBar = content?.hidesBar == true
    val reachesTop = content?.reachesTop == true
    // A large title would push a picture down.
    val isLarge = content?.get("title-display") == "large" && !reachesTop
    val scrolling =
        if (isLarge) TopAppBarDefaults.exitUntilCollapsedScrollBehavior() else TopAppBarDefaults.pinnedScrollBehavior()
    val list = rememberLazyListState()
    var barHeight by remember { mutableIntStateOf(0) }
    val isOverPicture by remember(reachesTop) {
        derivedStateOf {
            val picture = list.layoutInfo.visibleItemsInfo.firstOrNull()
            reachesTop && (picture == null || (picture.index == 0 && picture.offset + picture.size > barHeight))
        }
    }
    val bar = LocalHyperTheme.current
    val isScrolledPast = reachesTop && !isOverPicture
    val barColor = when {
        isOverPicture -> Color.Transparent
        isScrolledPast -> bar.bar ?: MaterialTheme.colorScheme.surfaceContainerLow
        else -> bar.bar ?: Color.Transparent
    }
    // On a picture, the color is drawn around the bar once it has scrolled away.
    val colors = topBarColors().run {
        if (reachesTop) copy(containerColor = Color.Transparent, scrolledContainerColor = Color.Transparent) else this
    }
    val insets = if (layer.style == Layer.Style.Sheet) WindowInsets(0) else TopAppBarDefaults.windowInsets

    val title: @Composable () -> Unit = {
        val custom = placed("title")
        // The buttons can be read on a picture, but not the title.
        if (custom.isNotEmpty()) OnBar { Elements(custom, screen) } else if (!isOverPicture) Text(screen.title)
    }
    val navigation: @Composable () -> Unit = {
        val leading = placed("cancel", "leading")
        when {
            leading.isNotEmpty() -> leading.forEach {
                OnPicture(isOverPicture) { ToolbarButton(it, screen, closes = it["placement"] == "cancel") }
            }
            screen in layer.path -> OnPicture(isOverPicture) {
                IconButton(onClick = { app.setPath(layer.path.takeWhile { it !== screen }, layer) }) {
                    Icon(session.registry.icons.getValue("back"), contentDescription = "Back")
                }
            }
        }
    }
    val actions: @Composable RowScope.() -> Unit = {
        placed("primary", "confirm").forEach { OnPicture(isOverPicture) { ToolbarButton(it, screen) } }
        val secondary = placed("secondary")
        if (secondary.isNotEmpty()) {
            OnPicture(isOverPicture) { OverflowMenu("More", session.registry.icons.getValue("more"), secondary, screen) }
        }
    }

    // Before the native gesture, which would move the screen away first.
    BackHandler(enabled = screen in layer.path && app.guardQuestion(listOf(screen)) != null) {
        app.setPath(layer.path.takeWhile { it !== screen }, layer)
    }

    // What is under the status bar is then not the bar.
    if (hidesBar && bar.bar != null) StatusBar(MaterialTheme.colorScheme.surfaceContainerLow)

    val refreshing = rememberPullToRefreshState()
    val snackbar = remember { SnackbarHostState() }
    LaunchedEffect(screen.errorMessage) {
        screen.errorMessage?.let {
            snackbar.showSnackbar(it)
            screen.errorMessage = null
        }
    }
    AppMessage(app, screen, snackbar)
    DueControls(app, screen)

    // One main action floats, as Android's own apps have it. Anything more needs a bar.
    val bottom = placed("bottom")
    val floating = bottom.singleOrNull()?.takeIf { it["style"] == "primary" }

    val floats = placed("floating")
    val pinned = placed("pinned")
    val hasMainActions = floats.isNotEmpty() || pinned.isNotEmpty()

    Scaffold(
        modifier = Modifier.nestedScroll(scrolling.nestedScrollConnection),
        // Opaque, since the back gesture shows two screens at once.
        containerColor = MaterialTheme.colorScheme.surfaceContainerLow,
        topBar = {
            // Without a bar, only what passes under the status bar gets something behind it.
            if (hidesBar && reachesTop) {
                Spacer(
                    Modifier.fillMaxWidth().windowInsetsTopHeight(insets)
                        .background(if (isScrolledPast) MaterialTheme.colorScheme.surfaceContainerLow else Color.Transparent)
                        .onSizeChanged { barHeight = it.height },
                )
            }
            if (!hidesBar) Column(Modifier.background(barColor).onSizeChanged { barHeight = it.height }) {
                if (isLarge) {
                    LargeTopAppBar(title, Modifier, navigation, actions, windowInsets = insets, colors = colors, scrollBehavior = scrolling)
                } else {
                    TopAppBar(title, Modifier, navigation, actions, windowInsets = insets, colors = colors, scrollBehavior = scrolling)
                }
                content?.children?.find { it.tag == "search" }?.let { SearchField(Node(it, screen, session)) }
            }
        },
        bottomBar = {
            val bottomBar: (@Composable () -> Unit)? = if (bottom.isEmpty() || floating != null) null else {
                {
                    val container = bar.bar ?: BottomAppBarDefaults.containerColor
                    BottomAppBar(containerColor = container, contentColor = bar.barContent ?: contentColorFor(container)) {
                        bottom.forEach { ToolbarButton(it, screen) }
                    }
                }
            }
            if (hasMainActions) PinnedActions(pinned, screen, bottomBar) else bottomBar?.invoke()
        },
        floatingActionButton = {
            if (floats.isNotEmpty()) {
                FloatingActions(floats + listOfNotNull(floating), screen)
            } else if (floating != null) {
                val node = Node(floating, screen, session)
                // It has no disabled state of its own.
                val state = if (node.isDisabled) Modifier.dimmed(true).semantics { disabled() } else Modifier
                ExtendedFloatingActionButton(onClick = node::perform, state) {
                    node.icon("icon")?.let { Icon(it, contentDescription = null, Modifier.padding(end = 12.dp)) }
                    Text(node.string("label").orEmpty())
                }
            }
        },
        snackbarHost = { SnackbarHost(snackbar) { MessageView(it) } },
    ) { padding ->
        val direction = LocalLayoutDirection.current
        val top = if (reachesTop) padding.calculateTopPadding() else 0.dp
        val inner = PaddingValues(
            padding.calculateStartPadding(direction), padding.calculateTopPadding() - top,
            padding.calculateEndPadding(direction), padding.calculateBottomPadding(),
        )
        Column(Modifier.fillMaxSize().padding(inner).then(if (hasMainActions) Modifier.consumeWindowInsets(inner) else Modifier).imePadding()) {
            screen.outdatedSince?.let { Box(Modifier.padding(top = top)) { OutdatedNotice(it) } }
            val phase = screen.phase
            when {
                content != null -> PullToRefreshBox(
                    isRefreshing = screen.isRefreshing, onRefresh = { app.refresh(screen) }, Modifier.fillMaxSize(), refreshing,
                    indicator = {
                        Indicator(refreshing, screen.isRefreshing, Modifier.align(Alignment.TopCenter).padding(top = top))
                    },
                ) {
                    CompositionLocalProvider(LocalBottomSpace provides 16.dp + 72.dp * (floats.size + if (floating != null) 1 else 0)) {
                        ListView(content.children, screen, list, reachesTop)
                    }
                }
                phase is Screen.Phase.Failed -> LoadFailure(phase.message) { app.refresh(screen) }
                else -> Loading()
            }
        }
    }

    screen.confirming?.let { element ->
        val question = element.question ?: return@let
        AlertDialog(
            onDismissRequest = { screen.confirming = null },
            title = { Text(question.title) },
            text = question.message?.let { { Text(it) } },
            confirmButton = {
                TextButton(onClick = { app.confirm(element, screen) }) {
                    val isDestructive = element["role"] == "destructive"
                    Text(question.button, color = if (isDestructive) MaterialTheme.colorScheme.error else Color.Unspecified)
                }
            },
            dismissButton = { TextButton(onClick = { screen.confirming = null }) { Text("Cancel") } },
        )
    }
}

/** Gives a button something behind it while it is on a picture. */
@Composable
private fun OnPicture(isOver: Boolean, button: @Composable () -> Unit) {
    val color = (LocalHyperTheme.current.bar ?: MaterialTheme.colorScheme.surface).copy(alpha = if (isOver) 0.85f else 0f)
    Box(Modifier.background(color, CircleShape)) { button() }
}

/** Says that a screen is old, because the server can't be reached. */
@Composable
private fun OutdatedNotice(since: Long) {
    val isToday = DateUtils.isToday(since)
    val flags = DateUtils.FORMAT_SHOW_TIME or if (isToday) 0 else DateUtils.FORMAT_SHOW_DATE or DateUtils.FORMAT_ABBREV_MONTH
    val time = DateUtils.formatDateTime(LocalContext.current, since, flags)
    Text(
        "Can't reach the server. Showing what was here at $time.",
        Modifier.fillMaxWidth().background(MaterialTheme.colorScheme.surfaceContainerHigh)
            .padding(horizontal = 16.dp, vertical = 8.dp),
        style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant,
        textAlign = TextAlign.Center,
    )
}

@Composable
private fun SearchField(node: Node) {
    val focus = LocalFocusManager.current
    val icons = LocalSession.current.registry.icons
    TextField(
        value = node.value,
        onValueChange = { node.enter(it, delay = Node.typingDelay) },
        modifier = Modifier.fillMaxWidth().padding(start = 16.dp, end = 16.dp, bottom = 8.dp),
        placeholder = { Text(node.string("placeholder").orEmpty()) },
        leadingIcon = { Icon(icons.getValue("search"), contentDescription = null) },
        trailingIcon = {
            if (node.value.isNotEmpty()) {
                IconButton(onClick = { node.value = "" }, enabled = !node.isDisabled) {
                    Icon(icons.getValue("close"), contentDescription = "Clear search")
                }
            }
        },
        enabled = !node.isDisabled,
        singleLine = true,
        shape = CircleShape,
        keyboardOptions = KeyboardOptions(imeAction = ImeAction.Search),
        keyboardActions = KeyboardActions(onSearch = { focus.clearFocus() }),
        colors = TextFieldDefaults.colors(
            focusedIndicatorColor = Color.Transparent, unfocusedIndicatorColor = Color.Transparent,
            disabledIndicatorColor = Color.Transparent,
            focusedContainerColor = MaterialTheme.colorScheme.surfaceContainerHigh,
            unfocusedContainerColor = MaterialTheme.colorScheme.surfaceContainerHigh,
        ),
    )
}
