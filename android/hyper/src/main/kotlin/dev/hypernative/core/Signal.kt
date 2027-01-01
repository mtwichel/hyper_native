package dev.hypernative.core

/** What the user feels or hears when an answer arrives. [sound] is the name of one that the app has registered. */
internal data class Signal(val haptic: Haptic?, val sound: String?) {
    enum class Haptic { Success, Warning, Error }

    companion object {
        /** Null if the answer asks for neither. */
        fun of(response: Response): Signal? {
            val name = response.headers["hyper-haptic"]
            val signal = Signal(Haptic.entries.find { it.name.lowercase() == name }, response.headers["hyper-sound"])
            return signal.takeIf { it.haptic != null || it.sound != null }
        }
    }
}
