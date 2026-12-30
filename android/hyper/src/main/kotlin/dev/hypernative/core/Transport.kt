package dev.hypernative.core

import java.io.IOException
import java.net.HttpURLConnection
import java.net.URI
import java.net.URLEncoder
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

/** With files, [bytes] has the body, and [onProgress] gets how much of it has been sent, from 0 to 1, on any thread. */
class Request(
    val method: String, val url: URI, val headers: Map<String, String>, val body: String?,
    val bytes: ByteArray? = null, val onProgress: ((Float) -> Unit)? = null,
)

/** [headers] has lowercase names. [url] is the last one, after any redirects. */
class Response(val status: Int, val url: URI, val headers: Map<String, String>, val body: ByteArray)

/** A redirect that is not followed. */
class RedirectException(message: String) : IOException(message)

/** How requests reach the server, or an [IOException] if they don't. Tests replace it. */
fun interface Transport {
    suspend fun send(request: Request): Response
}

/** Another origin is another server, which must not get this one's cookies and tokens. */
internal fun URI.hasSameOrigin(other: URI): Boolean {
    fun port(url: URI) = if (url.port >= 0) url.port else if (url.scheme == "https") 443 else 80
    return scheme.equals(other.scheme, ignoreCase = true) && host.equals(other.host, ignoreCase = true) &&
        port(this) == port(other)
}

/** Sends real requests, and keeps cookies in [cookies]. */
class HttpTransport(private val cookies: CookieJar = CookieJar()) : Transport {
    override suspend fun send(request: Request): Response = withContext(Dispatchers.IO) {
        var next = request
        // Redirects are followed here, since each step may set cookies and must stay on this server.
        repeat(MAX_REDIRECTS) {
            val response = sendOnce(next)
            val location = response.headers["location"]
            if (response.status !in REDIRECTS || location == null) return@withContext response
            val url = next.url.resolve(location)
            if (!url.hasSameOrigin(next.url)) throw RedirectException("Redirected to another server: ${url.host}")
            val becomesGet = response.status == 303 || (response.status in 301..302 && next.method == "POST")
            next = if (becomesGet) {
                Request("GET", url, next.headers - "Content-Type", null)
            } else {
                Request(next.method, url, next.headers, next.body, next.bytes, next.onProgress)
            }
        }
        throw RedirectException("Too many redirects")
    }

    private fun sendOnce(request: Request): Response {
        val connection = request.url.toURL().openConnection() as HttpURLConnection
        try {
            connection.requestMethod = request.method
            connection.instanceFollowRedirects = false
            connection.connectTimeout = 20_000
            connection.readTimeout = 20_000
            // ScreenCache does this, with rules of its own.
            connection.useCaches = false
            request.headers.forEach(connection::setRequestProperty)
            cookies.header(request.url)?.let { connection.setRequestProperty("Cookie", it) }
            (request.bytes ?: request.body?.toByteArray())?.let { connection.write(it, request.onProgress) }
            val status = connection.responseCode
            val stream = if (status >= 400) connection.errorStream else connection.inputStream
            val fields = connection.headerFields.filterKeys { it != null }.mapKeys { it.key.lowercase() }
            // One by one, since the order counts and `headerFields` does not promise any.
            val setCookies = generateSequence(0) { it + 1 }
                .takeWhile { it == 0 || connection.getHeaderField(it) != null }
                .filter { connection.getHeaderFieldKey(it).equals("Set-Cookie", ignoreCase = true) }
                .map { connection.getHeaderField(it) }
            cookies.store(setCookies.toList(), request.url)
            val headers = fields.mapValues { (_, values) -> values.joinToString(", ") }
            return Response(status, request.url, headers, stream?.use { it.readBytes() } ?: ByteArray(0))
        } finally {
            connection.disconnect()
        }
    }

    private fun HttpURLConnection.write(body: ByteArray, onProgress: ((Float) -> Unit)?) {
        doOutput = true
        if (onProgress == null) return outputStream.use { it.write(body) }
        // Otherwise all of it is collected first, and sent only at the end.
        setFixedLengthStreamingMode(body.size)
        outputStream.use {
            for (start in body.indices step CHUNK) {
                val size = minOf(CHUNK, body.size - start)
                it.write(body, start, size)
                onProgress((start + size).toFloat() / body.size)
            }
        }
    }

    private companion object {
        const val CHUNK = 65536
        const val MAX_REDIRECTS = 10
        val REDIRECTS = setOf(301, 302, 303, 307, 308)
    }
}

internal fun encodeForm(fields: List<Pair<String, String>>) = fields.joinToString("&") { (name, value) ->
    "${URLEncoder.encode(name, "UTF-8")}=${URLEncoder.encode(value, "UTF-8")}"
}

/** The strings in a header such as `"orders", "bag"`. */
internal fun Response.quotedList(header: String): Set<String> =
    headers[header].orEmpty().split(",").map { it.trim(' ', '"') }.filterTo(mutableSetOf()) { it.isNotEmpty() }
