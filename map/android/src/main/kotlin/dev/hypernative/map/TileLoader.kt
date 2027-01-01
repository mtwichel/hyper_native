package dev.hypernative.map

import android.content.Context
import android.util.Log
import java.io.ByteArrayInputStream
import java.io.File
import java.io.IOException
import java.io.InputStream
import java.net.HttpURLConnection
import java.net.URI
import java.security.MessageDigest

/** Gets pictures of the map, and keeps them on the device for a week, as the services ask. */
internal class TileLoader(
    private val folder: File,
    private val limit: Long = 50_000_000,
    private val now: () -> Long = System::currentTimeMillis,
    private val fetch: (String) -> ByteArray,
) {
    /** Null if there is no connection, and none from before. The map then has a gap there. */
    fun load(address: String): InputStream? {
        val name = MessageDigest.getInstance("SHA-256").digest(address.toByteArray()).joinToString("") { "%02x".format(it) }
        val file = File(folder, name)
        val age = now() - file.lastModified()
        if (file.exists() && age in 0..WEEK) read(file)?.let { return it }
        val data = try {
            fetch(address)
        } catch (e: IOException) {
            Log.w("HyperNative", "No picture of the map: ${e.message}")
            return read(file)
        }
        // First under another name, so that nobody reads half a file.
        runCatching {
            folder.mkdirs()
            val new = File.createTempFile("new", null, folder)
            new.writeBytes(data)
            new.setLastModified(now())
            if (!new.renameTo(file)) new.delete()
        }
        return ByteArrayInputStream(data)
    }

    private fun read(file: File): InputStream? = runCatching { file.readBytes().inputStream() }.getOrNull()

    /** Deletes the oldest, down to the limit. */
    fun trim() {
        var size = 0L
        folder.listFiles().orEmpty().sortedByDescending { it.lastModified() }.forEach {
            size += it.length()
            if (size > limit) it.delete()
        }
    }

    companion object {
        private const val WEEK = 7 * 24 * 3600 * 1000L

        fun of(context: Context): TileLoader {
            val app = context.applicationContext
            val version = runCatching { app.packageManager.getPackageInfo(app.packageName, 0).versionName }.getOrNull()
            // Services want to know which app asks.
            val agent = "${app.packageName}/${version ?: "0"}"
            return TileLoader(File(app.cacheDir, "hyper-native-map")) { download(it, agent) }
        }

        private fun download(address: String, agent: String): ByteArray {
            val connection = URI(address).toURL().openConnection() as HttpURLConnection
            try {
                connection.connectTimeout = 15_000
                connection.readTimeout = 15_000
                connection.setRequestProperty("User-Agent", agent)
                if (connection.responseCode != 200) throw IOException("Status ${connection.responseCode}")
                return connection.inputStream.use { it.readBytes() }
            } finally {
                connection.disconnect()
            }
        }
    }
}
