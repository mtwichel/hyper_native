package dev.hypernative.ui

import androidx.compose.foundation.layout.Column
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.font.FontFamily
import dev.hypernative.core.HyperApp
import dev.hypernative.core.HyperWords
import dev.hypernative.core.NoStorage
import dev.hypernative.core.ProtocolException
import dev.hypernative.core.ScreenCache
import dev.hypernative.core.SentRequests
import java.net.URI

/**
 * Draws a piece of markup with your components, without a server. For Compose previews and tests. Theme it with a
 * `MaterialTheme` around it, as a [HyperView].
 *
 * The [markup] is one or more elements, or a whole `<screen>`, which a `list` needs. Its controls work, but nothing is
 * sent, no screen opens, and a `confirm` counts as agreed to. [sent] has what would have been sent.
 */
@Composable
fun HyperPreview(
    markup: String,
    registry: Registry,
    modifier: Modifier = Modifier,
    sent: SentRequests = remember { SentRequests() },
    words: HyperWords = HyperWords(),
) {
    val scope = rememberCoroutineScope()
    val made = remember(markup, registry, sent) {
        runCatching {
            HyperApp(
                home = URI("https://preview.invalid/"), transport = sent.transport, inputs = registry.inputs,
                catalogs = registry.catalogs, scope = scope, isDebug = true, cache = ScreenCache(NoStorage), isPreview = true,
            ).apply { preview(markup) }
        }
    }
    made.getOrNull()?.words = words
    Surface(modifier, color = MaterialTheme.colorScheme.surfaceContainerLow) {
        val app = made.getOrElse {
            if (it !is ProtocolException) throw it
            Text(it.message.orEmpty(), color = MaterialTheme.colorScheme.error, fontFamily = FontFamily.Monospace)
            return@Surface
        }
        val layer = app.single ?: return@Surface
        CompositionLocalProvider(LocalSession provides Session(app, registry, isDebug = true)) {
            if (markup.trimStart().startsWith("<screen")) {
                ScreenView(layer.root, layer)
            } else {
                Column { Elements(layer.root.content?.children.orEmpty(), layer.root) }
            }
        }
    }
}
