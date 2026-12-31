package dev.hypernative.core

import java.net.URI
import java.time.Instant
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** Keeps what the system would. */
private class FakeReminders : ReminderCenter {
    var permission = ReminderPermission.Granted
    var asked = 0
    val set = mutableListOf<Reminder>()

    override suspend fun allow(): ReminderPermission {
        asked++
        return permission
    }
    override fun set(reminder: Reminder) {
        remove(reminder.id)
        set += reminder
    }
    override fun remove(id: String) {
        set.removeAll { it.id == id }
    }
    override fun removeAll() = set.clear()
}

/** The same tests as ReminderTests.swift. */
class ReminderTest {
    private val server = FakeServer()
    private val headers = mutableListOf<Map<String, String>>()
    private val reminders = FakeReminders()
    private val storage = MemoryStorage()
    private val now = Instant.parse("2027-05-03T12:00:00Z").toEpochMilli()
    private lateinit var app: HyperApp

    private suspend fun CoroutineScope.start(canRemind: Boolean = true) {
        app = HyperApp(
            home = URI("http://shop.test/"), inputs = emptyMap(), catalogs = listOf("core/1"), scope = this,
            transport = { headers += it.headers; server.send(it) }, cache = ScreenCache(storage) { now },
            reminders = reminders.takeIf { canRemind },
        )
        app.start()
        delay(20)
    }

    private fun test(block: suspend CoroutineScope.() -> Unit) = runBlocking {
        server.on("GET /", """<app href="/home"/>""")
        server.on("GET /home", """<screen title="Home"/>""")
        server.on("GET /other", """<screen title="Other"/>""")
        server.on("POST /remind", "")
        start()
        block()
    }

    private fun parse(xml: String) = Element.parse(xml.toByteArray())
    private suspend fun perform(xml: String) = app.perform(parse(xml), app.visibleScreen!!)
    private suspend fun remind(id: String = "match-7", at: String = "2027-05-03T18:40:00.000Z", title: String = "Kick-off") = perform(
        """<button post="/remind" remind="$id" remind-at="$at" remind-title="$title" remind-message="Soon" remind-open="/matches/7"/>""",
    )
    private val sent get() = headers.last()["Hyper-Reminder"]

    @Test fun aControlSetsAReminderAndTheServerHears() = test {
        assertEquals(0, reminders.asked)
        remind()
        assertEquals("granted", sent)
        val at = now + (6 * 60 + 40) * 60_000
        assertEquals(listOf(Reminder("match-7", at, "Kick-off", "Soon", "http://shop.test/matches/7")), reminders.set)
        assertTrue(app.visibleScreen!!.busy.isEmpty())
    }

    @Test fun theSameIdReplacesAndAnotherControlRemoves() = test {
        remind()
        remind(title = "Later")
        remind("match-8", at = "2027-05-03T20:40:00+02:00")
        assertEquals(listOf("Later", "Kick-off"), reminders.set.map { it.title })
        perform("""<button post="/remind" forget="match-7"/>""")
        assertNull(sent)
        assertEquals(listOf("match-8"), reminders.set.map { it.id })
    }

    @Test fun theServerHearsThatTheUserRefused() = test {
        reminders.permission = ReminderPermission.Denied
        remind()
        assertEquals("denied", sent)
        assertTrue(reminders.set.isEmpty())
    }

    @Test fun whatMakesNoSenseIsUnavailableAndAsksNothing() = test {
        for (at in listOf("2027-05-03T11:59:59Z", "2027-05-03T18:40:00", "tomorrow", "")) {
            remind(at = at)
            assertEquals("unavailable", sent)
        }
        remind(title = "")
        assertEquals("unavailable", sent)
        assertEquals(0, reminders.asked)
        assertTrue(reminders.set.isEmpty())
    }

    @Test fun anAppWithoutRemindersSaysSo() = test {
        assertTrue(headers.all { it.getValue("Hyper-Client").endsWith("; reminders") })
        start(canRemind = false)
        remind()
        assertFalse("reminders" in headers.last().getValue("Hyper-Client"))
        assertEquals("unavailable", sent)
    }

    @Test fun nothingIsSetIfTheServerRefuses() = test {
        server.on("POST /remind", "", status = 409, headers = mapOf("nav-message" to "Full"))
        remind()
        assertEquals("granted", sent)
        assertTrue(reminders.set.isEmpty())
        reminders.set += Reminder("a", now + 1000, "A", null, null)
        perform("""<button post="/remind" forget="a"/>""")
        assertEquals(1, reminders.set.size)
    }

    @Test fun onlyTheUserSetsOne() = test {
        val count = server.requests.size
        val reminder = """remind="a" remind-at="2028-01-01T00:00:00Z" remind-title="A""""
        for (trigger in listOf("appear", "every 5s", "after 5s")) perform("""<text post="/remind" trigger="$trigger" $reminder/>""")
        perform("""<button get="/other" $reminder/>""")
        assertEquals(0, reminders.asked)
        assertEquals(count, server.requests.size)
    }

    @Test fun signingOutRemovesAll() = test {
        remind()
        server.on("POST /sign-out", """<app href="/other"/>""")
        perform("""<button post="/sign-out"/>""")
        assertEquals("Other", app.visibleScreen!!.title)
        assertTrue(reminders.set.isEmpty())
    }

    @Test fun a401AtTheStartRemovesAll() = test {
        remind()
        start()
        assertEquals(1, reminders.set.size)
        server.on("GET /", """<app href="/other"/>""", status = 401)
        start()
        assertTrue(reminders.set.isEmpty())
    }

    @Test fun noneIsSetForSomeoneWhoHasSignedOutMeanwhile() = test {
        server.on("POST /sign-out", """<app href="/other"/>""")
        server.during["POST /remind"] = { perform("""<button post="/sign-out"/>""") }
        remind()
        assertTrue("POST /sign-out" in server.requests)
        assertTrue(reminders.set.isEmpty())
    }
}
