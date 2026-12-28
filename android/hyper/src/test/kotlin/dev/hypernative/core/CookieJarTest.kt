package dev.hypernative.core

import java.io.File
import java.net.URI
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

/** The same rules as cookie_jar_test.dart, in the same order. */
class CookieJarTest {
    private var now = 1_000_000L
    private val file = File.createTempFile("cookies", null).apply { delete(); deleteOnExit() }
    private var jar = CookieJar(file) { now }
    private val shop = "https://shop.test/a/b"

    private fun store(vararg headers: String, from: String = shop) = jar.store(headers.toList(), URI(from))
    private fun sent(url: String = shop) = jar.header(URI(url))

    @Test fun theLastValueCountsAndOthersStay() {
        store("a=1", "b=x=y; HttpOnly", "a=2")
        assertEquals("a=2; b=x=y", sent())
        assertNull(sent("https://other.test/"))
    }

    @Test fun aPathCoversOnlyWhatIsUnderIt() {
        store("root=1; Path=/", "deep=1; Path=/a/b", "default=1")
        assertEquals("deep=1; default=1; root=1", sent())
        assertEquals("default=1; root=1", sent("https://shop.test/a/bc"))
        assertEquals("root=1", sent("https://shop.test"))
    }

    @Test fun aDomainCoversWhatIsUnderItButNotOthers() {
        store("own=1; Path=/", "all=1; Path=/; Domain=.Test.example", from = "https://api.test.example/")
        store("bad=1; Domain=other.example", "worse=1; Domain=est.example", from = "https://api.test.example/")
        assertEquals("own=1; all=1", sent("https://api.test.example/"))
        assertEquals("all=1", sent("https://www.test.example/"))
        assertNull(sent("https://best.example/"))
    }

    @Test fun aSecureCookieNeedsHttps() {
        store("s=1; Path=/; Secure")
        store("t=1; Path=/; Secure", from = "http://shop.test/")
        assertEquals("s=1", sent())
        assertNull(sent("http://shop.test/"))
    }

    @Test fun cookiesExpire() {
        store("a=1; Max-Age=10; Expires=Wed, 21 Oct 2015 07:28:00 GMT", "b=1; Expires=Thu, 01 Jan 1970 00:20:00 GMT", "c=1")
        assertEquals("a=1; b=1; c=1", sent())
        now += 10_000
        assertEquals("b=1; c=1", sent())
        now = 1_200_000
        assertEquals("c=1", sent())
        store("c=; Max-Age=0")
        assertNull(sent())
    }

    @Test fun onlyCookiesWithAnEndOutliveTheProcess() {
        store("kept=ü\"; Max-Age=10", "session=1")
        jar = CookieJar(file) { now }
        assertEquals("kept=ü\"", sent())
        jar.clear()
        assertNull(CookieJar(file) { now }.header(URI(shop)))
        file.writeText("{broken")
        assertNull(CookieJar(file) { now }.header(URI(shop)))
    }
}
