package dev.hypernative.ui

import android.Manifest.permission.ACCESS_COARSE_LOCATION
import android.Manifest.permission.ACCESS_FINE_LOCATION
import android.annotation.SuppressLint
import android.content.Context
import android.content.pm.PackageManager
import android.location.LocationManager
import android.os.Build
import android.os.CancellationSignal
import android.util.Log
import androidx.core.content.ContextCompat
import androidx.core.location.LocationManagerCompat
import dev.hypernative.core.Location
import kotlin.coroutines.resume
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withTimeoutOrNull

/** Asks the system where the user is, and the user whether it may. */
internal class Locator(private val context: Context) {
    /** Shows the system's question. [answered] runs after it. */
    var ask: (Array<String>) -> Unit = {}
    private var asking: CompletableDeferred<Unit>? = null
    private val turn = Mutex()

    fun answered() {
        asking?.complete(Unit)
    }

    /** One at a time, since the system asks one question at a time. */
    suspend fun locate(isPrecise: Boolean): Location = turn.withLock {
        val declared = context.packageManager.getPackageInfo(context.packageName, PackageManager.GET_PERMISSIONS)
            .requestedPermissions.orEmpty()
        // Android asks for the exact one only together with the other.
        val wanted = listOfNotNull(ACCESS_FINE_LOCATION.takeIf { isPrecise }, ACCESS_COARSE_LOCATION).filter { it in declared }
        if (wanted.isEmpty()) {
            Log.w("HyperNative", "The app needs ACCESS_COARSE_LOCATION in its manifest.")
            return Location.Unavailable
        }
        val manager = context.getSystemService(LocationManager::class.java) ?: return Location.Unavailable
        if (!LocationManagerCompat.isLocationEnabled(manager)) return Location.Unavailable
        if (!wanted.all(::has)) {
            val answer = CompletableDeferred<Unit>()
            asking = answer
            ask(wanted.toTypedArray())
            answer.await()
        }
        if (!has(ACCESS_COARSE_LOCATION) && !has(ACCESS_FINE_LOCATION)) return Location.Denied

        // Only those that are on, and that this permission is enough for.
        val on = manager.getProviders(true)
        val fused = LocationManager.FUSED_PROVIDER.takeIf { Build.VERSION.SDK_INT >= Build.VERSION_CODES.S }
        val order = if (isPrecise) listOf(fused, LocationManager.GPS_PROVIDER, LocationManager.NETWORK_PROVIDER)
        else listOf(LocationManager.NETWORK_PROVIDER, fused, LocationManager.GPS_PROVIDER)
        val provider = order.firstOrNull { it in on } ?: return Location.Unavailable
        val found = withTimeoutOrNull(20_000) { current(manager, provider) } ?: return Location.Unavailable
        return Location.Granted(found.latitude, found.longitude, found.accuracy.toDouble())
    }

    private fun has(permission: String) =
        ContextCompat.checkSelfPermission(context, permission) == PackageManager.PERMISSION_GRANTED

    @SuppressLint("MissingPermission")
    private suspend fun current(manager: LocationManager, provider: String) = suspendCancellableCoroutine { waiting ->
        val signal = CancellationSignal()
        waiting.invokeOnCancellation { signal.cancel() }
        LocationManagerCompat.getCurrentLocation(manager, provider, signal, ContextCompat.getMainExecutor(context)) {
            if (waiting.isActive) waiting.resume(it)
        }
    }
}
