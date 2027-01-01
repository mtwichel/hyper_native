package dev.hypernative.ui

import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.gestures.detectTransformGestures
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.FilledTonalIconButton
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.RectangleShape
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.painter.BitmapPainter
import androidx.compose.ui.graphics.painter.Painter
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.toSize
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import dev.hypernative.core.Corner
import dev.hypernative.core.badges
import dev.hypernative.core.isTappable
import dev.hypernative.core.pictureLabel
import java.net.URI

@Composable
internal fun ImageView(node: Node) {
    val hasBadges = Corner.entries.any { node.element.badges(it).isNotEmpty() }
    if (!hasBadges) return Picture(node)
    // A circle would cut them off.
    Box {
        Picture(node)
        CornerBadges(node, Modifier.matchParentSize())
    }
}

@Composable
private fun Picture(node: Node) {
    val url = remember(node.string("src"), node.screen.url) { node.url("src") }
    var size by remember { mutableStateOf(IntSize.Zero) }
    val asset = node.image("asset")
    val image = rememberRemoteImage(url.takeIf { asset == null }, size)
    val picture = pictureOf(asset, image)
    val hasFailed = picture == null && image.hasFailed
    val standIn = node.image("fallback-asset")?.let { painterResource(it) }.takeIf { hasFailed }
    val label = node.element.pictureLabel
    val words = node.words
    val isCircle = node.string("shape") == "circle"
    // An image that already does something can't also open.
    val isZoomable = node.bool("zoom") && !node.element.isTappable
    var isOpen by remember(url) { mutableStateOf(false) }
    val scheme = MaterialTheme.colorScheme
    Box(
        Modifier.fillMaxWidth()
            .aspectRatio(node.float("ratio")?.takeIf { it > 0 && !isCircle } ?: 1f)
            .clip(if (isCircle) CircleShape else if (node.string("shape") == "rounded") MaterialTheme.shapes.medium else RectangleShape)
            .then(if (picture == null) Modifier.background(scheme.surfaceContainerHigh) else Modifier)
            .onSizeChanged { size = it }
            .then(
                if (isZoomable && picture != null) {
                    Modifier.clickable(onClickLabel = words.openFullScreen, role = Role.Button) { isOpen = true }
                } else {
                    Modifier
                },
            )
            .semantics {
                if (label != null || isZoomable) contentDescription = label ?: words.image
                if (label != null && !isZoomable) role = Role.Image
            },
        contentAlignment = Alignment.Center,
    ) {
        if (picture != null || standIn != null) {
            Image(
                (picture ?: standIn)!!, contentDescription = null, Modifier.fillMaxSize(),
                contentScale = if (node.string("fit") == "contain") ContentScale.Fit else ContentScale.Crop,
            )
        } else if (hasFailed) {
            Icon(node.icon("fallback-icon") ?: brokenImage, contentDescription = null, tint = scheme.onSurfaceVariant)
        }
        PictureProgress(node, Modifier.align(Alignment.BottomCenter))
    }
    if (isOpen) FullScreenImage(asset, url, label) { isOpen = false }
}

/** What there is to draw: a built-in picture, or one that has loaded. */
@Composable
internal fun pictureOf(asset: Int?, image: ImageState): Painter? =
    if (asset != null) painterResource(asset) else image.bitmap?.let { remember(it) { BitmapPainter(it) } }

@Composable
private fun FullScreenImage(asset: Int?, url: URI?, label: String?, onClose: () -> Unit) {
    Dialog(onClose, DialogProperties(usePlatformDefaultWidth = false, decorFitsSystemWindows = false)) {
        var size by remember { mutableStateOf(IntSize.Zero) }
        var zoom by remember { mutableStateOf(Zoom()) }
        // Sharp when zoomed in too.
        val image = rememberRemoteImage(url.takeIf { asset == null }, IntSize(size.width * 2, size.height * 2))
        Box(
            Modifier.fillMaxSize().background(MaterialTheme.colorScheme.surface).clipToBounds()
                .onSizeChanged { size = it }
                .pointerInput(Unit) {
                    detectTransformGestures { center, pan, change, _ -> zoom = zoom.by(change, center, pan, this.size.toSize()) }
                }
                .pointerInput(Unit) {
                    detectTapGestures(onDoubleTap = {
                        zoom = if (zoom.scale > 1f) Zoom() else zoom.by(2.5f, it, Offset.Zero, this.size.toSize())
                    })
                },
        ) {
            pictureOf(asset, image)?.let {
                Image(
                    it, contentDescription = label ?: words.image,
                    Modifier.fillMaxSize().graphicsLayer {
                        scaleX = zoom.scale
                        scaleY = zoom.scale
                        translationX = zoom.offset.x
                        translationY = zoom.offset.y
                    },
                )
            }
            FilledTonalIconButton(onClose, Modifier.align(Alignment.TopEnd).safeDrawingPadding().padding(8.dp)) {
                Icon(coreIcons.getValue("close"), contentDescription = words.close)
            }
        }
    }
}

/** How a picture is enlarged, and how far its middle is from that of the screen. */
internal data class Zoom(val scale: Float = 1f, val offset: Offset = Offset.Zero) {
    /** Keeps what is under [center] there, and the picture's edges at or beyond those of the screen. */
    fun by(change: Float, center: Offset, pan: Offset, screen: androidx.compose.ui.geometry.Size): Zoom {
        val next = (scale * change).coerceIn(1f, 5f)
        val from = center - Offset(screen.width / 2, screen.height / 2)
        val moved = from - (from - offset) * (next / scale) + pan
        val (x, y) = screen.width * (next - 1) / 2 to screen.height * (next - 1) / 2
        return Zoom(next, Offset(moved.x.coerceIn(-x, x), moved.y.coerceIn(-y, y)))
    }
}

private val brokenImage = pathIcon("broken-image", "M21,5v6.59l-3,-3.01 -4,4.01 -4,-4 -4,4 -3,-3.01L3,5c0,-1.1 0.9,-2 2,-2h14c1.1,0 2,0.9 2,2zM18,11.42l3,3.01L21,19c0,1.1 -0.9,2 -2,2L5,21c-1.1,0 -2,-0.9 -2,-2v-6.58l3,2.99 4,-4 4,4 4,-3.99z")
