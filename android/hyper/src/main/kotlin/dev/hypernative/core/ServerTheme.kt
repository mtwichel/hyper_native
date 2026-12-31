package dev.hypernative.core

import java.net.URI
import org.json.JSONException
import org.json.JSONObject

/** The colors in a `<theme>`, by name. Whatever it leaves out stays as the app has it. */
internal data class ServerTheme(val colors: Map<String, Pair> = emptyMap()) {
    /** Both as `0xAARRGGBB`, and opaque. */
    data class Pair(val light: Int, val dark: Int)

    companion object {
        private val hex = Regex("#[0-9a-fA-F]{6}")

        private fun parse(text: String?) = text?.takeIf(hex::matches)?.let { it.drop(1).toInt(16) or (0xFF shl 24) }

        /** Leaves out a color that can't be read, so that one mistake doesn't cost the others. */
        fun of(root: Element) = ServerTheme(
            buildMap {
                for (element in root.children) {
                    if (element.tag != "color") continue
                    val name = element["name"] ?: continue
                    val light = parse(element["value"]) ?: continue
                    val dark = parse(element["dark"] ?: element["value"]) ?: continue
                    put(name, Pair(light, dark))
                }
            },
        )
    }
}

/** The last `<theme>` from the server, which the app opens with the next time. */
internal class SavedTheme(val url: URI, val etag: String?, val markup: ByteArray) {
    fun toJson() = JSONObject().put("url", url.toString()).putOpt("etag", etag).put("markup", String(markup)).toString()

    companion object {
        /** One that can't be read is as good as none. */
        fun of(json: String): SavedTheme? = try {
            JSONObject(json).run {
                SavedTheme(URI.create(getString("url")), if (has("etag")) getString("etag") else null, getString("markup").toByteArray())
            }
        } catch (_: JSONException) {
            null
        } catch (_: IllegalArgumentException) {
            null
        }
    }
}
