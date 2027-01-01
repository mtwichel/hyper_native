package dev.hypernative.flutter

import android.Manifest.permission.ACCESS_COARSE_LOCATION
import android.Manifest.permission.ACCESS_FINE_LOCATION
import android.annotation.SuppressLint
import android.app.Activity
import android.content.Context
import android.content.pm.PackageManager
import android.location.Location
import android.location.LocationListener
import android.location.LocationManager
import android.os.Build
import android.os.Bundle
import android.os.CancellationSignal
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.PluginRegistry

/** Asks the system where the user is, and the user whether it may. Answers with a map, or with `denied` or `unavailable`. */
internal class Locator(private val context: Context) : PluginRegistry.RequestPermissionsResultListener {
    var activity: Activity? = null
    private var waiting: MethodChannel.Result? = null
    private var isPrecise = false
    private val main = Handler(Looper.getMainLooper())
    private var stop: () -> Unit = {}

    fun locate(isPrecise: Boolean, result: MethodChannel.Result) {
        if (waiting != null) return result.success("unavailable")
        val declared = context.packageManager.getPackageInfo(context.packageName, PackageManager.GET_PERMISSIONS)
            .requestedPermissions.orEmpty()
        // Android asks for the exact one only together with the other.
        val wanted = listOfNotNull(ACCESS_FINE_LOCATION.takeIf { isPrecise }, ACCESS_COARSE_LOCATION).filter { it in declared }
        if (wanted.isEmpty()) return result.error("missing", "The app needs ACCESS_COARSE_LOCATION in its manifest.", null)
        this.isPrecise = isPrecise
        waiting = result
        if (!isOn()) return finish("unavailable")
        if (wanted.all(::has)) return find()
        val activity = activity ?: return finish("unavailable")
        activity.requestPermissions(wanted.toTypedArray(), REQUEST)
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray): Boolean {
        if (requestCode != REQUEST) return false
        if (waiting != null) find()
        return true
    }

    private val manager get() = context.getSystemService(LocationManager::class.java)

    private fun isOn() = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) manager.isLocationEnabled
    else manager.getProviders(true).any { it != LocationManager.PASSIVE_PROVIDER }

    private fun has(permission: String) = context.checkSelfPermission(permission) == PackageManager.PERMISSION_GRANTED

    @SuppressLint("MissingPermission")
    private fun find() {
        if (!has(ACCESS_COARSE_LOCATION) && !has(ACCESS_FINE_LOCATION)) return finish("denied")
        // Only those that are on, and that this permission is enough for.
        val on = manager.getProviders(true)
        val fused = LocationManager.FUSED_PROVIDER.takeIf { Build.VERSION.SDK_INT >= Build.VERSION_CODES.S }
        val order = if (isPrecise) listOf(fused, LocationManager.GPS_PROVIDER, LocationManager.NETWORK_PROVIDER)
        else listOf(LocationManager.NETWORK_PROVIDER, fused, LocationManager.GPS_PROVIDER)
        val provider = order.firstOrNull { it in on } ?: return finish("unavailable")
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            val signal = CancellationSignal()
            stop = signal::cancel
            manager.getCurrentLocation(provider, signal, context.mainExecutor, ::found)
        } else {
            val listener = object : LocationListener {
                override fun onLocationChanged(location: Location) = found(location)
                // Android 10 and older call these, and have no default for them.
                override fun onProviderDisabled(provider: String) = found(null)
                override fun onProviderEnabled(provider: String) {}
                @Deprecated("Older versions call it")
                override fun onStatusChanged(provider: String?, status: Int, extras: Bundle?) {}
            }
            stop = { manager.removeUpdates(listener) }
            @Suppress("DEPRECATION")
            manager.requestSingleUpdate(provider, listener, Looper.getMainLooper())
        }
        main.postDelayed({ found(null) }, 20_000)
    }

    private fun found(location: Location?) = finish(
        location?.let { mapOf("latitude" to it.latitude, "longitude" to it.longitude, "accuracy" to it.accuracy.toDouble()) }
            ?: "unavailable",
    )

    /** Only the first answer counts. */
    private fun finish(answer: Any) {
        val result = waiting ?: return
        waiting = null
        main.removeCallbacksAndMessages(null)
        stop()
        stop = {}
        result.success(answer)
    }

    private companion object {
        /** Only has to differ from those of other plugins. */
        const val REQUEST = 0x4c6f
    }
}
