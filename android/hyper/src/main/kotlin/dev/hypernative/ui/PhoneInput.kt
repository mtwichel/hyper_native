package dev.hypernative.ui

import androidx.compose.runtime.Composable
import androidx.compose.runtime.MutableState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.input.OffsetMapping
import androidx.compose.ui.text.input.TransformedText
import androidx.compose.ui.text.input.VisualTransformation
import dev.hypernative.core.Phone

/** The field holds only the digits, so the keyboard never sees its text change. The rest is drawn around them. */
internal class PhoneInput(private val node: Node, typed: MutableState<String>) : VisualTransformation {
    private val country = node.string("country")
    private var typed by typed

    /** What was typed, while it means the number that the server gets. */
    val digits: String
        get() = if (Phone.sent(typed, country) == node.value) typed else Phone.digits(Phone.shown(node.value, country))

    fun enter(text: String) {
        typed = Phone.digits(text)
        node.enter(Phone.sent(typed, country), delay = Node.typingDelay)
    }

    override fun filter(text: AnnotatedString): TransformedText = phoneText(text.text, country)
}

/** A number of digits only as it looks, and where the cursor is in each. */
internal fun phoneText(digits: String, country: String?): TransformedText {
    val shown = Phone.format(digits, 0, country).first
    return TransformedText(AnnotatedString(shown), object : OffsetMapping {
        override fun originalToTransformed(offset: Int) = Phone.format(digits, offset, country).second
        override fun transformedToOriginal(offset: Int) = Phone.digits(shown.take(offset)).length
    })
}

@Composable
internal fun rememberPhone(node: Node): PhoneInput {
    val typed = remember(node.element.uid) { mutableStateOf("") }
    return remember(node.element, node.screen) { PhoneInput(node, typed) }
}
