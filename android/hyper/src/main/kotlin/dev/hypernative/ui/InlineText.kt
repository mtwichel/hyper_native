package dev.hypernative.ui

import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.Composable
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.LinkAnnotation
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.TextLinkStyles
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextDecoration
import androidx.compose.ui.text.withLink
import androidx.compose.ui.text.withStyle
import dev.hypernative.core.Element
import dev.hypernative.core.isTappable

/** The words of a `text`, with its `b`, `i` and `link`. Any other tag shows only its words. */
@Composable
internal fun inlineText(node: Node): AnnotatedString {
    val color = MaterialTheme.colorScheme.primary
    val link = SpanStyle(color = color, textDecoration = TextDecoration.Underline)
    val styles = TextLinkStyles(link, focusedStyle = link.copy(background = color.copy(alpha = 0.2f)))
    return inlineText(node.element, styles) { Node(it, node.screen, node.session).perform() }
}

internal fun inlineText(text: Element, links: TextLinkStyles? = null, onTap: (Element) -> Unit): AnnotatedString =
    buildAnnotatedString {
        fun add(element: Element) {
            val words = { if (element.children.isEmpty()) append(element.text) else element.children.forEach(::add) }
            when {
                element.tag == "b" -> withStyle(SpanStyle(fontWeight = FontWeight.Bold)) { words() }
                element.tag == "i" -> withStyle(SpanStyle(fontStyle = FontStyle.Italic)) { words() }
                element.tag == "link" && element.isTappable ->
                    withLink(LinkAnnotation.Clickable("link", links) { onTap(element) }) { words() }
                else -> words()
            }
        }
        add(text)
    }
