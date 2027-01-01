package dev.hypernative.core

internal enum class OpenStyle {
    Push, Sheet, Cover, Replace, Browser;

    companion object {
        fun of(name: String?) = entries.find { it.name.lowercase() == name }
    }
}

internal enum class CloseScope {
    Screen, Sheet, Root;

    companion object {
        fun of(name: String?) = entries.find { it.name.lowercase() == name }
    }
}

internal sealed interface Trigger {
    data object Tap : Trigger
    data object Change : Trigger
    data object Appear : Trigger
    data class Every(val seconds: Double) : Trigger

    /** Once, that long after the element arrived. */
    data class After(val seconds: Double) : Trigger

    companion object {
        private val timed = Regex("""(every|after) (\d+(?:\.\d+)?)s""")

        fun of(text: String?): Trigger? = when (text) {
            null -> null
            "tap" -> Tap
            "change" -> Change
            "appear" -> Appear
            else -> timed.matchEntire(text)?.destructured?.let { (word, number) ->
                val seconds = number.toDouble()
                if (seconds < 0.5) null else if (word == "every") Every(seconds) else After(seconds)
            }
        }
    }
}

private val methods = listOf("get", "post", "put", "patch", "delete")

/** The method and the address. */
internal val Element.request: Pair<String, String>?
    get() = methods.firstNotNullOfOrNull { method -> this[method]?.let { method.uppercase() to it } }

internal val Element.open get() = OpenStyle.of(this["open"])
internal val Element.close get() = CloseScope.of(this["close"])

/** What the answer to its request may close, which has to be asked about first. */
internal val Element.guard: CloseScope?
    get() = CloseScope.of(this["guard"])
        .takeIf { tag != "form" && request != null && close == null && this["submit"] == null }

/** Whether it has something for the system's share sheet, with no request. */
internal val Element.isShared get() = this["share"] != null || this["share-url"] != null

/** Text for the clipboard, with no request. */
internal val Element.copy get() = this["copy"]
internal val Element.asksForPush get() = this["ask"] == "push"
internal val Element.trigger get() = Trigger.of(this["trigger"])

/** Whether the server has turned it off. That goes for nothing inside it. */
internal val Element.isDisabled get() = this["disabled"] == "true"

/** Whether the server says that it is chosen. */
internal val Element.isSelected: Boolean get() = this["selected"] == "true"

/** Whether it shows that it is selected before the server has answered. */
internal val Element.selectsItself: Boolean get() = this["select"] == "true" && request != null

/** Whether a tap on this element does something. */
internal val Element.isTappable: Boolean
    get() = (trigger == null || trigger == Trigger.Tap) && tag != "form" && tag != "countdown" &&
        (request != null || close != null || isShared || copy != null || asksForPush || this["submit"] != null)
