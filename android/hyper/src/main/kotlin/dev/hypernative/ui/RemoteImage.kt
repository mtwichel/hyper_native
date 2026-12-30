package dev.hypernative.ui

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.util.LruCache
import androidx.compose.foundation.Image
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.IntSize
import java.io.IOException
import java.net.HttpURLConnection
import java.net.URI
import java.util.concurrent.ConcurrentHashMap
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext

/**
 * An image from [url], such as from [Node.url]. It needs a size from [modifier], and shows nothing
 * until it has loaded, so give it a background. [contentDescription] is read aloud.
 */
@Composable
fun RemoteImage(
    url: URI?, contentDescription: String?, modifier: Modifier = Modifier, contentScale: ContentScale = ContentScale.Crop,
) {
    var size by remember { mutableStateOf(IntSize.Zero) }
    val image = rememberRemoteImage(url, size).bitmap
    Box(
        modifier.onSizeChanged { size = it }
            .semantics { if (contentDescription != null) this.contentDescription = contentDescription },
    ) {
        if (image != null) Image(image, contentDescription = null, Modifier.fillMaxSize(), contentScale = contentScale)
    }
}

/**
 * Compose has no image loader of its own. This one is small: it keeps images in memory only, no
 * larger than they are shown. It loads apart from the app's own requests, so it carries no cookie
 * or token. [size] is in pixels, and nothing loads until it is known.
 */
@Composable
internal fun rememberRemoteImage(url: URI?, size: IntSize): ImageState {
    val image = remember(url) { ImageState(url?.let(RemoteImages::cached), hasFailed = url == null) }
    LaunchedEffect(url, size) {
        if (url == null || size.width == 0 || size.height == 0) return@LaunchedEffect
        val loaded = RemoteImages.load(url, size)
        if (loaded != null) image.bitmap = loaded
        image.hasFailed = image.bitmap == null
    }
    return image
}

internal class ImageState(bitmap: ImageBitmap?, hasFailed: Boolean) {
    var bitmap by mutableStateOf(bitmap)
    var hasFailed by mutableStateOf(hasFailed)
}

private object RemoteImages {
    private class Entry(val bitmap: Bitmap, val isFullSize: Boolean) {
        val image = bitmap.asImageBitmap()

        fun fits(size: IntSize) = isFullSize || (bitmap.width >= size.width && bitmap.height >= size.height)
    }

    private val entries = object : LruCache<URI, Entry>((Runtime.getRuntime().maxMemory() / 4).toInt()) {
        override fun sizeOf(key: URI, value: Entry) = value.bitmap.allocationByteCount
    }

    /** One for each image, so that a screen which shows it many times loads it once. */
    private val loading = ConcurrentHashMap<URI, Mutex>()

    fun cached(url: URI): ImageBitmap? = entries[url]?.image

    /** Null if it can't be loaded. */
    suspend fun load(url: URI, size: IntSize): ImageBitmap? = loading.getOrPut(url) { Mutex() }.withLock {
        entries[url]?.takeIf { it.fits(size) }?.let { return it.image }
        withContext(Dispatchers.IO) {
            try {
                // Kept in here, so that it counts even if the user has scrolled on meanwhile.
                fetch(url)?.let { decode(it, size) }?.also { entries.put(url, it) }?.image
            } catch (_: IOException) {
                null
            }
        }
    }

    private fun fetch(url: URI): ByteArray? {
        val connection = url.toURL().openConnection() as HttpURLConnection
        connection.connectTimeout = 20_000
        connection.readTimeout = 20_000
        return connection.inputStream.use { it.readBytes() }
    }

    private fun decode(bytes: ByteArray, size: IntSize): Entry? {
        val options = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeByteArray(bytes, 0, bytes.size, options)
        options.inSampleSize = sampleSize(IntSize(options.outWidth, options.outHeight), size)
        options.inJustDecodeBounds = false
        val bitmap = BitmapFactory.decodeByteArray(bytes, 0, bytes.size, options) ?: return null
        return Entry(bitmap, isFullSize = options.inSampleSize == 1)
    }
}

/** How many times smaller [image] can be and still cover [shown]. A power of two, which decoders need. */
internal fun sampleSize(image: IntSize, shown: IntSize): Int {
    var sample = 1
    while (image.width / (sample * 2) >= shown.width && image.height / (sample * 2) >= shown.height) sample *= 2
    return sample
}
