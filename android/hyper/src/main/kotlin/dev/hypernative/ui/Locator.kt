package dev.hypernative.ui

import android.Manifest.permission.ACCESS_COARSE_LOCATION
import android.Manifest.permission.ACCESS_FINE_LOCATION
import android.annotation.SuppressLint
import android.content.Context
import android.location.LocationManager
import android.os.Build
import android.os.CancellationSignal
import android.util.Log
import androidx.core.content.ContextCompat
import androidx.core.location.LocationManagerCompat
import dev.hypernative.core.Location
import kotlin.coroutines.resume
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.withTimeoutOrNull

/** Asks the system where the user is, and the user whether it may. */
internal class Locator(private val context: Context, private val permissions: Permissions) {
    suspend fun locate(isPrecise: Boolean): Location {
        // Android asks for the exact one only together with the other.
        val wanted = listOfNotNull(ACCESS_FINE_LOCATION.takeIf { isPrecise }, ACCESS_COARSE_LOCATION).filter(permissions::isDeclared)
        if (wanted.isEmpty()) {
            Log.w("HyperNative", "The app needs ACCESS_COARSE_LOCATION in its manifest.")
            return Location.Unavailable
        }
        val manager = context.getSystemService(LocationManager::class.java) ?: return Location.Unavailable
        if (!LocationManagerCompat.isLocationEnabled(manager)) return Location.Unavailable
        permissions.request(wanted)
        if (!permissions.has(ACCESS_COARSE_LOCATION) && !permissions.has(ACCESS_FINE_LOCATION)) return Location.Denied

        // Only those that are on, and that this permission is enough for.
        val on = manager.getProviders(true)
        val fused = LocationManager.FUSED_PROVIDER.takeIf { Build.VERSION.SDK_INT >= Build.VERSION_CODES.S }
        val order = if (isPrecise) listOf(fused, LocationManager.GPS_PROVIDER, LocationManager.NETWORK_PROVIDER)
        else listOf(LocationManager.NETWORK_PROVIDER, fused, LocationManager.GPS_PROVIDER)
        val provider = order.firstOrNull { it in on } ?: return Location.Unavailable
        val found = withTimeoutOrNull(20_000) { current(manager, provider) } ?: return Location.Unavailable
        return Location.Granted(found.latitude, found.longitude, found.accuracy.toDouble())
    }

    @SuppressLint("MissingPermission")
    private suspend fun current(manager: LocationManager, provider: String) = suspendCancellableCoroutine { waiting ->
        val signal = CancellationSignal()
        waiting.invokeOnCancellation { signal.cancel() }
        LocationManagerCompat.getCurrentLocation(manager, provider, signal, ContextCompat.getMainExecutor(context)) {
            if (waiting.isActive) waiting.resume(it)
        }
    }
}
