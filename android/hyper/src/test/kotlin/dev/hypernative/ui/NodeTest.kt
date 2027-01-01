package dev.hypernative.ui

import dev.hypernative.core.Element
import dev.hypernative.core.FakeServer
import dev.hypernative.core.HyperApp
import dev.hypernative.core.MemoryStorage
import dev.hypernative.core.Screen
import dev.hypernative.core.ScreenCache
import java.net.URI
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertSame
import org.junit.Test

/** What a component can do. NodeTests.swift, node_test.dart and node.test.ts have the same. */
class NodeTest {
    private val cup = pathIcon("cup", "M0,0h24v24z")
    private val registry = Registry {
        icon("cup", cup)
        image("logo", 7)
    }

    private fun node(vararg attributes: Pair<String, String>): Node {
        val app = HyperApp(
            home = URI("http://shop.test/"), transport = FakeServer(), inputs = registry.inputs, catalogs = registry.catalogs,
            scope = CoroutineScope(Dispatchers.Unconfined), cache = ScreenCache(MemoryStorage()),
        )
        return Node(Element("photo", mapOf(*attributes), emptyList(), ""), Screen(URI("http://shop.test/menu/latte")), Session(app, registry, isDebug = false))
    }

    @Test fun anAddressStartsFromItsScreen() {
        fun url(text: String) = node("src" to text).url("src")?.toString()
        assertEquals("http://shop.test/menu/a.png", url("a.png"))
        assertEquals("http://shop.test/a.png?b=1", url("/a.png?b=1"))
        assertEquals("https://cdn.test/a.png", url("https://cdn.test/a.png"))
        assertNull(url("javascript:alert(1)"))
        assertNull(url("file:///etc/hosts"))
        assertNull(url("http://["))
        assertNull(node().url("src"))
    }

    @Test fun iconsComeFromTheRegistry() {
        val node = node("icon" to "cup", "other" to "nope")
        assertSame(cup, node.icon("icon"))
        assertSame(cup, node.iconNamed("cup"))
        assertSame(node.iconNamed("question"), node.icon("other"))
        assertNull(node.icon("missing"))
    }

    @Test fun builtInPicturesComeFromTheRegistry() {
        val node = node("asset" to "logo", "fallback-asset" to "nope")
        assertEquals(7, node.image("asset"))
        assertNull(node.image("fallback-asset"))
        assertNull(node.image("missing"))
    }
}
