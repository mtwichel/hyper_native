package dev.hypernative.flutter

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

// The same as in the Compose client, which a Flutter app has no use for.

/** The picture and its type, with no side longer than [pixels]. Null if it is no larger, or can't be read here. */
internal fun shrink(bytes: ByteArray, type: String, pixels: Int): Pair<ByteArray, String>? = try {
    val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
    BitmapFactory.decodeByteArray(bytes, 0, bytes.size, bounds)
    if (fit(bounds.outWidth, bounds.outHeight, pixels) == null) null else {
        val bitmap = if (Build.VERSION.SDK_INT >= 28) decode(bytes, pixels) else decodeOld(bytes, pixels, bounds)
        val isPng = type == "image/png" || bitmap.hasAlpha()
        val out = ByteArrayOutputStream()
        bitmap.compress(if (isPng) Bitmap.CompressFormat.PNG else Bitmap.CompressFormat.JPEG, 85, out)
        bitmap.recycle()
        out.toByteArray() to if (isPng) "image/png" else "image/jpeg"
    }
} catch (_: Exception) {
    null
}

private fun fit(width: Int, height: Int, pixels: Int): Pair<Int, Int>? {
    val longest = max(width, height)
    if (longest <= pixels) return null
    fun scaled(side: Int) = (side.toDouble() * pixels / longest).roundToInt().coerceAtLeast(1)
    return scaled(width) to scaled(height)
}

/** Never has the whole picture in memory if its format can do without, and turns it the right way up. */
@RequiresApi(28)
private fun decode(bytes: ByteArray, pixels: Int): Bitmap =
    ImageDecoder.decodeBitmap(ImageDecoder.createSource(ByteBuffer.wrap(bytes))) { decoder, info, _ ->
        fit(info.size.width, info.size.height, pixels)?.let { (width, height) -> decoder.setTargetSize(width, height) }
        decoder.allocator = ImageDecoder.ALLOCATOR_SOFTWARE
        decoder.setTargetColorSpace(ColorSpace.get(ColorSpace.Named.SRGB))
    }

private fun decodeOld(bytes: ByteArray, pixels: Int, bounds: BitmapFactory.Options): Bitmap {
    val options = BitmapFactory.Options().apply { inSampleSize = 1 }
    while (max(bounds.outWidth, bounds.outHeight) / (options.inSampleSize * 2) >= pixels) options.inSampleSize *= 2
    val bitmap = BitmapFactory.decodeByteArray(bytes, 0, bytes.size, options)!!
    val (width, height) = fit(bitmap.width, bitmap.height, pixels) ?: (bitmap.width to bitmap.height)
    val turn = ExifInterface(bytes.inputStream()).getAttributeInt(ExifInterface.TAG_ORIENTATION, 1)
    val matrix = Matrix().apply {
        setScale(width.toFloat() / bitmap.width, height.toFloat() / bitmap.height)
        if (turn in setOf(2, 4, 5, 7)) postScale(-1f, 1f)
        postRotate(when (turn) { 3, 4 -> 180f; 6, 7 -> 90f; 5, 8 -> 270f; else -> 0f })
    }
    return Bitmap.createBitmap(bitmap, 0, 0, bitmap.width, bitmap.height, matrix, true)
}
