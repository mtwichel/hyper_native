package dev.hypernative.core

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue

/** What the controls in a `HyperPreview` would have sent, in order. */
class SentRequests {
    /** Such as `GET /menu?page=2` and `POST /bag size=large&milk=oat`. A form with files has only its address. */
    var requests by mutableStateOf<List<String>>(emptyList())
        private set

    /** Answers every request with nothing, which changes nothing. */
    internal val transport = Transport { request ->
        val address = request.url.rawPath + request.url.rawQuery?.let { "?$it" }.orEmpty()
        val body = request.body?.takeIf { it.isNotEmpty() }?.let { " $it" }.orEmpty()
        requests += "${request.method} $address$body"
        Response(204, request.url, emptyMap(), ByteArray(0))
    }
}

internal object NoStorage : CacheStorage {
    override suspend fun read(file: String): ByteArray? = null
    override fun write(file: String, data: ByteArray) {}
    override fun delete(files: List<String>) {}
    override fun keepOnly(files: Set<String>) {}
}
