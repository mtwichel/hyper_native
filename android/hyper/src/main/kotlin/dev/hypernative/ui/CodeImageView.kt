package dev.hypernative.ui

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.role
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.unit.dp
import dev.hypernative.core.Code
import dev.hypernative.core.CodeKind
import dev.hypernative.core.barsOf
import dev.hypernative.core.codeOf
import kotlin.math.floor
import kotlin.math.round

/** A QR code or a barcode, always dark on light, since many scanners can't read it the other way. */
@Composable
internal fun CodeImageView(node: Node) {
    val name = node.string("kind") ?: "qr"
    val value = node.string("value").orEmpty()
    val kind = CodeKind.entries.find { it.value == name }
    val code = remember(kind, value) { codeOf(kind, value) }
    if (kind == null || code == null) {
        if (!node.session.isDebug) return
        val message = "<code-image> can't draw its value as $name"
        LaunchedEffect(message) { node.session.warn(message) }
        return Text(
            message,
            color = MaterialTheme.colorScheme.error, fontFamily = FontFamily.Monospace,
            style = MaterialTheme.typography.bodySmall,
        )
    }
    val isBarcode = kind == CodeKind.Code128
    val label = node.string("label").orEmpty().ifEmpty { if (isBarcode) node.words.barcode else node.words.qrCode }
    val size = if (isBarcode) {
        Modifier.widthIn(max = 400.dp).fillMaxWidth().height(96.dp)
    } else {
        Modifier.widthIn(max = 280.dp).fillMaxWidth().aspectRatio(1f)
    }
    Canvas(
        size.background(Color.White).padding(vertical = if (isBarcode) 8.dp else 0.dp).clearAndSetSemantics {
            contentDescription = label
            role = Role.Image
        },
    ) {
        for (bar in barRects(code, kind, this.size)) drawRect(Color.Black, bar.topLeft, bar.size)
    }
}

/** Where the dark parts are, with whole pixels for each module if there is room, so that it is sharp. */
internal fun barRects(code: Code, kind: CodeKind, size: Size): List<Rect> {
    val isBarcode = kind == CodeKind.Code128
    val columns = code[0].size
    val across = size.width / (columns + kind.quiet * 2)
    val pixels = if (isBarcode) across else minOf(across, size.height / (code.size + kind.quiet * 2))
    val unit = if (pixels >= 1) floor(pixels) else pixels
    val left = round((size.width - columns * unit) / 2)
    val top = if (isBarcode) 0f else round((size.height - code.size * unit) / 2)
    return barsOf(code).map { (x, y, width) ->
        Rect(left + x * unit, top + y * unit, left + (x + width) * unit, if (isBarcode) size.height else top + (y + 1) * unit)
    }
}
