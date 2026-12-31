package dev.hypernative.ui

import android.Manifest.permission.POST_NOTIFICATIONS
import android.content.Context
import android.os.Build
import android.util.Log
import dev.hypernative.core.Reminder
import dev.hypernative.core.ReminderCenter
import dev.hypernative.core.ReminderPermission

/** Reminders as notifications of the app's own. A tap has the same `path` as a notification from the server. */
internal class SystemReminders(context: Context, private val permissions: Permissions) : ReminderCenter {
    private val alarms = ReminderAlarms(context)

    override suspend fun allow(): ReminderPermission {
        // Before Android 13 there is nothing to ask.
        if (!alarms.isAllowed && Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            if (!permissions.isDeclared(POST_NOTIFICATIONS)) {
                Log.w("HyperNative", "The app needs POST_NOTIFICATIONS in its manifest.")
                return ReminderPermission.Unavailable
            }
            permissions.request(listOf(POST_NOTIFICATIONS))
        }
        return if (alarms.isAllowed) ReminderPermission.Granted else ReminderPermission.Denied
    }

    override fun set(reminder: Reminder) = alarms.set(reminder.id, reminder.at, reminder.title, reminder.message, reminder.link)
    override fun remove(id: String) = alarms.remove(id)
    override fun removeAll() = alarms.removeAll()
}
