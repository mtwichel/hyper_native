package dev.hypernative.ui

import android.content.Context
import android.net.Uri
import android.provider.OpenableColumns
import android.webkit.MimeTypeMap
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts.OpenDocument
import androidx.activity.result.contract.ActivityResultContracts.PickVisualMedia
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import dev.hypernative.core.PickedFile
import dev.hypernative.core.acceptedTypes
import java.io.FileNotFoundException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/** Opens the system's picker for photos or for files. Neither needs a permission. */
@Composable
internal fun FileFieldView(node: Node) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    val current by rememberUpdatedState(node)
    val onPick = { uri: Uri? ->
        if (uri != null) scope.launch {
            val file = runCatching { withContext(Dispatchers.IO) { context.describe(uri) } }.getOrNull()
            if (file != null) current.pick(file) else current.screen.errorMessage = current.words.fileNotOpened
        }
    }
    val photos = rememberLauncherForActivityResult(PickVisualMedia()) { onPick(it) }
    val files = rememberLauncherForActivityResult(OpenDocument()) { onPick(it) }

    val types = acceptedTypes(node.string("accept"), MimeTypeMap.getSingleton()::getMimeTypeFromExtension)
    val hasImages = types.any { it == "*/*" || it.startsWith("image/") }
    val hasVideos = types.any { it == "*/*" || it.startsWith("video/") }
    var isChoosing by remember { mutableStateOf(false) }

    Column(Modifier.fillMaxWidth()) {
        Row(
            Modifier.fillMaxWidth()
                .clickable(enabled = !node.isDisabled, role = Role.Button) {
                    if (hasImages || hasVideos) isChoosing = true else files.launch(types.toTypedArray())
                }
                .heightIn(min = 56.dp).padding(horizontal = 16.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            InputLabel(node, Modifier.weight(1f))
            Box {
                Text(
                    node.value.ifEmpty { node.string("placeholder") ?: node.words.chooseFile }, Modifier.widthIn(max = 200.dp).dimmed(node.isDisabled),
                    color = MaterialTheme.colorScheme.primary, maxLines = 1, overflow = TextOverflow.Ellipsis,
                )
                DropdownMenu(isChoosing, onDismissRequest = { isChoosing = false }) {
                    DropdownMenuItem(text = { Text(node.words.photoLibrary) }, onClick = {
                        isChoosing = false
                        val kind = if (!hasVideos) PickVisualMedia.ImageOnly else if (!hasImages) PickVisualMedia.VideoOnly else PickVisualMedia.ImageAndVideo
                        photos.launch(PickVisualMediaRequest(kind))
                    })
                    DropdownMenuItem(text = { Text(node.words.files) }, onClick = {
                        isChoosing = false
                        files.launch(types.toTypedArray())
                    })
                }
            }
            if (node.file != null && node.progress == null) {
                IconButton(onClick = { node.pick(null) }, enabled = !node.isDisabled) { Icon(node.iconNamed("close"), node.words.removeFile) }
            }
        }
        node.progress?.let { sent ->
            LinearProgressIndicator({ sent }, Modifier.fillMaxWidth().padding(horizontal = 16.dp).padding(bottom = 8.dp))
        }
    }
}

/** What the app that has the file says about it. The file stays there until it is sent. */
private fun Context.describe(uri: Uri): PickedFile {
    var name = uri.lastPathSegment ?: "file"
    var size: Long? = null
    contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME, OpenableColumns.SIZE), null, null, null)?.use {
        if (it.moveToFirst()) {
            it.getString(0)?.let { shown -> name = shown }
            if (!it.isNull(1)) size = it.getLong(1)
        }
    }
    val open = { contentResolver.openInputStream(uri) ?: throw FileNotFoundException("$uri") }
    val length = size ?: open().use { input ->
        val buffer = ByteArray(65536)
        generateSequence { input.read(buffer).takeIf { it >= 0 } }.sumOf { it.toLong() }
    }
    return PickedFile(name, contentResolver.getType(uri) ?: "application/octet-stream", length, open)
}
