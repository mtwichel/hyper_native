package dev.hypernative.core

import android.content.Context
import java.io.File
import java.io.IOException
import java.net.URI
import java.util.UUID
import java.util.concurrent.Executors
import kotlinx.coroutines.asCoroutineDispatcher
import kotlinx.coroutines.withContext
import org.json.JSONArray
import org.json.JSONException
import org.json.JSONObject

/**
 * A screen or shell that the server allowed the app to keep. [key] is its kind, `app` or `screen`,
 * and its URL. [file] has the markup. [madeAt] is when the server made the answer, in milliseconds.
 */
internal data class Copy(
    val key: String,
    val url: URI,
    val file: String,
    val size: Int,
    val etag: String?,
    val groups: Set<String>,
    val times: CacheTimes,
    val madeAt: Long,
    val usedAt: Long,
) {
    enum class Use { Fresh, WhileRevalidating, OnError }

    /** How it may be used now. Null if only its `ETag` is of any use. */
    fun use(now: Long): Use? {
        val age = (now - madeAt) / 1000.0
        return when {
            age < times.maxAge -> Use.Fresh
            age < times.maxAge + times.whileRevalidating -> Use.WhileRevalidating
            canCover(now) -> Use.OnError
            else -> null
        }
    }

    /** Whether it may be shown when the server can't be reached. */
    fun canCover(now: Long) = (now - madeAt) / 1000.0 < times.maxAge + times.onError

    /** Also when the clock was moved back to before the copy was made. */
    fun isOver(now: Long) = now < madeAt || use(now) == null
}

/** What `Cache-Control` allows, in seconds. */
internal data class CacheTimes(val maxAge: Double, val whileRevalidating: Double, val onError: Double) {
    companion object {
        /** Null if the answer may not be kept. */
        fun parse(header: String): CacheTimes? {
            val values = header.split(",").associate {
                it.substringBefore("=").trim().lowercase() to it.substringAfter("=", "").trim(' ', '"')
            }
            fun seconds(name: String) = values[name]?.toLongOrNull()?.coerceAtLeast(0)?.toDouble() ?: 0.0
            val mayBeStale = "must-revalidate" !in values
            val times = CacheTimes(
                seconds("max-age"),
                if (mayBeStale) seconds("stale-while-revalidate") else 0.0,
                if (mayBeStale) seconds("stale-if-error") else 0.0,
            )
            val isAllowed = "no-store" !in values && "no-cache" !in values
            return times.takeIf { isAllowed && it.maxAge + it.whileRevalidating + it.onError > 0 }
        }
    }
}

/** Where a [ScreenCache] keeps its files. What is asked for first happens first. */
internal interface CacheStorage {
    suspend fun read(file: String): ByteArray?
    fun write(file: String, data: ByteArray)
    fun delete(files: List<String>)

    /** Deletes every file but these. */
    fun keepOnly(files: Set<String>)
}

internal class Found(val copy: Copy, val data: ByteArray)

/**
 * The rules for "The on-device cache" in docs/protocol.md that are about keeping copies. [HyperApp]
 * has those about showing them. Use it from one thread. [now] is in milliseconds.
 */
internal class ScreenCache(
    private val storage: CacheStorage,
    private val limit: Int = 20_000_000,
    val now: () -> Long = System::currentTimeMillis,
) {
    private var isOpen = false
    private var reader = ""
    private var copies = mapOf<String, Copy>()

    /** Whether any copy was made with a token. */
    var hasToken = false
        private set

    /** Counts what makes copies out of date, so that an answer from before is not kept. */
    var clock = 0
        private set
    private val changed = mutableMapOf<String, Int>()
    private var clearedAt = 0

    /** Reads what earlier runs kept. */
    suspend fun open(reader: String) {
        if (!isOpen) {
            val data = storage.read(INDEX)
            // Another view may have been first.
            if (!isOpen) {
                isOpen = true
                if (data != null) read(data)
                storage.keepOnly(copies.values.mapTo(mutableSetOf(INDEX, THEME)) { it.file })
            }
        }
        keepFor(reader)
        remove { it.isOver(now()) }
    }

    suspend fun theme(): SavedTheme? = storage.read(THEME)?.let { SavedTheme.of(String(it)) }

    fun keepTheme(theme: SavedTheme?) {
        if (theme == null) storage.delete(listOf(THEME)) else storage.write(THEME, theme.toJson().toByteArray())
    }

    /** Forgets everything made for another [reader]: other components, or another time zone or language. */
    fun keepFor(reader: String) {
        if (this.reader == reader) return
        clear()
        this.reader = reader
    }

    private fun key(kind: String, url: URI) = "$kind ${url.toString().substringBefore('#')}"

    fun contains(kind: String, url: URI) = key(kind, url) in copies

    suspend fun find(kind: String, url: URI): Found? {
        val key = key(kind, url)
        val copy = copies[key]?.takeUnless { it.isOver(now()) } ?: return null
        copies = copies + (key to copy.copy(usedAt = now()))
        val data = storage.read(copy.file)
        if (data == null) remove { it.file == copy.file }
        // It may have gone in the meantime.
        return if (data != null && copies[key]?.file == copy.file) Found(copy, data) else null
    }

    /** Keeps an answer if it may be kept. [since] is the [clock] when the request was sent. */
    fun store(kind: String, asked: URI, response: Response, since: Int, withToken: Boolean) {
        val key = key(kind, response.url)
        val askedKey = key(kind, asked)
        remove { it.key == key || it.key == askedKey }
        val groups = response.quotedList("cache-groups")
        val times = CacheTimes.parse(response.headers["cache-control"].orEmpty()) ?: return
        val size = response.body.size
        if ("*" in response.headers["vary"].orEmpty() || size > limit || !isUnchanged(response.url, groups, since)) return

        val copy = Copy(
            key, response.url, "${UUID.randomUUID()}.xml", size, response.headers["etag"], groups, times,
            madeAt(response), now(),
        )
        copies = copies + (key to copy)
        hasToken = hasToken || withToken
        storage.write(copy.file, response.body)
        var total = copies.values.sumOf { it.size }
        val dropped = copies.values.sortedBy { it.usedAt }.filter { it.key != key }
            .takeWhile { old -> (total > limit).also { if (it) total -= old.size } }.map { it.key }
        if (dropped.isEmpty()) save() else remove { it.key in dropped }
    }

    /** The copy after a 304, which makes it new again. */
    fun confirm(copy: Copy, response: Response, since: Int): Copy {
        val header = response.headers["cache-control"]
        val times = if (header == null) copy.times else CacheTimes.parse(header)
        val new = copy.copy(
            madeAt = madeAt(response), times = times ?: copy.times,
            groups = if ("cache-groups" in response.headers) response.quotedList("cache-groups") else copy.groups,
        )
        if (copies[copy.key]?.file == copy.file) {
            if (times != null && isUnchanged(new.url, new.groups, since)) {
                copies = copies + (copy.key to new)
                save()
            } else {
                remove { it.key == copy.key }
            }
        }
        return new
    }

    private fun madeAt(response: Response) =
        now() - (response.headers["age"]?.trim()?.toLongOrNull()?.coerceAtLeast(0) ?: 0) * 1000

    private fun isUnchanged(url: URI, groups: Set<String>, since: Int) =
        clearedAt <= since && (changed[key("url", url)] ?: 0) <= since &&
            groups.all { (changed["group $it"] ?: 0) <= since }

    /** After a successful change that was sent to [url]. */
    fun invalidate(groups: Set<String>, url: URI) {
        clock++
        changed[key("url", url)] = clock
        groups.forEach { changed["group $it"] = clock }
        remove { copy -> copy.groups.any { it in groups } || key("url", copy.url) == key("url", url) }
    }

    fun delete(kind: String, url: URI) = remove { it.key == key(kind, url) }

    /** Forgets everything, such as when someone else may be signed in. */
    fun clear() {
        clearedAt = ++clock
        changed.clear()
        copies = emptyMap()
        hasToken = false
        save()
        storage.keepOnly(setOf(INDEX, THEME))
    }

    private fun remove(isGone: (Copy) -> Boolean) {
        val gone = copies.values.filter(isGone)
        if (gone.isEmpty()) return
        copies = copies - gone.map { it.key }.toSet()
        // In this order, the index never names a file that has gone.
        save()
        storage.delete(gone.map { it.file })
    }

    private fun save() {
        val list = copies.values.map {
            JSONObject().put("key", it.key).put("url", it.url.toString()).put("file", it.file).put("size", it.size)
                .putOpt("etag", it.etag).put("groups", JSONArray(it.groups)).put("maxAge", it.times.maxAge)
                .put("whileRevalidating", it.times.whileRevalidating).put("onError", it.times.onError)
                .put("madeAt", it.madeAt).put("usedAt", it.usedAt)
        }
        val index = JSONObject().put("reader", reader).put("hasToken", hasToken).put("copies", JSONArray(list))
        storage.write(INDEX, index.toString().toByteArray())
    }

    /** One that can't be read is as good as none. */
    private fun read(data: ByteArray) {
        try {
            val index = JSONObject(String(data))
            val list = index.getJSONArray("copies")
            val read = List(list.length()) { list.getJSONObject(it) }.map {
                val groups = it.getJSONArray("groups")
                Copy(
                    it.getString("key"), URI.create(it.getString("url")), it.getString("file"), it.getInt("size"),
                    if (it.has("etag")) it.getString("etag") else null,
                    List(groups.length(), groups::getString).toSet(),
                    CacheTimes(it.getDouble("maxAge"), it.getDouble("whileRevalidating"), it.getDouble("onError")),
                    it.getLong("madeAt"), it.getLong("usedAt"),
                )
            }
            reader = index.getString("reader")
            hasToken = index.getBoolean("hasToken")
            copies = read.associateBy { it.key }
        } catch (_: JSONException) {
        } catch (_: IllegalArgumentException) {
        }
    }

    companion object {
        private const val INDEX = "index.json"

        /** Not a copy: it has no times, and stays when the copies are cleared. */
        private const val THEME = "theme.json"
        private val shared = mutableMapOf<String, ScreenCache>()

        /** The one for an app's server, which all its views use. */
        fun shared(context: Context, home: String): ScreenCache = shared.getOrPut(home) {
            val name = UUID.nameUUIDFromBytes(home.toByteArray()).toString()
            ScreenCache(FileCacheStorage(File(context.cacheDir, "hyper_native/$name")))
        }
    }
}

/** Files in a folder that other apps can't read. If one can't be written, there is just no copy. */
internal class FileCacheStorage(private val folder: File) : CacheStorage {
    override suspend fun read(file: String): ByteArray? = withContext(thread) {
        try {
            File(folder, file).readBytes()
        } catch (_: IOException) {
            null
        }
    }

    override fun write(file: String, data: ByteArray) = later {
        folder.mkdirs()
        // So that a file is never half there.
        val new = File(folder, "$file.new")
        new.writeBytes(data)
        new.renameTo(File(folder, file))
    }

    override fun delete(files: List<String>) = later { files.forEach { File(folder, it).delete() } }

    override fun keepOnly(files: Set<String>) = later {
        folder.listFiles().orEmpty().filter { it.name !in files }.forEach { it.delete() }
    }

    private fun later(action: () -> Unit) = thread.executor.execute {
        try {
            action()
        } catch (_: IOException) {
        }
    }

    private companion object {
        val thread = Executors.newSingleThreadExecutor { Thread(it, "HyperNative cache").apply { isDaemon = true } }
            .asCoroutineDispatcher()
    }
}
