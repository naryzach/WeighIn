package com.naryzach.weighin.ui.history

import android.text.format.DateFormat
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Add
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.DatePicker
import androidx.compose.material3.DatePickerDialog
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.FloatingActionButton
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.SnackbarResult
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TimePicker
import androidx.compose.material3.rememberDatePickerState
import androidx.compose.material3.rememberTimePickerState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.naryzach.weighin.core.UnitSystem
import com.naryzach.weighin.core.Units
import com.naryzach.weighin.data.Measurement
import com.naryzach.weighin.data.SOURCE_MANUAL
import com.naryzach.weighin.data.SOURCE_SCALE
import com.naryzach.weighin.ui.components.LocalContainer
import com.naryzach.weighin.ui.components.LocalSnackbar
import com.naryzach.weighin.ui.components.formatDate
import com.naryzach.weighin.ui.components.formatDay
import com.naryzach.weighin.ui.components.formatMonth
import com.naryzach.weighin.ui.components.formatTime
import com.naryzach.weighin.ui.components.localDate
import com.naryzach.weighin.ui.components.parseDecimal
import kotlinx.coroutines.launch
import java.time.Instant
import java.time.LocalDate
import java.time.LocalTime
import java.time.ZoneId
import java.time.ZoneOffset
import java.util.Locale

@Composable
fun HistoryScreen() {
    val c = LocalContainer.current
    val settings by c.settingsState.collectAsStateWithLifecycle()
    val analysis by c.analysis.collectAsStateWithLifecycle()
    val s = settings ?: return
    val snackbar = LocalSnackbar.current
    val scope = rememberCoroutineScope()
    var editing by remember { mutableStateOf<Measurement?>(null) }
    var adding by remember { mutableStateOf(false) }

    // newest first, each row compared with the reading before it in time
    val rows = remember(analysis) { analysis.rows.mapIndexed { i, m -> m to analysis.rows.getOrNull(i - 1) }.asReversed() }

    Box(Modifier.fillMaxSize()) {
        LazyColumn(
            Modifier.fillMaxSize(),
            contentPadding = PaddingValues(start = 16.dp, end = 16.dp, top = 8.dp, bottom = 96.dp),
        ) {
            item { Text("History", style = MaterialTheme.typography.headlineMedium, fontWeight = FontWeight.Bold, modifier = Modifier.padding(bottom = 8.dp)) }
            if (rows.isEmpty()) {
                item {
                    Text(
                        "Nothing here yet. Weigh-ins from the scale appear automatically; tap + to add one by hand or import a CSV from Settings.",
                        style = MaterialTheme.typography.bodyLarge, color = MaterialTheme.colorScheme.onSurfaceVariant,
                        modifier = Modifier.padding(vertical = 24.dp),
                    )
                }
            }
            var lastMonth = ""
            rows.forEach { (m, prev) ->
                val month = formatMonth(m.timeMs)
                if (month != lastMonth) {
                    lastMonth = month
                    item(key = "h-$month") {
                        Text(month, style = MaterialTheme.typography.titleSmall, color = MaterialTheme.colorScheme.primary, modifier = Modifier.padding(top = 16.dp, bottom = 4.dp))
                    }
                }
                item(key = m.id) { HistoryRow(m, prev, s.units) { editing = m } }
            }
        }
        FloatingActionButton(onClick = { adding = true }, modifier = Modifier.align(Alignment.BottomEnd).padding(20.dp)) {
            Icon(Icons.Filled.Add, "Add a weigh-in")
        }
    }

    if (adding || editing != null) {
        val initial = editing
        MeasurementDialog(
            initial = initial,
            units = s.units,
            onDismiss = { adding = false; editing = null },
            onSave = { time, kg, fat, note ->
                scope.launch {
                    if (initial == null) c.repo.addManual(time, kg, fat, note) else c.repo.edit(initial, time, kg, fat, note)
                }
                adding = false; editing = null
            },
            onDelete = initial?.let { m ->
                {
                    adding = false; editing = null
                    scope.launch {
                        c.repo.delete(m)
                        val r = snackbar.showSnackbar("Deleted ${Units.weight(m.weightKg, s.units)}", "Undo", duration = androidx.compose.material3.SnackbarDuration.Long)
                        if (r == SnackbarResult.ActionPerformed) c.repo.restore(m)
                    }
                }
            },
        )
    }
}

@Composable
private fun HistoryRow(m: Measurement, prev: Measurement?, units: UnitSystem, onClick: () -> Unit) {
    Column(Modifier.fillMaxWidth().clickable(onClick = onClick)) {
        Row(Modifier.fillMaxWidth().padding(vertical = 12.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
            Column(Modifier.weight(1f)) {
                Text(formatDay(m.timeMs), style = MaterialTheme.typography.bodyLarge, fontWeight = FontWeight.Medium)
                Text(
                    formatTime(m.timeMs) + when (m.source) { SOURCE_SCALE -> ""; SOURCE_MANUAL -> "  ·  entered by hand"; else -> "  ·  imported" },
                    style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant,
                )
            }
            Column(horizontalAlignment = Alignment.End) {
                Text(Units.weight(m.weightKg, units), style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.SemiBold)
                val sub = buildList {
                    if (prev != null) add(Units.delta(m.weightKg - prev.weightKg, units))
                    m.fatPercent?.let { add(String.format(Locale.US, "%.1f%% fat", it)) }
                }.joinToString("  ·  ")
                if (sub.isNotEmpty()) Text(sub, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
            }
        }
        HorizontalDivider(color = MaterialTheme.colorScheme.outlineVariant)
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun MeasurementDialog(
    initial: Measurement?,
    units: UnitSystem,
    onDismiss: () -> Unit,
    onSave: (timeMs: Long, kg: Double, fat: Double?, note: String?) -> Unit,
    onDelete: (() -> Unit)?,
) {
    val context = LocalContext.current
    val zone = ZoneId.systemDefault()
    var timeMs by remember { mutableStateOf(initial?.timeMs ?: System.currentTimeMillis()) }
    var weight by remember { mutableStateOf(initial?.let { Units.weightNumber(it.weightKg, units, 2).trimEnd('0').trimEnd('.') } ?: "") }
    var fat by remember { mutableStateOf(initial?.fatPercent?.let { String.format(Locale.US, "%.1f", it) } ?: "") }
    var note by remember { mutableStateOf(initial?.note ?: "") }
    var pickDate by remember { mutableStateOf(false) }
    var pickTime by remember { mutableStateOf(false) }

    val kg = parseDecimal(weight)?.let { Units.fromDisplay(it, units) }
    val fatValue = if (fat.isBlank()) null else parseDecimal(fat)
    val valid = kg != null && kg in 2.0..400.0 && (fat.isBlank() || fatValue != null && fatValue in 2.0..70.0)

    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text(if (initial == null) "Add a weigh-in" else "Edit weigh-in") },
        text = {
            Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    OutlinedButton(onClick = { pickDate = true }, modifier = Modifier.weight(1f)) { Text(formatDate(timeMs)) }
                    OutlinedButton(onClick = { pickTime = true }) { Text(formatTime(timeMs)) }
                }
                OutlinedTextField(
                    weight, { weight = it }, label = { Text("Weight (${Units.weightUnit(units)})") }, singleLine = true,
                    keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Decimal), modifier = Modifier.fillMaxWidth(),
                )
                OutlinedTextField(
                    fat, { fat = it }, label = { Text("Body fat % (optional)") }, singleLine = true,
                    keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Decimal), modifier = Modifier.fillMaxWidth(),
                )
                OutlinedTextField(note, { note = it }, label = { Text("Note (optional)") }, modifier = Modifier.fillMaxWidth())
                if (initial?.impedanceOhm != null) {
                    Text("Scale impedance ${initial.impedanceOhm} Ω", style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                }
            }
        },
        confirmButton = { TextButton(onClick = { onSave(timeMs, kg!!, fatValue, note) }, enabled = valid) { Text("Save") } },
        dismissButton = {
            Row {
                if (onDelete != null) TextButton(onClick = onDelete) { Text("Delete", color = MaterialTheme.colorScheme.error) }
                TextButton(onClick = onDismiss) { Text("Cancel") }
            }
        },
    )

    if (pickDate) {
        val state = rememberDatePickerState(initialSelectedDateMillis = localDate(timeMs).atStartOfDay(ZoneOffset.UTC).toInstant().toEpochMilli())
        DatePickerDialog(
            onDismissRequest = { pickDate = false },
            confirmButton = {
                TextButton(onClick = {
                    state.selectedDateMillis?.let { picked ->
                        val day = Instant.ofEpochMilli(picked).atZone(ZoneOffset.UTC).toLocalDate()
                        val time = Instant.ofEpochMilli(timeMs).atZone(zone).toLocalTime()
                        timeMs = day.atTime(time).atZone(zone).toInstant().toEpochMilli()
                    }
                    pickDate = false
                }) { Text("OK") }
            },
            dismissButton = { TextButton(onClick = { pickDate = false }) { Text("Cancel") } },
        ) { DatePicker(state) }
    }
    if (pickTime) {
        val t = Instant.ofEpochMilli(timeMs).atZone(zone).toLocalTime()
        val state = rememberTimePickerState(t.hour, t.minute, DateFormat.is24HourFormat(context))
        AlertDialog(
            onDismissRequest = { pickTime = false },
            text = { TimePicker(state) },
            confirmButton = {
                TextButton(onClick = {
                    val day: LocalDate = localDate(timeMs)
                    timeMs = day.atTime(LocalTime.of(state.hour, state.minute)).atZone(zone).toInstant().toEpochMilli()
                    pickTime = false
                }) { Text("OK") }
            },
            dismissButton = { TextButton(onClick = { pickTime = false }) { Text("Cancel") } },
        )
    }
}
