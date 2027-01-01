package dev.hypernative.core

import kotlin.math.abs
import kotlin.math.max

/** Rows of modules, where true is dark. A barcode has one row. */
internal typealias Code = List<BooleanArray>

/** [quiet] is how many light modules must be around it for a scanner to find it. */
internal enum class CodeKind(val value: String, val quiet: Int) { QR("qr", 4), Code128("code-128", 10) }

/** Null if the value doesn't fit in this kind of code. */
internal fun codeOf(kind: CodeKind?, value: String): Code? = when {
    value.isEmpty() -> null
    kind == CodeKind.QR -> qrCode(value)
    kind == CodeKind.Code128 -> code128(value)
    else -> null
}

/** Dark modules next to each other, in one go. */
internal data class Bar(val x: Int, val y: Int, val width: Int)

internal fun barsOf(code: Code): List<Bar> = code.flatMapIndexed { y, row ->
    row.indices.filter { row[it] && (it == 0 || !row[it - 1]) }.map { x ->
        var end = x
        while (end < row.size && row[end]) end++
        Bar(x, y, end - x)
    }
}

// Code 128

/** The widths of the bars and gaps for each symbol but the last, six digits for each. */
private const val SYMBOLS =
    "212222222122222221121223121322131222122213122312132212221213221312231212112232122132122231113222" +
    "123122123221223211221132221231213212223112312131311222321122321221312212322112322211212123212321" +
    "232121111323131123131321112313132113132311211313231113231311112133112331132131113123113321133121" +
    "313121211331231131213113213311213131311123311321331121312113312311332111314111221411431111111224" +
    "111422121124121421141122141221112214112412122114122411142112142211241211221114413111241112134111" +
    "111242121142121241114212124112124211411212421112421211212141214121412121111143111341131141114113" +
    "114311411113411311113141114131311141411131211412211214211232"
private const val STOP = "2331112"

/** Printable ASCII only. Pairs of digits take half the space. */
private fun code128(value: String): Code? {
    if (value.length > 80 || value.any { it !in ' '..'~' }) return null
    fun digitsAt(index: Int) = value.drop(index).takeWhile { it in '0'..'9' }.length
    var isPairs = digitsAt(0) >= 4 || (value.length == 2 && digitsAt(0) == 2)
    val codes = mutableListOf(if (isPairs) 105 else 104)
    var i = 0
    while (i < value.length) {
        val digits = digitsAt(i)
        if (isPairs && digits >= 2) {
            codes += value.substring(i, i + 2).toInt()
            i += 2
        } else if (isPairs) {
            isPairs = false
            codes += 100
        } else if (digits % 2 == 0 && (digits >= 6 || (digits >= 4 && i + digits == value.length))) {
            isPairs = true
            codes += 99
        } else {
            codes += value[i++] - ' '
        }
    }
    codes += codes.withIndex().sumOf { (index, code) -> code * max(1, index) } % 103
    val widths = codes.joinToString("") { SYMBOLS.substring(it * 6, it * 6 + 6) } + STOP
    return listOf(widths.flatMapIndexed { index, width -> List(width.digitToInt()) { index % 2 == 0 } }.toBooleanArray())
}

// QR code, as in ISO/IEC 18004: the bytes of the text in UTF-8, with error correction level M.

/** For each version from 1: the error correction bytes in a block, and the number of blocks. */
private val correction = intArrayOf(
    10, 16, 26, 18, 24, 16, 18, 22, 22, 26, 30, 22, 22, 24, 24, 28, 28, 26, 26, 26,
    26, 28, 28, 28, 28, 28, 28, 28, 28, 28, 28, 28, 28, 28, 28, 28, 28, 28, 28, 28,
)
private val blockCounts = intArrayOf(
    1, 1, 1, 2, 2, 4, 4, 4, 5, 5, 5, 8, 9, 9, 10, 10, 11, 13, 14, 16,
    17, 17, 18, 20, 21, 23, 25, 26, 28, 29, 31, 33, 35, 37, 38, 40, 43, 45, 47, 49,
)

/** All bytes that a version has room for, with those for error correction. */
private fun capacity(version: Int): Int {
    var modules = (16 * version + 128) * version + 64
    if (version >= 2) {
        val marks = version / 7 + 2
        modules -= (25 * marks - 10) * marks - 55
        if (version >= 7) modules -= 36
    }
    return modules / 8
}

private fun qrCode(value: String): Code? {
    val text = value.toByteArray().map { it.toInt() and 0xFF }
    for (version in 1..40) {
        val room = capacity(version) - correction[version - 1] * blockCounts[version - 1]
        val lengthBits = if (version < 10) 8 else 16
        if (4 + lengthBits + text.size * 8 > room * 8) continue
        val bits = mutableListOf<Int>()
        fun add(value: Int, count: Int) {
            for (i in count - 1 downTo 0) bits += value shr i and 1
        }
        add(4, 4)
        add(text.size, lengthBits)
        for (byte in text) add(byte, 8)
        add(0, minOf(4, room * 8 - bits.size))
        while (bits.size % 8 != 0) bits += 0
        val data = bits.chunked(8) { byte -> byte.fold(0) { sum, bit -> sum * 2 + bit } }.toMutableList()
        var pad = 0xEC
        while (data.size < room) {
            data += pad
            pad = pad xor 0xEC xor 0x11
        }
        return draw(version, withCorrection(version, data))
    }
    return null
}

/** Splits the data into blocks, adds to each what repairs it, and takes a byte from each in turn. */
private fun withCorrection(version: Int, data: List<Int>): List<Int> {
    val count = blockCounts[version - 1]
    val length = correction[version - 1]
    val total = capacity(version)
    val shortBlocks = count - total % count
    val shortLength = total / count - length
    val divisor = divisorOf(length)
    var start = 0
    val blocks = List(count) { index ->
        val end = start + shortLength + if (index < shortBlocks) 0 else 1
        data.subList(start, end).also { start = end }
    }
    val repairs = blocks.map { remainder(it, divisor).toList() }
    fun inTurn(parts: List<List<Int>>, length: Int) = (0 until length).flatMap { i -> parts.mapNotNull { it.getOrNull(i) } }
    return inTurn(blocks, shortLength + 1) + inTurn(repairs, length)
}

/** In the field of 256 numbers that QR codes use. */
private fun multiply(a: Int, b: Int): Int {
    var product = 0
    for (i in 7 downTo 0) product = (product shl 1) xor ((product shr 7) * 0x11D) xor ((b shr i and 1) * a)
    return product
}

private fun divisorOf(degree: Int): IntArray {
    val result = IntArray(degree).apply { this[degree - 1] = 1 }
    var root = 1
    repeat(degree) {
        for (j in result.indices) result[j] = multiply(result[j], root) xor (result.getOrNull(j + 1) ?: 0)
        root = multiply(root, 2)
    }
    return result
}

private fun remainder(data: List<Int>, divisor: IntArray): IntArray {
    var result = IntArray(divisor.size)
    for (byte in data) {
        val factor = byte xor result[0]
        result = IntArray(divisor.size) { (result.getOrNull(it + 1) ?: 0) xor multiply(divisor[it], factor) }
    }
    return result
}

private val masks = listOf<(Int, Int) -> Boolean>(
    { x, y -> (x + y) % 2 == 0 },
    { _, y -> y % 2 == 0 },
    { x, _ -> x % 3 == 0 },
    { x, y -> (x + y) % 3 == 0 },
    { x, y -> (x / 3 + y / 2) % 2 == 0 },
    { x, y -> x * y % 2 + x * y % 3 == 0 },
    { x, y -> (x * y % 2 + x * y % 3) % 2 == 0 },
    { x, y -> ((x + y) % 2 + x * y % 3) % 2 == 0 },
)

private fun draw(version: Int, data: List<Int>): Code {
    val size = version * 4 + 17
    val base = List(size) { BooleanArray(size) }
    val isFixed = List(size) { BooleanArray(size) }
    fun set(x: Int, y: Int, isDark: Boolean, code: Code = base) {
        if (x !in 0 until size || y !in 0 until size) return
        code[y][x] = isDark
        isFixed[y][x] = true
    }
    // A square of rings around a point. `light` names the rings that are light.
    fun rings(x: Int, y: Int, radius: Int, vararg light: Int) {
        for (dy in -radius..radius) for (dx in -radius..radius) set(x + dx, y + dy, max(abs(dx), abs(dy)) !in light)
    }
    for (i in 0 until size) {
        set(6, i, i % 2 == 0)
        set(i, 6, i % 2 == 0)
    }
    rings(3, 3, 4, 2, 4)
    rings(size - 4, 3, 4, 2, 4)
    rings(3, size - 4, 4, 2, 4)
    val marks = marksOf(version)
    val last = marks.lastIndex
    for ((i, x) in marks.withIndex()) for ((j, y) in marks.withIndex()) {
        // Not where the three large squares are.
        if (!((i == 0 && (j == 0 || j == last)) || (i == last && j == 0))) rings(x, y, 2, 1)
    }
    fun format(mask: Int, code: Code) {
        // Level M is 0.
        var rest = mask
        repeat(10) { rest = (rest shl 1) xor ((rest shr 9) * 0x537) }
        val bits = ((mask shl 10) or rest) xor 0x5412
        for (i in 0 until 15) {
            val isDark = bits shr i and 1 == 1
            if (i < 8) set(8, if (i < 6) i else i + 1, isDark, code) else set(if (i == 8) 7 else 14 - i, 8, isDark, code)
            if (i < 8) set(size - 1 - i, 8, isDark, code) else set(8, size - 15 + i, isDark, code)
        }
        set(8, size - 8, true, code)
    }
    format(0, base)
    if (version >= 7) {
        var rest = version
        repeat(12) { rest = (rest shl 1) xor ((rest shr 11) * 0x1F25) }
        val bits = (version shl 12) or rest
        for (i in 0 until 18) {
            val far = size - 11 + i % 3
            val isDark = bits shr i and 1 == 1
            set(far, i / 3, isDark)
            set(i / 3, far, isDark)
        }
    }
    // Up and down in columns of two, from the lower right corner.
    var bit = 0
    for (right in (size - 1 downTo 8 step 2) + listOf(5, 3, 1)) {
        val isUp = (right + 1) and 2 == 0
        for (i in 0 until size) {
            val y = if (isUp) size - 1 - i else i
            for (x in listOf(right, right - 1)) {
                if (isFixed[y][x]) continue
                base[y][x] = (data.getOrNull(bit shr 3) ?: 0) shr (7 - (bit and 7)) and 1 == 1
                bit++
            }
        }
    }
    return masks.mapIndexed { index, mask ->
        val code = base.mapIndexed { y, row -> BooleanArray(size) { x -> if (isFixed[y][x]) row[x] else row[x] != mask(x, y) } }
        format(index, code)
        code
    }.minBy(::penaltyOf)
}

/** The middles of the small squares, across and down. */
private fun marksOf(version: Int): List<Int> {
    if (version == 1) return emptyList()
    val count = version / 7 + 2
    // Rounded up to an even number.
    val step = if (version == 32) 26 else (version * 4 + 4 + count * 2 - 3) / (count * 2 - 2) * 2
    return listOf(6) + List(count - 1) { version * 4 + 10 - (count - 2 - it) * step }
}

/** How hard a code is to scan: long lines, blocks, what looks like a corner, and too much of one color. */
private fun penaltyOf(code: Code): Int {
    val size = code.size
    var penalty = 0
    var dark = 0
    for (isAcross in listOf(true, false)) for (a in 0 until size) {
        var run = 0
        var recent = 0
        for (b in 0 until size) {
            val isDark = if (isAcross) code[a][b] else code[b][a]
            run = if (b > 0 && isDark == (recent and 1 == 1)) run + 1 else 1
            if (run == 5) penalty += 3 else if (run > 5) penalty++
            recent = (recent shl 1 or if (isDark) 1 else 0) and 0x7FF
            if (b >= 10 && (recent == 0b10111010000 || recent == 0b00001011101)) penalty += 40
            if (!isAcross) continue
            if (isDark) dark++
            if (a > 0 && b > 0 && isDark == code[a - 1][b] && isDark == code[a][b - 1] && isDark == code[a - 1][b - 1]) penalty += 3
        }
    }
    return penalty + abs(dark * 20 - size * size * 10) / (size * size) * 10
}
