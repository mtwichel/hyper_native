package dev.hypernative.ui

import android.text.format.DateUtils
import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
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
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.input.nestedscroll.nestedScroll
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.semantics.disabled
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import dev.hypernative.core.Element
import dev.hypernative.core.Layer
import dev.hypernative.core.Screen
import dev.hypernative.core.question
import dev.hypernative.core.drawn
import dev.hypernative.core.holdsList

@OptIn(ExperimentalMaterial3Api::class)
@Composable
internal fun ScreenView(screen: Screen, layer: Layer) {
    val session = LocalSession.current
    val app = session.app
    val content = screen.content
    val items = content?.children.orEmpty().filter { it.tag == "toolbar" }.flatMap { it.children }.drawn()
    fun placed(vararg placements: String) = items.filter { (it["placement"] ?: "primary") in placements }

    val isLarge = content?.get("title-display") == "large"
    val scrolling =
        if (isLarge) TopAppBarDefaults.exitUntilCollapsedScrollBehavior() else TopAppBarDefaults.pinnedScrollBehavior()
    val bar = LocalHyperTheme.current
    val colors = topBarColors()
    val insets = if (layer.style == Layer.Style.Sheet) WindowInsets(0) else TopAppBarDefaults.windowInsets

    val title: @Composable () -> Unit = {
        val custom = placed("title")
        if (custom.isEmpty()) Text(screen.title) else OnBar { Elements(custom, screen) }
    }
    val navigation: @Composable () -> Unit = {
        val leading = placed("cancel", "leading")
        when {
            leading.isNotEmpty() -> leading.forEach { ToolbarButton(it, screen, closes = it["placement"] == "cancel") }
            screen in layer.path -> IconButton(onClick = { app.setPath(layer.path.takeWhile { it !== screen }, layer) }) {
                Icon(session.registry.icons.getValue("back"), contentDescription = "Back")
            }
        }
    }
    val actions: @Composable RowScope.() -> Unit = {
        placed("primary", "confirm").forEach { ToolbarButton(it, screen) }
        val secondary = placed("secondary")
        if (secondary.isNotEmpty()) OverflowMenu("More", session.registry.icons.getValue("more"), secondary, screen)
    }

    // Before the native gesture, which would move the screen away first.
    BackHandler(enabled = screen in layer.path && app.guardQuestion(listOf(screen)) != null) {
        app.setPath(layer.path.takeWhile { it !== screen }, layer)
    }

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

    Scaffold(
        modifier = Modifier.nestedScroll(scrolling.nestedScrollConnection),
        // Opaque, since the back gesture shows two screens at once.
        containerColor = MaterialTheme.colorScheme.surfaceContainerLow,
        topBar = {
            Column(Modifier.background(bar.bar ?: Color.Transparent)) {
                if (isLarge) {
                    LargeTopAppBar(title, Modifier, navigation, actions, windowInsets = insets, colors = colors, scrollBehavior = scrolling)
                } else {
                    TopAppBar(title, Modifier, navigation, actions, windowInsets = insets, colors = colors, scrollBehavior = scrolling)
                }
                content?.children?.find { it.tag == "search" }?.let { SearchField(Node(it, screen, session)) }
            }
        },
        bottomBar = {
            if (bottom.isNotEmpty() && floating == null) {
                val container = bar.bar ?: BottomAppBarDefaults.containerColor
                BottomAppBar(containerColor = container, contentColor = bar.barContent ?: contentColorFor(container)) {
                    bottom.forEach { ToolbarButton(it, screen) }
                }
            }
        },
        floatingActionButton = {
            if (floating != null) {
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
        Column(Modifier.fillMaxSize().padding(padding).imePadding()) {
            screen.outdatedSince?.let { OutdatedNotice(it) }
            val phase = screen.phase
            when {
                content != null -> PullToRefreshBox(
                    isRefreshing = screen.isRefreshing, onRefresh = { app.refresh(screen) }, Modifier.fillMaxSize(),
                ) {
                    ScreenBody(content, screen, bottomSpace = if (floating != null) 88.dp else 16.dp)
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
private fun ScreenBody(content: Element, screen: Screen, bottomSpace: Dp) {
    val body = content.children
    val drawn = body.drawn()
    val hasOwnGrid = LocalSession.current.registry.hasOwnGrid
    // An empty state is centered.
    fun fills(element: Element): Boolean =
        element.tag == "empty" || (element.tag in setOf("form", "slot") && element.children.any(::fills))

    CompositionLocalProvider(LocalBottomSpace provides bottomSpace) {
        if (body.any { it.holdsList(hasOwnGrid) }) {
            ListView(body, screen)
        } else if (drawn.size == 1 && fills(drawn[0])) {
            Box(Modifier.fillMaxSize()) { Elements(body, screen) }
        } else {
            Column(
                Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(bottom = bottomSpace)
                    // As beside a list, which an empty state often stands in for.
                    .padding(horizontal = if (drawn.any(::fills)) 16.dp else 0.dp),
                verticalArrangement = Arrangement.spacedBy(12.dp),
            ) { Elements(body, screen) }
        }
    }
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
