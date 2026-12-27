package dev.hypernative.ui

import android.graphics.BitmapFactory
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.produceState
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.asImageBitmap
import java.io.IOException
import java.net.URI
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

/** Compose has no image loader of its own. This one is minimal: no cache and no resizing. */
@Composable
internal fun rememberRemoteImage(url: URI?): ImageBitmap? {
    val image by produceState<ImageBitmap?>(null, url) {
        value = if (url?.scheme != "http" && url?.scheme != "https") null else withContext(Dispatchers.IO) {
            try {
                url.toURL().openStream().use(BitmapFactory::decodeStream)?.asImageBitmap()
            } catch (_: IOException) {
                null
            }
        }
    }
    return image
}
