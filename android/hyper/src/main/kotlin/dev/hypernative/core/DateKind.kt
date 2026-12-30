package dev.hypernative.core

import java.time.DateTimeException
import java.time.LocalDate
import java.time.LocalDateTime
import java.time.LocalTime
import java.time.temporal.ChronoUnit

/**
 * What a `date-field` asks for. Its values are as on a wall clock, with no time zone:
 * `2027-01-10`, `18:00` or `2027-01-10T18:00`.
 */
internal enum class DateKind(val hasDate: Boolean, val hasTime: Boolean) {
    Date(true, false), Time(false, true), DateTime(true, true);

    /** A time is on the first day of 1970. Null if [text] is something else. */
    fun parse(text: String?): LocalDateTime? = try {
        when (this) {
            Date -> text?.let(LocalDate::parse)?.atStartOfDay()
            Time -> text?.let(LocalTime::parse)?.atDate(LocalDate.ofEpochDay(0))
            DateTime -> text?.let(LocalDateTime::parse)
        }
    } catch (_: DateTimeException) {
        null
    }

    fun format(value: LocalDateTime): String = value.truncatedTo(ChronoUnit.MINUTES).let {
        when (this) {
            Date -> it.toLocalDate()
            Time -> it.toLocalTime()
            DateTime -> it
        }
    }.toString()

    /** The closest value from [min] to [max]. */
    fun clamp(value: LocalDateTime, min: String?, max: String?): LocalDateTime {
        val low = parse(min)
        val high = parse(max)
        return if (low != null && value < low) low else if (high != null && value > high) high else value
    }

    companion object {
        fun of(name: String?) = entries.find { it.name.equals(name, ignoreCase = true) } ?: Date
    }
}
