package dev.hypernative.core

import java.net.InetAddress
import java.net.ServerSocket
import java.net.URI
import kotlin.concurrent.thread
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/** The same rules as uploads.test.ts, UploadTests.swift and uploads_test.dart. */
class UploadTest {
    private val server = FakeServer()
    private lateinit var app: HyperApp
    private val uploads = mutableListOf<Upload>()
    private var status = 200
    private var during: suspend () -> Unit = {}

    private fun form(field: String = "") = """<screen title="Home"><button id="cancel" close="sheet"/><form id="f" post="/send"><text-field id="note" name="note" value="hi"/>
        <file-field id="photo" name="photo" upload="/uploads" $field/></form><button id="send" submit="f"/></screen>"""
    private val answer = """<upload url="https://storage.test/8f2?s=1" ref="photos/8f2"><header name="X-Kind" value="photo"/>
        <header name="authorization" value="Bearer secret"/><header name="Cookie" value="a=1"/></upload>"""

    private fun test(home: String = form(), block: suspend CoroutineScope.() -> Unit) = runBlocking {
        server.on("GET /", "<app href=\"/home\"/>")
        server.on("GET /home", home)
        server.on("POST /uploads", answer)
        server.on("POST /send", "", status = 204)
        app = HyperApp(
            home = URI("https://shop.test/"), transport = server,
            inputs = mapOf("text-field" to { "" }, "file-field" to { "" }),
            catalogs = listOf("core/1"), scope = this, cache = ScreenCache(MemoryStorage()), token = { "secret" },
            uploader = { upload, _, onProgress ->
                uploads += upload
                onProgress(0.5f)
                during()
                status
            },
        )
        app.start()
        block()
    }

    private val visible get() = app.visibleScreen!!
    private fun find(id: String) = visible.content!!.first { it.id == id }!!
    private suspend fun tap(id: String) = app.tap(find(id), visible).join()
    private val file = PickedFile("a.png", "image/png", 3) { "abc".byteInputStream() }
    private fun pick() = app.pick(file, find("photo"), visible)
    private val asked = "POST /uploads name=a.png&type=image%2Fpng&size=3"
    private val sent = "POST /send note=hi&photo=photos%2F8f2"
    private val failure = "The file could not be uploaded. Please try again."

    @Test fun aFileGoesToTheStorageServiceAndTheFormGetsItsNameThere() = test {
        pick()
        var progress: Float? = null
        during = {
            delay(5)
            progress = visible.progress[find("photo").uid]
        }
        tap("send")
        assertEquals(listOf(asked, sent), server.requests.drop(2))
        assertEquals("Bearer secret", server.tokens.last())
        assertEquals("https://storage.test/8f2?s=1", uploads.single().url.toString())
        assertEquals(0.5f, progress)
    }

    @Test fun theStorageServiceNeverGetsACookieOrAToken() = test {
        pick()
        tap("send")
        assertEquals(mapOf("X-Kind" to "photo", "Content-Type" to "image/png"), uploads.single().headers)
    }

    @Test fun aFailedUploadKeepsTheFormAndCanBeTriedAgain() = test {
        pick()
        status = 403
        tap("send")
        assertEquals(failure, visible.errorMessage)
        assertEquals(asked, server.requests.last())
        assertEquals("a.png", app.value(find("photo"), visible))
        status = 200
        server.on("POST /send", form("error=\"Blurred\""), status = 422)
        tap("send")
        assertEquals(2, uploads.size)
        // The file has arrived, whatever is wrong with the form.
        server.on("POST /send", "", status = 204)
        tap("send")
        assertEquals(2, uploads.size)
        assertEquals(sent, server.requests.last())
        // Once it is saved, the name may no longer be good.
        tap("send")
        assertEquals(3, uploads.size)
    }

    @Test fun theServerCanRefuseAnUploadWithTheForm() = test {
        server.on("POST /uploads", form("error=\"Too many\""), status = 422)
        pick()
        tap("send")
        assertEquals("Too many", find("photo")["error"])
        assertEquals(1, visible.files.size)
        assertTrue(uploads.isEmpty())
        assertEquals(asked, server.requests.last())
    }

    @Test fun anUploadThatIsNotSecureIsRefused() = test {
        server.on("POST /uploads", "<upload url=\"http://storage.test/8f2\" ref=\"8f2\"/>")
        pick()
        tap("send")
        assertTrue(uploads.isEmpty())
        assertEquals(failure, visible.errorMessage)
    }

    @Test fun nothingIsSentIfTheScreenClosesDuringTheUploadOrForNoFile() =
        test("<screen title=\"Home\"><button id=\"edit\" get=\"/edit\" open=\"sheet\"/></screen>") {
            server.on("GET /edit", form())
            tap("edit")
            tap("send")
            assertEquals("POST /send note=hi", server.requests.last())
            pick()
            during = { tap("cancel") }
            tap("send")
            assertEquals(asked, server.requests.last())
        }

    @Test fun theRequestItselfHasTheFileAndNoCookies() = ServerSocket(0, 5, InetAddress.getByName("127.0.0.1")).use { socket ->
        val got = StringBuilder()
        val answering = thread(isDaemon = true) {
            socket.accept().use { connection ->
                val input = connection.getInputStream()
                while (!got.endsWith("\r\n\r\nabc")) got.append(input.read().toChar())
                connection.getOutputStream().write("HTTP/1.1 201 Created\r\nContent-Length: 0\r\nConnection: close\r\n\r\n".toByteArray())
            }
        }
        val root = Element.parse("<upload url=\"http://127.0.0.1:${socket.localPort}/8f2\" ref=\"8f2\"/>".toByteArray())
        val upload = parseUpload(root, URI("http://shop.test/"), "image/png")
        assertEquals(201, runBlocking { uploadFile.send(upload, file) {} })
        answering.join()
        val request = got.toString().lowercase()
        assertTrue(request.startsWith("put /8f2 "))
        assertFalse("cookie:" in request || "authorization:" in request || "hyper-" in request)
    }
}
