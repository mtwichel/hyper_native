package dev.hypernative.core

/**
 * What the client says by itself, such as in the user's language. Whatever is left out stays English. What the server
 * sends, such as a `label`, is used instead where there is one. docs/words.md says where each of them shows.
 */
class HyperWords(
    // Messages
    val unreachable: String = "Can't reach the server. Check your connection and try again.",
    val somethingWrong: String = "Something went wrong. Please try again.",
    val uploadFailed: String = "The file could not be uploaded. Please try again.",
    val tooLarge: String = "That is too large to send.",
    val fileTooLarge: (size: String) -> String = { "That file is too large. Choose one of at most $it." },
    /** A size under 1 KB, in [fileTooLarge]. */
    val bytes: (count: Int) -> String = { "$it bytes" },
    val fileNotOpened: String = "That file could not be opened. Please try again.",
    val showingOld: (time: String) -> String = { "Can't reach the server. Showing what was here at $it." },
    val loadFailed: String = "Couldn't load this",
    val signInNotOpened: String = "Couldn't open the page to sign in.",
    val signInFailed: String = "Signing in didn't work. Please try again.",
    val noApp: String = "No app on this device can open this.",
    val copied: String = "Copied",

    // Buttons
    val retry: String = "Try again",
    val ok: String = "OK",
    val cancel: String = "Cancel",
    val back: String = "Back",
    val close: String = "Close",
    val discard: String = "Discard",
    val more: String = "More",
    val choose: String = "Choose",
    val clear: (label: String) -> String = { "Clear $it" },
    val clearSearch: String = "Clear search",
    val photoLibrary: String = "Photo library",
    val files: String = "Files",
    val chooseFile: String = "Choose a file",
    val removeFile: String = "Remove file",
    val search: String = "Search",
    val add: String = "Add",
    val addValue: (text: String) -> String = { "Add “$it”" },
    val remove: (label: String) -> String = { "Remove $it" },

    // Read aloud
    val selected: String = "Selected",
    val image: String = "Image",
    val openFullScreen: String = "Open full screen",
    val play: String = "Play",
    val pause: String = "Pause",
    val position: String = "Position",
    val showControls: String = "Show controls",
    val hideControls: String = "Hide controls",
    val soundOn: String = "Turn sound on",
    val soundOff: String = "Turn sound off",
    val fullScreen: String = "Full screen",
    val leaveFullScreen: String = "Leave full screen",
    val decrease: (label: String) -> String = { "Decrease $it" },
    val increase: (label: String) -> String = { "Increase $it" },
    val timeLeft: String = "Time left",
    /** Those that are 0 may be left out, unless all of them are. */
    val duration: (hours: Int, minutes: Int, seconds: Int) -> String = ::englishDuration,
    val suggestions: (count: Int) -> String = { if (it == 1) "1 suggestion" else "$it suggestions" },
    val qrCode: String = "QR code",
    val barcode: String = "Barcode",
    val map: String = "Map",
    val pin: String = "Pin",
)

/** Such as `1 minute 30 seconds`. */
private fun englishDuration(hours: Int, minutes: Int, seconds: Int): String =
    listOf(hours to "hour", minutes to "minute", seconds to "second")
        .filter { it.first > 0 }
        .joinToString(" ") { (count, unit) -> "$count $unit${if (count == 1) "" else "s"}" }
        .ifEmpty { "0 seconds" }
