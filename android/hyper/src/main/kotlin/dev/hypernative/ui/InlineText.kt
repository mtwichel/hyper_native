package dev.hypernative.ui

import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.Composable
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.LinkAnnotation
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.TextLinkStyles
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextDecoration
import androidx.compose.ui.text.withLink
import androidx.compose.ui.text.withStyle
import dev.hypernative.core.Element
import dev.hypernative.core.isDisabled
import dev.hypernative.core.isTappable

/** The words of a `text`, with its `b`, `i`, `s`, `code` and `link`. Any other tag shows only its words. */
@Composable
internal fun inlineText(node: Node): AnnotatedString {
    val color = MaterialTheme.colorScheme.primary
    val link = SpanStyle(color = color)
    val styles = TextLinkStyles(link, focusedStyle = link.copy(background = color.copy(alpha = 0.2f)))
    return inlineText(node.element, styles, disabled = MaterialTheme.colorScheme.onSurface.copy(alpha = 0.38f)) { Node(it, node.screen, node.session).perform() }
}

internal fun inlineText(text: Element, links: TextLinkStyles? = null, disabled: Color? = null, onTap: (Element) -> Unit): AnnotatedString =
    buildAnnotatedString {
        // A line replaces the one around it, so each part gets all of its own.
        fun add(element: Element, lines: List<TextDecoration>) {
            fun words(inner: List<TextDecoration> = lines) {
                if (element.children.isEmpty()) append(element.text) else element.children.forEach { add(it, inner) }
            }
            fun line(line: TextDecoration) =
                withStyle(SpanStyle(textDecoration = TextDecoration.combine(lines + line))) { words(lines + line) }
            when {
                element.tag == "b" -> withStyle(SpanStyle(fontWeight = FontWeight.Bold)) { words() }
                element.tag == "i" -> withStyle(SpanStyle(fontStyle = FontStyle.Italic)) { words() }
                element.tag == "s" -> line(TextDecoration.LineThrough)
                element.tag == "code" -> withStyle(SpanStyle(fontFamily = FontFamily.Monospace)) { words() }
                element.tag == "link" && element.isDisabled ->
                    if (disabled == null) words() else withStyle(SpanStyle(color = disabled)) { words() }
                element.tag == "link" && element.isTappable ->
                    withLink(LinkAnnotation.Clickable("link", links) { onTap(element) }) { line(TextDecoration.Underline) }
                else -> words()
            }
        }
        add(text, emptyList())
    }
