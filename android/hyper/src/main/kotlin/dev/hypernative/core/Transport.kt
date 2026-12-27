package dev.hypernative.core

import java.net.HttpURLConnection
import java.net.URI
import java.net.URLEncoder
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

class Request(val method: String, val url: URI, val headers: Map<String, String>, val body: String?)

/** [headers] has lowercase names. [url] is the last one, after any redirects. */
class Response(val status: Int, val url: URI, val headers: Map<String, String>, val body: ByteArray)

/** How requests reach the server. Tests replace it. */
fun interface Transport {
    suspend fun send(request: Request): Response
}

class HttpTransport : Transport {
    override suspend fun send(request: Request): Response = withContext(Dispatchers.IO) {
        val connection = request.url.toURL().openConnection() as HttpURLConnection
        try {
            connection.requestMethod = request.method
            connection.connectTimeout = 20_000
            connection.readTimeout = 20_000
            // Nothing is cached yet: see "Staleness, and later caching" in docs/protocol.md.
            connection.useCaches = false
            request.headers.forEach(connection::setRequestProperty)
            if (request.body != null) {
                connection.doOutput = true
                connection.outputStream.use { it.write(request.body.toByteArray()) }
            }
            val status = connection.responseCode
            val stream = if (status >= 400) connection.errorStream else connection.inputStream
            val headers = connection.headerFields.filterKeys { it != null }
                .map { (name, values) -> name.lowercase() to values.joinToString(", ") }.toMap()
            Response(status, connection.url.toURI(), headers, stream?.use { it.readBytes() } ?: ByteArray(0))
        } finally {
            connection.disconnect()
        }
    }
}

internal fun encodeForm(fields: List<Pair<String, String>>) = fields.joinToString("&") { (name, value) ->
    "${URLEncoder.encode(name, "UTF-8")}=${URLEncoder.encode(value, "UTF-8")}"
}

/** The strings in a header such as `"orders", "bag"`. */
internal fun Response.quotedList(header: String): Set<String> =
    headers[header].orEmpty().split(",").map { it.trim(' ', '"') }.filterTo(mutableSetOf()) { it.isNotEmpty() }
