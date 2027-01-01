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
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** The same rules as files.test.ts, FileTests.swift and files_test.dart. */
class FileTest {
    private val server = FakeServer()
    private lateinit var app: HyperApp

    /** The last body, with "B" for the boundary. */
    private var last = ""
    private var during: (suspend (Request) -> Unit)? = null
    /** Stands in for Android's own decoder, which these tests lack. */
    private val shrink: suspend (PickedFile, Int) -> PickedFile? = { file, pixels ->
        delay(20)
        shrunk += "${file.name} $pixels"
        if (file.size > 9_000_000) PickedFile(renamed(file.name, file.type, "image/jpeg"), "image/jpeg", 3, file.open) else null
    }
    private val shrunk = mutableListOf<String>()
    private val transport = Transport { request ->
        last = (request.body ?: request.bytes?.decodeToString().orEmpty()).replace(Regex("hyper-[0-9a-f-]{36}"), "B")
        if (request.bytes != null) during?.invoke(request)
        server.send(request)
    }

    private fun test(screen: String, block: suspend CoroutineScope.() -> Unit) = runBlocking {
        server.on("GET /", "<app href=\"/form\"/>")
        server.on("GET /form", screen)
        app = HyperApp(
            home = URI("http://shop.test/"), transport = transport,
            inputs = listOf("text-field", "multi-picker", "file-field").associateWith { { "" } },
            catalogs = listOf("core/1"), scope = this, cache = ScreenCache(MemoryStorage()), shrink = shrink,
        )
        app.start()
        block()
    }

    private fun form(attributes: String = "", field: String = "") =
        """<screen title="Home"><form id="f" post="/send" $attributes><text-field id="note" name="note" value="hi"/>
        <multi-picker name="tag" value="a&#10;b"/><file-field id="photo" name="photo" max-size="2500000" $field/></form>
        <button id="send" submit="f"/></screen>"""

    private val visible get() = app.visibleScreen!!
    private fun find(id: String) = visible.content!!.first { it.id == id }!!
    private suspend fun send() = app.tap(find("send"), visible).join()
    private fun file(name: String = "a.png", size: Long = 3, type: String = "image/png") = PickedFile(name, type, size) { "abc".byteInputStream() }
    private fun pick(file: PickedFile?) = app.pick(file, find("photo"), visible)

    private val texts = listOf("note" to "hi", "tag" to "a", "tag" to "b")
        .joinToString("") { (name, value) -> "--B\r\nContent-Disposition: form-data; name=\"$name\"\r\n\r\n$value\r\n" }
    private val photo = "--B\r\nContent-Disposition: form-data; name=\"photo\"; filename=\"%22a.png\"\r\nContent-Type: image/png\r\n\r\nabc\r\n"

    @Test fun aFormWithAFileInputIsSentAsMultipart() = test(form()) {
        server.on("POST /send", "", status = 204)
        send()
        assertEquals("$texts--B--\r\n", last)
        pick(file(name = "\"a.png"))
        assertEquals("\"a.png", app.value(find("photo"), visible))
        var progress: Float? = null
        during = {
            it.onProgress!!(0.5f)
            delay(5)
            progress = visible.progress[find("photo").uid]
        }
        send()
        assertEquals("$texts$photo--B--\r\n", last)
        assertEquals(0.5f, progress)
        assertTrue(visible.progress.isEmpty())
    }

    @Test fun aFileThatIsTooLargeIsRefusedWithAMessage() = test(form()) {
        pick(file(size = 2_500_001))
        assertEquals("That file is too large. Choose one of at most 2.5 MB.", visible.errorMessage)
        assertTrue(visible.files.isEmpty())
        pick(file(size = 2_500_000))
        assertEquals(1, visible.files.size)
        assertEquals(listOf("5 MB", "1.5 KB", "12 bytes"), listOf(5_000_000L, 1500L, 12L).map { sizeText(it, HyperWords()) })
    }

    @Test fun a413HasAMessageOfItsOwnAndKeepsTheForm() = test(form()) {
        server.on("POST /send", "", status = 413)
        pick(file())
        send()
        assertEquals("That is too large to send.", visible.errorMessage)
        assertEquals(1, visible.files.size)
    }

    @Test fun aFileStaysChosenAfterAnErrorAndARefreshButIsNeverSaved() = test(form()) {
        server.on("POST /send", form("", "error=\"Blurred\""), status = 422)
        pick(file())
        send()
        assertEquals("Blurred", find("photo")["error"])
        assertEquals("a.png", app.value(find("photo"), visible))
        app.load(visible)
        assertEquals(1, visible.files.size)
        app.enter("newer", find("note"), visible)
        assertTrue("newer" in app.save()!!)
        assertFalse("a.png" in app.save()!!)
        server.on("POST /send", form())
        send()
        assertTrue(visible.files.isEmpty())
    }

    @Test fun askingWhileTheFormIsFilledInSendsOnlyTheName() = test(form("trigger=\"change\"")) {
        server.on("POST /send", "", status = 204)
        pick(file())
        delay(50)
        assertEquals("note=hi&tag=a&tag=b&photo=a.png", last)
    }

    @Test fun anInputCanSaveItsFileByItself() = test("<screen><file-field id=\"photo\" name=\"photo\" post=\"/photo\"/></screen>") {
        server.on("POST /photo", "", status = 204)
        pick(file(name = "\"a.png"))
        delay(50)
        assertEquals("$photo--B--\r\n", last)
    }

    @Test fun choosingAFileAsksBeforeItIsLostAndTakingItAwayDoesNot() = test(form("guard=\"Sure?\"")) {
        pick(file())
        assertEquals("Sure?", app.guardQuestion(listOf(visible)))
        pick(null)
        assertNull(app.guardQuestion(listOf(visible)))
    }

    @Test fun aLargeImageIsMadeSmallerAndStaysTheRightWayUp() {
        // Only the sums, since Android itself has the rest.
        assertEquals(1200 to 900, fit(4032, 3024, 1200))
        assertEquals(900 to 1200, fit(3024, 4032, 1200))
        assertEquals(10 to 1, fit(5000, 3, 10))
        assertNull(fit(1200, 900, 1200))
        assertNull(fit(-1, -1, 1200))
        assertEquals("a.jpeg", renamed("a.jpeg", "image/jpeg", "image/jpeg"))
        assertEquals("IMG.1.jpg", renamed("IMG.1.HEIC", "image/heic", "image/jpeg"))
        assertEquals("photo.png", renamed("photo", "image/webp", "image/png"))
    }

    @Test fun otherFilesAreSentAsTheyAre() = test(form("", "max-pixels=\"10\"")) {
        for (file in listOf(file(type = "image/gif"), file(type = "application/pdf"), file())) {
            pick(file)
            delay(50)
            assertEquals(file, visible.files.values.single())
        }
        assertEquals(listOf("a.png 10"), shrunk)
    }

    @Test fun aFileIsCheckedAndSentOnlyOnceItIsSmaller() = test(form("", "max-pixels=\"10\"")) {
        server.on("POST /send", "", status = 204)
        pick(file("a.heic", 9_000_001, "image/heic"))
        assertTrue(visible.files.isEmpty())
        send()
        assertNull(visible.errorMessage)
        assertTrue("filename=\"a.jpg\"\r\nContent-Type: image/jpeg" in last)
        // One that can't be made smaller is refused, and the form is not sent without it.
        pick(file(size = 2_500_001))
        send()
        assertEquals("That file is too large. Choose one of at most 2.5 MB.", visible.errorMessage)
        assertEquals(3, server.requests.size)
        // The latest choice counts.
        pick(file("b.jpg"))
        pick(null)
        delay(50)
        assertTrue(visible.files.isEmpty())
    }

    @Test fun acceptBecomesTypes() {
        val typeOf = mapOf("pdf" to "application/pdf")::get
        assertEquals(listOf("*/*"), acceptedTypes(null, typeOf))
        assertEquals(listOf("image/*", "application/pdf"), acceptedTypes("image/*, .PDF, .nonsense", typeOf))
    }

    @Test fun theTransportSendsFilesAndTellsHowFarItIs() = ServerSocket(0, 5, InetAddress.getByName("127.0.0.1")).use { socket ->
        var got = 0
        val answering = thread(isDaemon = true) {
            socket.accept().use { connection ->
                val input = connection.getInputStream()
                val head = StringBuilder()
                while (!head.endsWith("\r\n\r\n")) head.append(input.read().toChar())
                got = input.readNBytes(300_000).size
                connection.getOutputStream().write("HTTP/1.1 200 OK\r\nContent-Length: 0\r\nConnection: close\r\n\r\n".toByteArray())
            }
        }
        val progress = mutableListOf<Float>()
        val url = URI("http://127.0.0.1:${socket.localPort}/")
        val response = runBlocking { HttpTransport().send(Request("POST", url, emptyMap(), null, ByteArray(300_000), progress::add)) }
        answering.join()
        assertEquals(listOf(200, 300_000), listOf(response.status, got))
        assertEquals(1f, progress.last())
        assertTrue(progress.size > 1)
    }
}
