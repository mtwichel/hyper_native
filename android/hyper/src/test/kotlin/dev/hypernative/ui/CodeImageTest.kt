package dev.hypernative.ui

import androidx.compose.ui.geometry.Size
import com.google.zxing.BinaryBitmap
import com.google.zxing.MultiFormatReader
import com.google.zxing.RGBLuminanceSource
import com.google.zxing.common.HybridBinarizer
import dev.hypernative.core.CodeKind
import dev.hypernative.core.codeOf
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** QR codes and barcodes, read back from what is drawn. CodeImageTests.swift, code_image_test.dart and code-image.test.ts have the same. */
class CodeImageTest {
    /** Fills in the rectangles that the view draws, and reads the picture as a scanner would. */
    private fun scan(kind: CodeKind, value: String, width: Int): String {
        val height = if (kind == CodeKind.QR) width else 80
        val pixels = IntArray(width * height) { 0xFFFFFF }
        for (rect in barRects(codeOf(kind, value)!!, kind, Size(width.toFloat(), height.toFloat()))) {
            for (side in listOf(rect.left, rect.top, rect.right, rect.bottom)) assertEquals("sharp", side.toInt().toFloat(), side)
            for (y in rect.top.toInt() until rect.bottom.toInt()) {
                pixels.fill(0, y * width + rect.left.toInt(), y * width + rect.right.toInt())
            }
        }
        return MultiFormatReader().decode(BinaryBitmap(HybridBinarizer(RGBLuminanceSource(width, height, pixels)))).text
    }

    /** Long enough for a large code, and without the repeats that look like its corners. */
    private val long = (0 until 300).map { 'a' + (it * it * 7 + it) % 25 }.joinToString("")

    @Test fun aQRCodeCanBeReadBack() {
        for (value in listOf("1", "https://shop.test/gift/7?a=1&b=2", "Größe 山 👩‍🚀", long)) {
            for (width in listOf(280, 563, 840)) assertEquals(value, scan(CodeKind.QR, value, width))
        }
    }

    @Test fun aBarcodeCanBeReadBack() {
        for (value in listOf("7", "123", "1234567890", "Gift-123456", "a1234567b", "~ }{|\"<")) {
            for (width in listOf(320, 563, 1200)) assertEquals(value, scan(CodeKind.Code128, value, width))
        }
    }

    @Test fun codesAreTheOnesThatOtherEncodersMake() {
        val rows = codeOf(CodeKind.QR, "HYPER")!!.joinToString(" ") { row ->
            row.fold(0) { sum, isDark -> sum * 2 + if (isDark) 1 else 0 }.toString(16).padStart(6, '0')
        }
        assertEquals(
            "1fc67f 105f41 17485d 17485d 17515d 104541 1fd57f 000b00 154612 0f244c 0a4d1f 101c42 1ff55c 0012aa " +
                "1fcae7 1047b0 1752e7 174462 17591d 104c72 1fdd5f",
            rows,
        )
        assertEquals(
            "1101001000011010001000100001101001011000010010011110100100110111001011101111010110011100100010110001" +
                "1100010110111100100101100011101011",
            codeOf(CodeKind.Code128, "Gift-123456")!![0].joinToString("") { if (it) "1" else "0" },
        )
    }

    @Test fun aValueThatDoesNotFitGivesNothing() {
        assertEquals(177, codeOf(CodeKind.QR, "x".repeat(2331))?.size)
        assertNull(codeOf(CodeKind.QR, ""))
        assertNull(codeOf(CodeKind.QR, "x".repeat(2332)))
        assertNull(codeOf(CodeKind.Code128, "é"))
        assertNull(codeOf(CodeKind.Code128, "x".repeat(81)))
        assertNull(codeOf(null, "x"))
        assertTrue("code-image" in Registry().components)
    }
}
