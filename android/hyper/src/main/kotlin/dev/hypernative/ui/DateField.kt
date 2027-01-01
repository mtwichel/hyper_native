package dev.hypernative.ui

import android.text.format.DateFormat
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.DatePicker
import androidx.compose.material3.DatePickerDefaults
import androidx.compose.material3.DatePickerDialog
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.SelectableDates
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TimePicker
import androidx.compose.material3.TimePickerDialog
import androidx.compose.material3.TimePickerDialogDefaults
import androidx.compose.material3.TimePickerDisplayMode
import androidx.compose.material3.rememberDatePickerState
import androidx.compose.material3.rememberTimePickerState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.unit.dp
import dev.hypernative.core.DateKind
import java.time.Instant
import java.time.LocalDate
import java.time.LocalDateTime
import java.time.ZoneOffset
import java.time.format.DateTimeFormatter
import java.time.format.FormatStyle

/** Opens Material's pickers for a date, a time, or one after the other. */
@Composable
internal fun DateFieldView(node: Node) {
    val kind = DateKind.of(node.string("kind"))
    val value = kind.parse(node.value)
    // What the open picker starts from. A date with a time asks for the date first.
    var date by remember { mutableStateOf<LocalDateTime?>(null) }
    var time by remember { mutableStateOf<LocalDateTime?>(null) }
    fun clamp(value: LocalDateTime) = kind.clamp(value, node.string("min"), node.string("max"))

    Row(
        Modifier.fillMaxWidth()
            .clickable(enabled = !node.isDisabled, role = Role.Button) {
                val start = clamp(value ?: kind.parse(kind.format(LocalDateTime.now()))!!)
                if (kind.hasDate) date = start else time = start
            }
            .heightIn(min = 56.dp).padding(horizontal = 16.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        InputLabel(node, Modifier.weight(1f))
        Text(value?.let { shown(kind, it) } ?: node.string("placeholder") ?: node.words.choose, Modifier.dimmed(node.isDisabled), color = MaterialTheme.colorScheme.primary)
        if (value != null && node.bool("clearable")) {
            IconButton(onClick = { node.value = "" }, enabled = !node.isDisabled) {
                Icon(node.session.registry.icons.getValue("close"), node.words.clear(node.string("label").orEmpty()))
            }
        }
    }

    date?.let { start ->
        DateDialog(start, kind.parse(node.string("min")), kind.parse(node.string("max")), onDismiss = { date = null }) {
            date = null
            val chosen = it.atTime(start.toLocalTime())
            if (kind.hasTime) time = chosen else node.value = kind.format(clamp(chosen))
        }
    }
    time?.let { start ->
        TimeDialog(start, onDismiss = { time = null }) { hour, minute ->
            time = null
            // The picker has no limits of its own.
            node.value = kind.format(clamp(start.withHour(hour).withMinute(minute)))
        }
    }
}

/** In the device's language, and with its 12 or 24 hours. */
@Composable
private fun shown(kind: DateKind, value: LocalDateTime): String {
    val context = LocalContext.current
    val locale = LocalConfiguration.current.locales[0]
    val hours = DateFormat.getBestDateTimePattern(locale, if (DateFormat.is24HourFormat(context)) "Hm" else "hm")
    return listOfNotNull(
        DateTimeFormatter.ofLocalizedDate(FormatStyle.MEDIUM).withLocale(locale).takeIf { kind.hasDate },
        DateTimeFormatter.ofPattern(hours, locale).takeIf { kind.hasTime },
    ).joinToString(", ", transform = value::format)
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun DateDialog(start: LocalDateTime, min: LocalDateTime?, max: LocalDateTime?, onDismiss: () -> Unit, onChoose: (LocalDate) -> Unit) {
    // The picker counts in UTC, whatever the time zone.
    fun date(millis: Long) = Instant.ofEpochMilli(millis).atZone(ZoneOffset.UTC).toLocalDate()
    val (first, last) = min?.toLocalDate() to max?.toLocalDate()
    val years = DatePickerDefaults.YearRange.let { (first?.year ?: it.first)..(last?.year ?: it.last) }
    val state = rememberDatePickerState(
        initialSelectedDateMillis = start.toLocalDate().atStartOfDay().toInstant(ZoneOffset.UTC).toEpochMilli(),
        yearRange = minOf(years.first, start.year)..maxOf(years.last, start.year),
        selectableDates = object : SelectableDates {
            override fun isSelectableDate(utcTimeMillis: Long) =
                date(utcTimeMillis).let { (first == null || it >= first) && (last == null || it <= last) }
            override fun isSelectableYear(year: Int) = year in years
        },
    )
    DatePickerDialog(
        onDismissRequest = onDismiss,
        confirmButton = {
            TextButton(onClick = { state.selectedDateMillis?.let { onChoose(date(it)) } }, enabled = state.selectedDateMillis != null) {
                Text(stringResource(android.R.string.ok))
            }
        },
        dismissButton = { TextButton(onClick = onDismiss) { Text(stringResource(android.R.string.cancel)) } },
    ) { DatePicker(state) }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun TimeDialog(start: LocalDateTime, onDismiss: () -> Unit, onChoose: (hour: Int, minute: Int) -> Unit) {
    val state = rememberTimePickerState(start.hour, start.minute)
    TimePickerDialog(
        onDismissRequest = onDismiss,
        title = { TimePickerDialogDefaults.Title(TimePickerDisplayMode.Picker) },
        confirmButton = {
            TextButton(onClick = { onChoose(state.hour, state.minute) }) { Text(stringResource(android.R.string.ok)) }
        },
        dismissButton = { TextButton(onClick = onDismiss) { Text(stringResource(android.R.string.cancel)) } },
    ) { TimePicker(state) }
}
