package dev.hypernative.flutter

import android.app.AlarmManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import org.json.JSONObject

/** Keeps reminders in the system's alarm clock, and shows each as a notification. The Compose library has the same file. */
internal class ReminderAlarms(private val context: Context) {
    private val saved = context.getSharedPreferences("hyper_native_reminders", Context.MODE_PRIVATE)
    private val alarms = context.getSystemService(AlarmManager::class.java)
    private val notifications = context.getSystemService(NotificationManager::class.java)

    /** Whether the user lets the app show them, now that it has asked if it had to. */
    val isAllowed: Boolean
        get() {
            openChannel()
            if (!notifications.areNotificationsEnabled()) return false
            return Build.VERSION.SDK_INT < 26 || notifications.getNotificationChannel(CHANNEL)?.importance != NotificationManager.IMPORTANCE_NONE
        }

    fun set(id: String, at: Long, title: String, message: String?, link: String?) {
        remove(id)
        val reminder = JSONObject().put("at", at).put("title", title).putOpt("message", message).putOpt("link", link)
        saved.edit().putString(id, reminder.toString()).apply()
        schedule(id, at)
    }

    fun remove(id: String) {
        alarms.cancel(alarm(id))
        notifications.cancel(id, NUMBER)
        saved.edit().remove(id).apply()
    }

    fun removeAll() {
        val shown = notifications.activeNotifications.filter { it.id == NUMBER }.mapNotNull { it.tag }
        for (id in saved.all.keys + shown) remove(id)
    }

    /** Android forgets them when the phone restarts, and may when the app gets a new version. */
    fun scheduleAll() {
        for (id in saved.all.keys) read(id)?.let { schedule(id, it.getLong("at")) }
    }

    /** It may come some minutes late, since the exact time takes a permission that few apps get. */
    private fun schedule(id: String, at: Long) = alarms.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, at, alarm(id))

    private fun alarm(id: String): PendingIntent {
        val intent = Intent(context, ReminderReceiver::class.java).setData(Uri.fromParts("hyper-reminder", id, null))
        return PendingIntent.getBroadcast(context, 0, intent, PendingIntent.FLAG_IMMUTABLE)
    }

    private fun read(id: String) = saved.getString(id, null)?.let(::JSONObject)

    fun show(id: String) {
        val reminder = read(id) ?: return
        saved.edit().remove(id).apply()
        openChannel()
        val open = context.packageManager.getLaunchIntentForPackage(context.packageName)
            ?.addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP)
            ?.apply { if (reminder.has("link")) putExtra(LINK, reminder.getString("link")) }
        val flags = PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
        @Suppress("DEPRECATION")
        val builder = if (Build.VERSION.SDK_INT >= 26) Notification.Builder(context, CHANNEL) else Notification.Builder(context)
        val notification = builder
            .setSmallIcon(settings.getInt("dev.hypernative.reminder_icon", context.applicationInfo.icon))
            .setContentTitle(reminder.getString("title"))
            .setContentText(reminder.optString("message"))
            .setStyle(Notification.BigTextStyle().bigText(reminder.optString("message")))
            .setContentIntent(open?.let { PendingIntent.getActivity(context, id.hashCode(), it, flags) })
            .setAutoCancel(true)
            .build()
        notifications.notify(id, NUMBER, notification)
    }

    /** The user can turn these off by themselves, under this name. */
    private fun openChannel() {
        if (Build.VERSION.SDK_INT < 26) return
        val name = settings.getInt("dev.hypernative.reminder_channel").takeIf { it != 0 }?.let(context::getString) ?: "Reminders"
        notifications.createNotificationChannel(NotificationChannel(CHANNEL, name, NotificationManager.IMPORTANCE_DEFAULT))
    }

    /** From the `<meta-data>` in the app's manifest, since no other code of the app may be running. */
    private val settings: Bundle by lazy {
        context.packageManager.getApplicationInfo(context.packageName, PackageManager.GET_META_DATA).metaData ?: Bundle.EMPTY
    }

    companion object {
        /** What a tap opens, in the intent that starts the app. */
        const val LINK = "dev.hypernative.link"
        private const val CHANNEL = "hyper-reminders"
        /** The same for all, which differ by their tag. */
        private const val NUMBER = 0x4879
    }
}

/** Runs when a reminder is due, and when the phone has started. */
internal class ReminderReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val alarms = ReminderAlarms(context.applicationContext)
        val id = intent.data?.takeIf { it.scheme == "hyper-reminder" }?.schemeSpecificPart
        if (id != null) alarms.show(id) else alarms.scheduleAll()
    }
}
