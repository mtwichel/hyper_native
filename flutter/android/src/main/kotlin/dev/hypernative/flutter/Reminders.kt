package dev.hypernative.flutter

import android.Manifest.permission.POST_NOTIFICATIONS
import android.app.Activity
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.PluginRegistry

/** Sets reminders for the Dart side, and tells it which one was tapped. */
internal class Reminders(private val context: Context, messenger: BinaryMessenger) :
    MethodChannel.MethodCallHandler, PluginRegistry.RequestPermissionsResultListener, PluginRegistry.NewIntentListener {
    private val alarms = ReminderAlarms(context)
    private val channel = MethodChannel(messenger, "dev.hypernative/reminders").also { it.setMethodCallHandler(this) }
    private var waiting: MethodChannel.Result? = null

    /** A tap from before there was anyone to tell, and whether there is now. */
    private var tapped: String? = null
    private var isListening = false

    var activity: Activity? = null
        set(value) {
            field = value
            value?.intent?.let(::onNewIntent)
        }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "listen" -> {
                isListening = true
                result.success(tapped)
                tapped = null
            }
            "allow" -> allow(result)
            "set" -> {
                alarms.set(
                    call.argument<String>("id")!!, call.argument<Number>("at")!!.toLong(), call.argument<String>("title")!!,
                    call.argument("message"), call.argument("link"),
                )
                result.success(null)
            }
            "remove" -> {
                alarms.remove(call.argument<String>("id")!!)
                result.success(null)
            }
            "removeAll" -> {
                alarms.removeAll()
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    private fun allow(result: MethodChannel.Result) {
        // Before Android 13 there is nothing to ask.
        if (alarms.isAllowed || Build.VERSION.SDK_INT < 33) return answer(result)
        val declared = context.packageManager.getPackageInfo(context.packageName, PackageManager.GET_PERMISSIONS)
            .requestedPermissions.orEmpty()
        if (POST_NOTIFICATIONS !in declared) return result.error("missing", "The app needs POST_NOTIFICATIONS in its manifest.", null)
        val activity = activity
        if (waiting != null || activity == null) return result.success("unavailable")
        waiting = result
        activity.requestPermissions(arrayOf(POST_NOTIFICATIONS), REQUEST)
    }

    private fun answer(result: MethodChannel.Result) = result.success(if (alarms.isAllowed) "granted" else "denied")

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray): Boolean {
        if (requestCode != REQUEST) return false
        waiting?.let(::answer)
        waiting = null
        return true
    }

    override fun onNewIntent(intent: Intent): Boolean {
        // Android gives the old one again when the user returns through the list of recent apps.
        if (intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY != 0) return false
        val link = intent.getStringExtra(ReminderAlarms.LINK) ?: return false
        // Also when the activity is made anew, such as when the phone is turned.
        intent.removeExtra(ReminderAlarms.LINK)
        if (isListening) channel.invokeMethod("open", link) else tapped = link
        return true
    }

    fun stop() = channel.setMethodCallHandler(null)

    private companion object {
        /** Only has to differ from those of other plugins. */
        const val REQUEST = 0x5265
    }
}
