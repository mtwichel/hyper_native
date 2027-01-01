package dev.hypernative.map

import java.io.IOException
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner

@RunWith(RobolectricTestRunner::class)
class TileLoaderTest {
    @get:Rule val folder = TemporaryFolder()
    private var now = 1_800_000_000_000
    private var isDown = false
    private var count = 0
    private fun loader(limit: Long = 100) = TileLoader(folder.root, limit, { now }) {
        if (isDown) throw IOException("No connection")
        count += 1
        "$it $count".toByteArray()
    }
    private fun TileLoader.text(address: String) = load(address)?.use { String(it.readBytes()) }

    @Test fun keepsAPictureForAWeek() {
        assertEquals("a 1", loader().text("a"))
        now += 6 * 24 * 3600 * 1000L
        assertEquals("a 1", loader().text("a"))
        now += 2 * 24 * 3600 * 1000L
        assertEquals("a 2", loader().text("a"))
    }

    @Test fun showsAnOldOneWithoutAConnection() {
        loader().text("a")
        now += 30 * 24 * 3600 * 1000L
        isDown = true
        assertEquals("a 1", loader().text("a"))
        assertNull(loader().text("b"))
    }

    @Test fun deletesTheOldest() {
        val loader = loader(limit = 7)
        for (name in listOf("a", "b", "c")) {
            loader.text(name)
            now += 10_000
        }
        loader.trim()
        assertEquals(2, folder.root.listFiles()!!.size)
        isDown = true
        assertNull(loader.text("a"))
    }

    @Test fun namesThePicture() {
        val tiles = MapTiles("https://tiles.test/{z}/{x}/{y}{r}.png?key=k", emptyMap())
        assertEquals("https://tiles.test/3/1/2@2x.png?key=k", tiles.address(3, 1, 2, isSharp = true))
        assertEquals("https://tiles.test/3/1/2.png?key=k", tiles.address(3, 1, 2, isSharp = false))
    }
}
