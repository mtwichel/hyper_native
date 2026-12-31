package dev.hypernative.flutter

import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.os.Handler
import android.os.Looper
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.plugins.activity.ActivityAware
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import kotlin.concurrent.thread

/** Opens a page for signing in, shares what has an address or a subject, and makes images smaller. Everything else is in Dart. */
class HyperNativePlugin : FlutterPlugin, ActivityAware, MethodChannel.MethodCallHandler {
    private var channel: MethodChannel? = null
    private var system: MethodChannel? = null
    private var activity: Activity? = null
    private var sounds: Sounds? = null
    private var locator: Locator? = null
    private var reminders: Reminders? = null
    private var binding: ActivityPluginBinding? = null
    private var soundPath: (String) -> String = { it }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        if (call.method != "signIn") return result.notImplemented()
        val url = call.argument<String>("url")
        val activity = activity
        if (url != null && activity == null) return result.error("failed", "No activity", null)
        // An earlier one no longer counts.
        waiting?.success(null)
        waiting = result
        if (url != null) {
            ended = null
            activity!!.startActivity(Intent(activity, SignInActivity::class.java).setData(Uri.parse(url)))
        }
        deliver()
    }

    private fun onSystemCall(call: MethodCall, result: MethodChannel.Result) {
        if (call.method == "share") return share(call, result)
        if (call.method == "locate") return locator!!.locate(call.argument<Boolean>("isPrecise") == true, result)
        if (call.method == "sound") {
            sounds?.play(soundPath(call.argument<String>("asset")!!))
            return result.success(null)
        }
        if (call.method != "shrink") return result.notImplemented()
        val bytes = call.argument<ByteArray>("bytes")!!
        val type = call.argument<String>("type")!!
        val pixels = call.argument<Int>("pixels")!!
        val main = Handler(Looper.getMainLooper())
        thread {
            val smaller = shrink(bytes, type, pixels)
            main.post { result.success(smaller?.let { (bytes, type) -> mapOf("bytes" to bytes, "type" to type) }) }
        }
    }

    private fun share(call: MethodCall, result: MethodChannel.Result) {
        val activity = activity ?: return result.error("failed", "No activity", null)
        // Android has no place of its own for an address.
        val text = listOfNotNull(call.argument<String>("text"), call.argument<String>("url")).joinToString("\n")
        val intent = Intent(Intent.ACTION_SEND).setType("text/plain").putExtra(Intent.EXTRA_TEXT, text)
        call.argument<String>("subject")?.let { intent.putExtra(Intent.EXTRA_SUBJECT, it) }
        activity.startActivity(Intent.createChooser(intent, null))
        result.success(null)
    }

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        sounds = Sounds(binding.applicationContext.assets)
        locator = Locator(binding.applicationContext)
        reminders = Reminders(binding.applicationContext, binding.binaryMessenger)
        soundPath = binding.flutterAssets::getAssetFilePathByName
        channel = MethodChannel(binding.binaryMessenger, "dev.hypernative/sign_in").also { it.setMethodCallHandler(this) }
        system = MethodChannel(binding.binaryMessenger, "dev.hypernative/system").also { it.setMethodCallHandler(::onSystemCall) }
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel?.setMethodCallHandler(null)
        system?.setMethodCallHandler(null)
        sounds?.release()
        reminders?.stop()
        waiting = null
    }

    override fun onAttachedToActivity(binding: ActivityPluginBinding) {
        activity = binding.activity
        this.binding = binding
        locator?.let {
            it.activity = binding.activity
            binding.addRequestPermissionsResultListener(it)
        }
        reminders?.let {
            it.activity = binding.activity
            binding.addRequestPermissionsResultListener(it)
            binding.addOnNewIntentListener(it)
        }
    }

    override fun onReattachedToActivityForConfigChanges(binding: ActivityPluginBinding) = onAttachedToActivity(binding)

    override fun onDetachedFromActivity() {
        activity = null
        locator?.let {
            it.activity = null
            binding?.removeRequestPermissionsResultListener(it)
        }
        reminders?.let {
            it.activity = null
            binding?.removeRequestPermissionsResultListener(it)
            binding?.removeOnNewIntentListener(it)
        }
        binding = null
    }

    override fun onDetachedFromActivityForConfigChanges() = onDetachedFromActivity()

    internal companion object {
        /** Kept here until an app takes it, since Android may have ended that one meanwhile. */
        private var ended: SignInResult? = null
        private var waiting: MethodChannel.Result? = null

        fun end(result: SignInResult) {
            ended = result
            deliver()
        }

        private fun deliver() {
            val result = ended ?: return
            val waiting = waiting ?: return
            ended = null
            this.waiting = null
            when (result) {
                is SignInResult.Returned -> waiting.success(result.url)
                SignInResult.Cancelled -> waiting.success(null)
                SignInResult.Failed -> waiting.error("failed", "No browser", null)
            }
        }
    }
}
