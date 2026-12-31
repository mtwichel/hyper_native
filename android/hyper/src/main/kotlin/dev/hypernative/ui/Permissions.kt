package dev.hypernative.ui

import android.content.Context
import android.content.pm.PackageManager
import androidx.core.content.ContextCompat
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock

/** Asks the user for the system's permissions. */
internal class Permissions(private val context: Context) {
    /** Shows the system's question. [answered] runs after it. */
    var ask: (Array<String>) -> Unit = {}
    private var asking: CompletableDeferred<Unit>? = null
    private val turn = Mutex()

    fun answered() {
        asking?.complete(Unit)
    }

    fun has(name: String) = ContextCompat.checkSelfPermission(context, name) == PackageManager.PERMISSION_GRANTED

    /** Whether the app's manifest has it, without which the system never asks. */
    fun isDeclared(name: String) = name in context.packageManager
        .getPackageInfo(context.packageName, PackageManager.GET_PERMISSIONS).requestedPermissions.orEmpty()

    /** Returns when the user has decided. One at a time, as the system does it. */
    suspend fun request(names: List<String>) = turn.withLock {
        if (!names.all(::has)) {
            val answer = CompletableDeferred<Unit>()
            asking = answer
            ask(names.toTypedArray())
            answer.await()
        }
    }
}
