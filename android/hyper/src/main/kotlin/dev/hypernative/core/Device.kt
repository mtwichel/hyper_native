package dev.hypernative.core

import android.content.Context
import android.content.pm.PackageManager
import android.os.LocaleList
import java.util.TimeZone

/**
 * What every request says about the app and the device, so that the first screen can already fit
 * both. [timeZone] is such as `Europe/Paris`. [languages] has the best one first, such as `fr-CA`.
 */
internal data class Device(
    val version: String? = null,
    val build: String? = null,
    val timeZone: String? = null,
    val languages: List<String> = emptyList(),
) {
    fun headers(platform: String, canPush: Boolean = false, canRemind: Boolean = false): Map<String, String> = buildMap {
        val client = StringBuilder(platform)
        for ((name, value) in listOf("version" to version, "build" to build)) {
            val safe = value.orEmpty().filter { it in ' '..'~' && it != '"' && it != '\\' }
            if (safe.isNotEmpty()) client.append("; $name=\"$safe\"")
        }
        if (canPush) client.append("; push")
        if (canRemind) client.append("; reminders")
        put("Hyper-Client", client.toString())
        if (timeZone != null) put("Hyper-Time-Zone", timeZone)
        if (languages.isNotEmpty()) {
            // The first one counts most: fr-CA, en;q=0.9
            put("Accept-Language", languages.take(9).mapIndexed { i, language ->
                if (i == 0) language else "$language;q=0.${10 - i}"
            }.joinToString(", "))
        }
    }

    companion object {
        /** Reads what can change while the app runs each time. */
        fun reader(context: Context): () -> Device {
            val app = try {
                context.packageManager.getPackageInfo(context.packageName, 0)
            } catch (_: PackageManager.NameNotFoundException) {
                null
            }
            @Suppress("DEPRECATION") // The new one needs Android 9.
            val device = Device(app?.versionName, app?.versionCode?.toString())
            return {
                val locales = LocaleList.getDefault()
                device.copy(
                    timeZone = TimeZone.getDefault().id,
                    languages = List(locales.size()) { locales[it].toLanguageTag() },
                )
            }
        }
    }
}
