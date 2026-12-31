package dev.hypernative.ui

import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.dp
import dev.hypernative.core.drawn

@Composable
internal fun AvatarView(node: Node) {
    val name = node.string("name").orEmpty()
    Avatar(
        node, node.avatarSize(),
        Modifier.clearAndSetSemantics { if (name.isNotEmpty()) contentDescription = name },
    )
}

/** People who overlap, and how many more there are. It is one thing to a screen reader, with all the names. */
@Composable
internal fun AvatarStackView(node: Node) {
    val people = node.element.children.drawn().filter { it.tag == "avatar" }
    val shown = people.take((node.int("max") ?: 5).coerceAtLeast(1))
    val size = node.avatarSize()
    // Sets each one apart from the one under it.
    val ring = Modifier.background(rowColor(), CircleShape).padding(2.dp)
    Row(
        Modifier.clearAndSetSemantics { contentDescription = people.mapNotNull { it["name"] }.joinToString() },
        horizontalArrangement = Arrangement.spacedBy(-size / 4),
    ) {
        for (person in shown) {
            Avatar(Node(person, node.screen, node.session), size, ring)
        }
        if (people.size > shown.size) AvatarCircle(size, ring) { AvatarLetters("+${people.size - shown.size}", size) }
    }
}

private fun Node.avatarSize() = when (string("size")) {
    "small" -> 28.dp
    "large" -> 72.dp
    else -> 40.dp
}

@Composable
private fun Avatar(node: Node, size: Dp, modifier: Modifier = Modifier) {
    val pixels = with(LocalDensity.current) { size.roundToPx() }
    val asset = node.image("asset")
    val image = rememberRemoteImage(node.url("src").takeIf { asset == null }, IntSize(pixels, pixels))
    val hasFailed = asset == null && image.hasFailed
    val standIn = node.image("fallback-asset")?.let { painterResource(it) }.takeIf { hasFailed }
    val picture = pictureOf(asset, image) ?: standIn
    if (picture != null) {
        return Image(picture, contentDescription = null, modifier.size(size).clip(CircleShape), contentScale = ContentScale.Crop)
    }
    AvatarCircle(size, modifier) {
        val letters = initials(node.string("name").orEmpty())
        val icon = node.icon("fallback-icon").takeIf { hasFailed }
        if (icon != null || letters.isEmpty()) {
            Icon(icon ?: coreIcons.getValue("person"), contentDescription = null, Modifier.size(size * 0.6f), MaterialTheme.colorScheme.primary)
        } else {
            AvatarLetters(letters, size)
        }
    }
}

@Composable
private fun AvatarCircle(size: Dp, modifier: Modifier, content: @Composable () -> Unit) = Box(
    modifier.size(size).background(rowColor(), CircleShape)
        .background(MaterialTheme.colorScheme.primary.copy(alpha = 0.15f), CircleShape),
    contentAlignment = Alignment.Center,
) { content() }

/** As large as the picture would be, whatever the user's text size. */
@Composable
private fun AvatarLetters(text: String, size: Dp) = Text(
    text, color = MaterialTheme.colorScheme.primary, maxLines = 1, softWrap = false,
    fontSize = with(LocalDensity.current) { (size * 0.38f).toSp() }, fontWeight = FontWeight.SemiBold,
)

/** The first letters of the first and the last word, such as `AL` for "Ada King Lovelace". */
internal fun initials(name: String): String {
    val words = name.split(Regex("""\s+""")).filter { it.isNotEmpty() }
    return (if (words.size > 1) listOf(words.first(), words.last()) else words)
        .joinToString("") { Regex("""\X""").find(it)?.value.orEmpty().uppercase() }
}
