package dev.hypernative.map

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.requiredSize
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.key
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.listSaver
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.graphics.vector.addPathNodes
import androidx.compose.ui.layout.Layout
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.isTraversalGroup
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.LinkAnnotation
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.text.withLink
import androidx.compose.ui.unit.Constraints
import androidx.compose.ui.unit.dp
import dev.hypernative.ui.Node
import dev.hypernative.ui.Registry
import kotlin.math.roundToInt
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import ovh.plrapps.mapcompose.api.addLayer
import ovh.plrapps.mapcompose.api.centroidX
import ovh.plrapps.mapcompose.api.centroidY
import ovh.plrapps.mapcompose.api.fullSize
import ovh.plrapps.mapcompose.api.getLayoutSize
import ovh.plrapps.mapcompose.api.scale
import ovh.plrapps.mapcompose.api.scroll
import ovh.plrapps.mapcompose.api.snapScrollTo
import ovh.plrapps.mapcompose.core.TileStreamProvider
import ovh.plrapps.mapcompose.ui.MapUI
import ovh.plrapps.mapcompose.ui.state.MapState

/** Draws `<map>` and the `<pin>`s in it with MapCompose. */
fun Registry.addMap(tiles: MapTiles) = component("map", handlesTaps = true) { MapView(it, tiles) }

/** The map, and whether its camera has been where the pins are. After that, it is the user's. */
internal class Shown(tiles: MapTiles, density: Float, loader: TileLoader, start: Camera?) {
    /** In pixels, at the closest that the map can be. */
    private val world = (256 * density).roundToInt() shl tiles.maxZoom
    private val density = density.toDouble()
    var hasFitted = start != null
        private set

    val map = MapState(tiles.maxZoom + 1, world, world, tileSize = (256 * density).roundToInt(), workerCount = 8) {
        maxScale(1.0)
        // The whole world.
        scale(start?.let { it.world * density / world } ?: 0.0)
        start?.let { scroll(it.x, it.y) }
    }.apply {
        addLayer(TileStreamProvider { row, column, zoom -> loader.load(tiles.address(zoom, column, row, density > 1.5f)) })
    }

    val camera get() = Camera(map.centroidX, map.centroidY, map.scale * world / density)

    suspend fun fit(pins: List<Pin>) {
        if (hasFitted) return
        val size = map.getLayoutSize()
        val (x, y, world) = fit(pins, size.width / density, size.height / density)
        map.scale = world * density / this.world
        map.snapScrollTo(x, y)
        hasFitted = true
    }
}

@Composable
internal fun MapView(node: Node, tiles: MapTiles) {
    val density = LocalDensity.current.density
    val context = LocalContext.current
    val loader = remember { TileLoader.of(context) }
    // Leaving the screen, or turning the phone, does not move the camera either.
    val shown = rememberSaveable(
        tiles, density,
        saver = listSaver(
            save = { if (it.hasFitted) it.camera.run { listOf(x, y, world) } else emptyList() },
            restore = { Shown(tiles, density, loader, it.takeIf { it.size == 3 }?.let { (x, y, world) -> Camera(x, y, world) }) },
        ),
    ) { Shown(tiles, density, loader, null) }
    DisposableEffect(shown) { onDispose { shown.map.shutdown() } }
    LaunchedEffect(loader) { withContext(Dispatchers.IO) { loader.trim() } }

    val pins = pins(node)
    LaunchedEffect(shown, pins.isEmpty()) { if (pins.isNotEmpty()) shown.fit(pins) }

    val label = node.string("label") ?: node.words.map
    Box(
        Modifier.fillMaxWidth()
            .aspectRatio(node.float("ratio")?.takeIf { it > 0 } ?: 1.5f)
            .clip(MaterialTheme.shapes.medium)
            .background(MaterialTheme.colorScheme.surfaceContainerHigh)
            .semantics {
                contentDescription = label
                isTraversalGroup = true
            },
    ) {
        MapUI(Modifier, shown.map) { Pins(pins, shown.map) }
        Attribution(tiles.attribution, Modifier.align(Alignment.BottomEnd))
    }
}

/** Not MapCompose's markers: the layer it draws them in counts as off the screen, so TalkBack would find none. */
@Composable
private fun Pins(pins: List<Pin>, map: MapState) {
    Layout({ for (pin in pins) key(pin.key) { PinView(pin) } }) { measurables, constraints ->
        val placeables = measurables.map { it.measure(Constraints()) }
        layout(constraints.maxWidth, constraints.maxHeight) {
            val (width, height) = map.fullSize
            placeables.forEachIndexed { index, placeable ->
                val pin = pins[index]
                val x = pin.x * width * map.scale - map.scroll.x
                val y = pin.y * height * map.scale - map.scroll.y
                placeable.place(x.roundToInt() - placeable.width / 2, y.roundToInt() - placeable.height, if (pin.isSelected) 1f else 0f)
            }
        }
    }
}

@Composable
private fun PinView(pin: Pin) {
    val scheme = MaterialTheme.colorScheme
    Column(horizontalAlignment = Alignment.CenterHorizontally) {
        if (pin.isSelected) {
            Text(
                pin.title,
                Modifier.widthIn(max = 180.dp).clip(RoundedCornerShape(8.dp)).background(scheme.surface).padding(horizontal = 8.dp, vertical = 1.dp)
                    .clearAndSetSemantics {},
                color = scheme.onSurface, style = MaterialTheme.typography.labelMedium, maxLines = 1, overflow = TextOverflow.Ellipsis,
            )
        }
        Box(
            Modifier.size(48.dp)
                .then(if (pin.node.isTappable) Modifier.clip(CircleShape).clickable(role = Role.Button, onClick = pin.node::perform) else Modifier)
                .semantics(mergeDescendants = true) {
                    contentDescription = pin.title
                    selected = pin.isSelected
                },
            contentAlignment = Alignment.BottomCenter,
        ) {
            val size = if (pin.isSelected) 48.dp else 36.dp
            // The point of the drawing is a twelfth above its edge.
            Icon(pinIcon(scheme.primary, scheme.surface), contentDescription = null, Modifier.offset(y = size / 12).requiredSize(size), tint = Color.Unspecified)
        }
    }
}

/** From Material Icons by Google, under the Apache License 2.0, with an outline that keeps it visible on any map. */
@Composable
private fun pinIcon(fill: Color, outline: Color): ImageVector = remember(fill, outline) {
    ImageVector.Builder("pin", 24.dp, 24.dp, 24f, 24f).addPath(
        addPathNodes("M12,2C8.13,2 5,5.13 5,9c0,5.25 7,13 7,13s7,-7.75 7,-13c0,-3.87 -3.13,-7 -7,-7zM12,11.5c-1.38,0 -2.5,-1.12 -2.5,-2.5s1.12,-2.5 2.5,-2.5 2.5,1.12 2.5,2.5 -1.12,2.5 -2.5,2.5z"),
        fill = SolidColor(fill), stroke = SolidColor(outline), strokeLineWidth = 1f,
    ).build()
}

@Composable
private fun Attribution(names: Map<String, String>, modifier: Modifier) {
    val scheme = MaterialTheme.colorScheme
    Row(modifier.background(scheme.surface.copy(alpha = 0.8f)).padding(horizontal = 4.dp), Arrangement.spacedBy(6.dp)) {
        for ((name, address) in names) {
            Text(
                buildAnnotatedString { withLink(LinkAnnotation.Url(address)) { append(name) } },
                color = scheme.onSurface, style = MaterialTheme.typography.labelSmall,
            )
        }
    }
}
