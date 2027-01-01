package dev.hypernative.core

import java.io.ByteArrayOutputStream
import java.io.InputStream
import java.util.UUID
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

/** A file that the user chose. [size] is in bytes, and [open] reads it from where it is. */
class PickedFile(val name: String, val type: String, val size: Long, val open: () -> InputStream) {
    /** What the server calls it once it has been uploaded, until its form is saved. */
    internal var reference: String? = null
}

/** A value of a form, or a file until it has been uploaded to the address in [upload]. */
internal class Part(val name: String, var text: String?, val file: PickedFile?, val upload: String?, val uid: Int)

/** A size as people write it. Rounded down, so that nothing larger is promised. */
internal fun sizeText(bytes: Long, words: HyperWords): String {
    if (bytes < 1000) return words.bytes(bytes.toInt())
    val (unit, name) = if (bytes >= 1_000_000) 1_000_000 to "MB" else 1000 to "KB"
    val tenths = bytes * 10 / unit
    return "${tenths / 10}${if (tenths % 10 == 0L) "" else ".${tenths % 10}"} $name"
}

/** What `accept` allows, such as `.jpg,.pdf`, as types. [typeOf] knows those of endings without their dot. */
internal fun acceptedTypes(accept: String?, typeOf: (String) -> String?): List<String> =
    accept.orEmpty().split(",").map { it.trim().lowercase() }.filter { it.isNotEmpty() }
        .mapNotNull { if (it.startsWith(".")) typeOf(it.drop(1)) else it }.distinct().ifEmpty { listOf("*/*") }

/** What a request carries. [onProgress] gets how much has been sent, from 0 to 1. */
internal class RequestBody(
    val type: String, val text: String? = null, val bytes: ByteArray? = null, val onProgress: ((Float) -> Unit)? = null,
)

internal suspend fun multipart(parts: List<Part>, onProgress: (Float) -> Unit): RequestBody = withContext(Dispatchers.IO) {
    val boundary = "hyper-${UUID.randomUUID()}"
    fun quoted(text: String) = '"' + text.replace("\"", "%22").replace("\r", "%0D").replace("\n", "%0A") + '"'
    val out = ByteArrayOutputStream()
    fun write(text: String) = out.write(text.toByteArray())
    for (part in parts) {
        write("--$boundary\r\nContent-Disposition: form-data; name=${quoted(part.name)}")
        if (part.text == null && part.file != null) {
            write("; filename=${quoted(part.file.name)}\r\nContent-Type: ${part.file.type}\r\n\r\n")
            part.file.open().use { it.copyTo(out) }
        } else {
            write("\r\n\r\n${part.text}")
        }
        write("\r\n")
    }
    write("--$boundary--\r\n")
    RequestBody("multipart/form-data; boundary=$boundary", bytes = out.toByteArray(), onProgress = onProgress)
}
