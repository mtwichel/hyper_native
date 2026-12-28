package dev.hypernative.core

import java.io.IOException
import java.net.InetAddress
import java.net.ServerSocket
import java.net.URI
import kotlin.concurrent.thread
import kotlinx.coroutines.runBlocking
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertThrows
import org.junit.Test

/** Against a real server. The same as in HTTPTransportTests.swift and http_transport_test.dart. */
class HttpTransportTest {
    private val requests = mutableListOf<String>()
    private val socket = ServerSocket(0, 50, InetAddress.getByName("127.0.0.1"))
    private val base = "http://127.0.0.1:${socket.localPort}"
    private val transport = HttpTransport()

    init {
        thread(isDaemon = true) {
            while (!socket.isClosed) try {
                socket.accept().use { connection ->
                    val lines = connection.getInputStream().bufferedReader()
                    val (method, path) = lines.readLine().split(" ")
                    val headers = generateSequence { lines.readLine() }.takeWhile { it.isNotEmpty() }
                        .associate { it.substringBefore(":").lowercase() to it.substringAfter(": ") }
                    val body = CharArray(headers["content-length"]?.toInt() ?: 0).also { lines.read(it) }.concatToString()
                    requests += "$method $path $body [${headers["cookie"]}] [${headers["authorization"]}]"
                    val (status, extra) = when (path) {
                        "/in" -> "303 See Other" to "Location: /me\r\nSet-Cookie: a=1; Path=/; Max-Age=60\r\nSet-Cookie: a=2; Path=/\r\n"
                        "/moved" -> "307 Moved" to "Location: $base/me\r\n"
                        "/away" -> "302 Found" to "Location: http://localhost:${socket.localPort}/stolen\r\n"
                        "/loop" -> "302 Found" to "Location: /loop\r\n"
                        else -> "200 OK" to ""
                    }
                    connection.getOutputStream().write("HTTP/1.1 $status\r\n${extra}Content-Length: 2\r\nConnection: close\r\n\r\nok".toByteArray())
                }
            } catch (_: IOException) {
            }
        }
    }

    @After fun stop() = socket.close()

    private fun send(method: String, path: String, body: String? = null) = runBlocking {
        transport.send(Request(method, URI(base + path), mapOf("Authorization" to "Bearer t"), body))
    }

    @Test fun aRedirectKeepsItsCookiesAndTheToken() {
        val response = send("POST", "/in", "name=x")
        assertEquals("$base/me", response.url.toString())
        assertEquals(listOf("POST /in name=x [null] [Bearer t]", "GET /me  [a=2] [Bearer t]"), requests)
        send("PUT", "/moved", "b=1")
        assertEquals("PUT /me b=1 [a=2] [Bearer t]", requests.last())
    }

    @Test fun anotherServerIsNeverAsked() {
        assertThrows(IOException::class.java) { send("GET", "/away") }
        assertEquals(1, requests.size)
    }

    @Test fun redirectsEnd() {
        assertThrows(IOException::class.java) { send("GET", "/loop") }
    }
}
