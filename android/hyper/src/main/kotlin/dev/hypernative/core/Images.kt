package dev.hypernative.core

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.ColorSpace
import android.graphics.ImageDecoder
import android.graphics.Matrix
import android.media.ExifInterface
import android.os.Build
import androidx.annotation.RequiresApi
import java.io.ByteArrayOutputStream
import java.nio.ByteBuffer
import kotlin.math.max
import kotlin.math.roundToInt
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

/** Whether `max-pixels` is for it. A GIF would lose its animation. */
internal val PickedFile.canShrink get() = type.startsWith("image/") && type != "image/gif"

/** A picture's name with the ending of its new type, which is a PNG or a JPEG. */
internal fun renamed(name: String, old: String, new: String): String =
    if (old == new) name else name.replace(Regex("""(?<=.)\.[^.]*$"""), "") + if (new == "image/png") ".png" else ".jpg"

/** The size with no side longer than [pixels], or null if it has none that is. */
internal fun fit(width: Int, height: Int, pixels: Int): Pair<Int, Int>? {
    val longest = max(width, height)
    if (longest <= pixels) return null
    fun scaled(side: Int) = (side.toDouble() * pixels / longest).roundToInt().coerceAtLeast(1)
    return scaled(width) to scaled(height)
}

/** The same picture, with no side longer than [pixels]. Null if it is no larger, or can't be read here. */
internal suspend fun shrink(file: PickedFile, pixels: Int): PickedFile? = withContext(Dispatchers.IO) {
    try {
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        file.open().use { BitmapFactory.decodeStream(it, null, bounds) }
        if (fit(bounds.outWidth, bounds.outHeight, pixels) == null) return@withContext null
        val bitmap = if (Build.VERSION.SDK_INT >= 28) decode(file, pixels) else decodeOld(file, pixels, bounds)
        val type = if (file.type == "image/png" || bitmap.hasAlpha()) "image/png" else "image/jpeg"
        val out = ByteArrayOutputStream()
        bitmap.compress(if (type == "image/png") Bitmap.CompressFormat.PNG else Bitmap.CompressFormat.JPEG, 85, out)
        bitmap.recycle()
        val bytes = out.toByteArray()
        PickedFile(renamed(file.name, file.type, type), type, bytes.size.toLong()) { bytes.inputStream() }
    } catch (e: CancellationException) {
        throw e
    } catch (_: Exception) {
        null
    }
}

/** Never has the whole picture in memory if its format can do without, and turns it the right way up. */
@RequiresApi(28)
private fun decode(file: PickedFile, pixels: Int): Bitmap {
    val source = ImageDecoder.createSource(ByteBuffer.wrap(file.open().use { it.readBytes() }))
    return ImageDecoder.decodeBitmap(source) { decoder, info, _ ->
        fit(info.size.width, info.size.height, pixels)?.let { (width, height) -> decoder.setTargetSize(width, height) }
        decoder.allocator = ImageDecoder.ALLOCATOR_SOFTWARE
        decoder.setTargetColorSpace(ColorSpace.get(ColorSpace.Named.SRGB))
    }
}

private fun decodeOld(file: PickedFile, pixels: Int, bounds: BitmapFactory.Options): Bitmap {
    val options = BitmapFactory.Options().apply { inSampleSize = 1 }
    while (max(bounds.outWidth, bounds.outHeight) / (options.inSampleSize * 2) >= pixels) options.inSampleSize *= 2
    val bitmap = file.open().use { BitmapFactory.decodeStream(it, null, options) }!!
    val (width, height) = fit(bitmap.width, bitmap.height, pixels) ?: (bitmap.width to bitmap.height)
    val turn = file.open().use { ExifInterface(it) }.getAttributeInt(ExifInterface.TAG_ORIENTATION, 1)
    val matrix = Matrix().apply {
        setScale(width.toFloat() / bitmap.width, height.toFloat() / bitmap.height)
        if (turn in setOf(2, 4, 5, 7)) postScale(-1f, 1f)
        postRotate(when (turn) { 3, 4 -> 180f; 6, 7 -> 90f; 5, 8 -> 270f; else -> 0f })
    }
    return Bitmap.createBitmap(bitmap, 0, 0, bitmap.width, bitmap.height, matrix, true)
}
