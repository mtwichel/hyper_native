package dev.hypernative.core

import java.io.IOException
import java.net.HttpURLConnection
import java.net.URI
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

/** One file for a storage service, at an address that the app's own server made for it. */
internal class Upload(val url: URI, val headers: Map<String, String>, val reference: String)

/** Sends a file with PUT, and returns the status. It must send no cookies and no token. */
internal fun interface Uploader {
    suspend fun send(upload: Upload, file: PickedFile, onProgress: (Float) -> Unit): Int
}

internal class UploadException(cause: Exception? = null) : Exception("The file was not uploaded", cause)

/** Knows nothing of the app's server, and follows no redirect, since the address is for one place. */
internal val uploadFile = Uploader { upload, file, onProgress ->
    withContext(Dispatchers.IO) {
        val connection = upload.url.toURL().openConnection() as HttpURLConnection
        try {
            connection.requestMethod = "PUT"
            connection.instanceFollowRedirects = false
            connection.connectTimeout = 20_000
            connection.readTimeout = 60_000
            connection.doOutput = true
            connection.setFixedLengthStreamingMode(file.size)
            upload.headers.forEach(connection::setRequestProperty)
            connection.outputStream.use { out ->
                file.open().use { input ->
                    val buffer = ByteArray(65536)
                    var sent = 0L
                    while (true) {
                        val size = input.read(buffer)
                        if (size < 0) break
                        out.write(buffer, 0, size)
                        sent += size
                        onProgress(sent.toFloat() / file.size)
                    }
                }
            }
            connection.responseCode
        } finally {
            connection.disconnect()
        }
    }
}

/** What an `<upload>` asks for. The user's cookies and token are for the app's own server alone. */
internal fun parseUpload(root: Element, base: URI, type: String): Upload {
    val url = try {
        base.resolve(root["url"].orEmpty())
    } catch (e: IllegalArgumentException) {
        throw UploadException(e)
    }
    val isSafe = url.host != null && (url.scheme == "https" || (url.scheme == "http" && base.scheme == "http"))
    if (root["url"].isNullOrEmpty() || !isSafe) throw UploadException(IOException("An <upload> needs an https url"))
    val listed = root.children.filter { it.tag == "header" && it["name"]?.lowercase() !in setOf(null, "cookie", "authorization") }
        .associate { it["name"]!! to it["value"].orEmpty() }
    val headers = if (listed.keys.any { it.equals("Content-Type", ignoreCase = true) }) listed else listed + ("Content-Type" to type)
    return Upload(url, headers, root["ref"] ?: throw UploadException(IOException("An <upload> needs a ref")))
}
