package dev.hypernative.core

import android.content.Context
import java.io.File
import java.io.IOException
import java.net.URI
import java.time.DateTimeException
import java.time.LocalDateTime
import java.time.ZoneOffset
import org.json.JSONArray
import org.json.JSONException
import org.json.JSONObject

/**
 * Keeps cookies as a browser does (RFC 6265). Those with a `Max-Age` or `Expires` are also
 * written to [file], and are there again the next time the app starts.
 */
class CookieJar(private val file: File? = null, private val now: () -> Long = System::currentTimeMillis) {
    private class Cookie(
        val name: String,
        val value: String,
        val domain: String,
        /** Whether only [domain] itself gets it, and not what is under it. */
        val isHostOnly: Boolean,
        val path: String,
        val isSecure: Boolean,
        /** Milliseconds since 1970. Null for as long as the process lives. */
        val expires: Long?,
    ) {
        fun replaces(other: Cookie) = name == other.name && domain == other.domain && path == other.path
    }

    private val cookies = mutableListOf<Cookie>()

    init {
        try {
            if (file?.exists() == true) JSONArray(file.readText()).let { saved ->
                for (i in 0 until saved.length()) cookies += saved.getJSONObject(i).run {
                    Cookie(
                        getString("name"), getString("value"), getString("domain"), getBoolean("hostOnly"),
                        getString("path"), getBoolean("secure"), getLong("expires"),
                    )
                }
            }
        } catch (_: JSONException) {
            cookies.clear()
        } catch (_: IOException) {
        }
    }

    /** The `Cookie` header for a request, or null if there is nothing to send. */
    @Synchronized
    fun header(url: URI): String? {
        cookies.removeAll { it.expires != null && it.expires <= now() }
        val path = url.rawPath.orEmpty().ifEmpty { "/" }
        val host = url.host.lowercase()
        return cookies
            .filter { cookie ->
                (host == cookie.domain || (!cookie.isHostOnly && isUnder(host, cookie.domain))) &&
                    (!cookie.isSecure || url.scheme == "https") && covers(cookie.path, path)
            }
            // The most specific one first. This keeps the order of the others.
            .sortedByDescending { it.path.length }
            .joinToString("; ") { "${it.name}=${it.value}" }
            .ifEmpty { null }
    }

    /** Takes in the `Set-Cookie` headers of a response from [url]. */
    @Synchronized
    fun store(headers: List<String>, url: URI) {
        if (headers.isEmpty()) return
        for (header in headers) {
            val cookie = parse(header, url) ?: continue
            val old = cookies.indexOfFirst(cookie::replaces)
            if (old >= 0) cookies[old] = cookie else cookies += cookie
        }
        cookies.removeAll { it.expires != null && it.expires <= now() }
        save()
    }

    /** Forgets every cookie, for every server. */
    @Synchronized
    fun clear() {
        cookies.clear()
        save()
    }

    private fun save() {
        if (file == null) return
        val saved = JSONArray()
        for (cookie in cookies) {
            if (cookie.expires == null) continue
            saved.put(
                JSONObject().put("name", cookie.name).put("value", cookie.value).put("domain", cookie.domain)
                    .put("hostOnly", cookie.isHostOnly).put("path", cookie.path).put("secure", cookie.isSecure)
                    .put("expires", cookie.expires),
            )
        }
        try {
            // The old file stays whole if the app ends halfway.
            val new = File(file.path + ".new")
            new.writeText(saved.toString())
            if (!new.renameTo(file)) throw IOException("Could not replace $file")
        } catch (_: IOException) {
            // They still count until the process ends.
        }
    }

    private fun parse(header: String, url: URI): Cookie? {
        val parts = header.split(";")
        val name = parts[0].substringBefore("=", "").trim()
        if (name.isEmpty()) return null
        val attributes = parts.drop(1).associate {
            it.substringBefore("=").trim().lowercase() to it.substringAfter("=", "").trim()
        }

        val host = url.host.lowercase()
        val domain = attributes["domain"].orEmpty().removePrefix(".").lowercase()
        // A server can't set a cookie for another one.
        if (domain.isNotEmpty() && domain != host && !isUnder(host, domain)) return null
        val isSecure = "secure" in attributes
        if (isSecure && url.scheme != "https") return null

        val maxAge = attributes["max-age"]?.toLongOrNull()
        val expires = when {
            maxAge == null -> attributes["expires"]?.let(::parseDate)
            maxAge <= 0 -> 0
            else -> now() + maxAge.coerceAtMost(MAX_AGE) * 1000
        }
        val path = attributes["path"].orEmpty()
        return Cookie(
            name, parts[0].substringAfter("=").trim(), domain.ifEmpty { host }, isHostOnly = domain.isEmpty(),
            path = if (path.startsWith("/")) path else url.rawPath.orEmpty().substringBeforeLast("/").ifEmpty { "/" },
            isSecure, expires,
        )
    }

    companion object {
        /** 400 days, as in browsers. */
        private const val MAX_AGE = 400L * 24 * 60 * 60

        private const val MONTHS = "janfebmaraprmayjunjulaugsepoctnovdec"
        private val date = Regex("""(\d{1,2})[ -]([A-Za-z]{3})[a-z]*[ -](\d{2,4}) (\d{1,2}):(\d{2}):(\d{2})""")
        private var shared: CookieJar? = null

        /** The app's own jar. Its file is private, and Android leaves it out of backups. */
        @Synchronized
        fun shared(context: Context): CookieJar =
            shared ?: CookieJar(File(context.noBackupFilesDir, "hyper_native_cookies.json")).also { shared = it }

        private fun isUnder(host: String, domain: String) =
            host.endsWith(".$domain") && host.any { it.isLetter() } && ':' !in host

        private fun covers(cookie: String, path: String) =
            path == cookie || path.startsWith(if (cookie.endsWith("/")) cookie else "$cookie/")

        /** Such as `Wed, 21 Oct 2026 07:28:00 GMT`. */
        private fun parseDate(text: String): Long? {
            val (day, month, year, hour, minute, second) = date.find(text)?.destructured ?: return null
            val index = MONTHS.indexOf(month.lowercase())
            if (index < 0 || index % 3 != 0) return null
            val short = year.toInt()
            val full = if (short >= 100) short else if (short < 70) 2000 + short else 1900 + short
            return try {
                LocalDateTime.of(full, index / 3 + 1, day.toInt(), hour.toInt(), minute.toInt(), second.toInt())
                    .toInstant(ZoneOffset.UTC).toEpochMilli()
            } catch (_: DateTimeException) {
                null
            }
        }
    }
}
