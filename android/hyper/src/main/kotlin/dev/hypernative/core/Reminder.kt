package dev.hypernative.core

import java.net.URI
import java.time.DateTimeException
import java.time.OffsetDateTime

/** Something that the device tells the user later, without the server. A tap opens [link]. [at] is in milliseconds since 1970. */
internal data class Reminder(val id: String, val at: Long, val title: String, val message: String?, val link: String?) {
    companion object {
        /** From a control with `remind`. Null if something is missing, or the time has passed. */
        fun of(element: Element, base: URI, now: Long): Reminder? {
            val id = element["remind"]?.ifEmpty { null } ?: return null
            val title = element["remind-title"]?.ifEmpty { null } ?: return null
            val at = instant(element["remind-at"]).takeIf { it != null && it > now } ?: return null
            val link = element["remind-open"]?.let { runCatching { base.resolve(it).toString() }.getOrNull() }
            return Reminder(id, at, title, element["remind-message"], link)
        }

        /** Such as `2027-05-03T18:40:00Z`, maybe with parts of a second. */
        private fun instant(text: String?) = try {
            text?.let { OffsetDateTime.parse(it).toInstant().toEpochMilli() }
        } catch (_: DateTimeException) {
            null
        }
    }
}

/** Unavailable if the app was built without it, or the reminder makes no sense. */
internal enum class ReminderPermission { Granted, Denied, Unavailable }

/** Where the reminders are kept, which is the system. Tests replace it. */
internal interface ReminderCenter {
    /** Asks the user, unless they have decided already. */
    suspend fun allow(): ReminderPermission

    /** Takes the place of one with the same id. */
    fun set(reminder: Reminder)
    fun remove(id: String)
    fun removeAll()
}
