package dev.hypernative.ui

import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.autofill.ContentType
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.semantics.contentType
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.input.KeyboardType

/** Names and addresses, which corrections would spoil. */
private val exactKinds = setOf("email", "number", "password", "code", "url", "username", "phone")

/** The keyboard that suits what a text field is for. */
internal fun keyboardFor(node: Node, kind: String?): KeyboardOptions {
    val isProse = kind !in exactKinds
    return KeyboardOptions(
        keyboardType = when (kind) {
            "email" -> KeyboardType.Email
            "number" -> KeyboardType.Decimal
            "password" -> KeyboardType.Password
            "code" -> KeyboardType.Number
            "url" -> KeyboardType.Uri
            "phone" -> KeyboardType.Phone
            else -> KeyboardType.Text
        },
        capitalization = when (node.string("autocapitalize")) {
            "none" -> KeyboardCapitalization.None
            "sentences" -> KeyboardCapitalization.Sentences
            "words" -> KeyboardCapitalization.Words
            "characters" -> KeyboardCapitalization.Characters
            else -> if (isProse) KeyboardCapitalization.Sentences else KeyboardCapitalization.None
        },
        autoCorrectEnabled = node.string("autocorrect")?.let { it != "off" } ?: isProse,
    )
}

/** What the system can fill in, and whether the field has the focus when it first appears. */
@Composable
internal fun Modifier.textHints(node: Node, kind: String?): Modifier {
    val focus = remember { FocusRequester() }
    var hasAppeared by rememberSaveable { mutableStateOf(false) }
    LaunchedEffect(Unit) {
        if (!hasAppeared && node.bool("autofocus")) focus.requestFocus()
        hasAppeared = true
    }
    val type = when (kind) {
        "email" -> ContentType.EmailAddress
        "code" -> ContentType.SmsOtpCode
        "username" -> ContentType.Username
        "phone" -> ContentType.PhoneNumber
        else -> null
    }
    return focusRequester(focus).then(if (type == null) Modifier else Modifier.semantics { contentType = type })
}
