package com.naryzach.weighin.ui.settings

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.DatePicker
import androidx.compose.material3.DatePickerDialog
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.SegmentedButton
import androidx.compose.material3.SegmentedButtonDefaults
import androidx.compose.material3.SingleChoiceSegmentedButtonRow
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.rememberDatePickerState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import com.naryzach.weighin.core.Sex
import com.naryzach.weighin.core.UnitSystem
import com.naryzach.weighin.core.Units
import com.naryzach.weighin.data.Settings
import com.naryzach.weighin.ui.components.formatDate
import com.naryzach.weighin.ui.components.parseDecimal
import java.time.LocalDate
import java.time.ZoneId
import java.time.ZoneOffset
import kotlin.math.roundToInt

/**
 * Who is on the scale: the body-fat equations need sex, age and height, and the rest is display (units, goal).
 * [onChange] hands back a transform to apply to the stored settings.
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun ProfileForm(s: Settings, onChange: ((Settings) -> Settings) -> Unit) {
    var pickBirthday by remember { mutableStateOf(false) }
    Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
        Text("Units", style = MaterialTheme.typography.labelLarge)
        SingleChoiceSegmentedButtonRow(Modifier.fillMaxWidth()) {
            UnitSystem.entries.forEachIndexed { i, u ->
                SegmentedButton(
                    selected = s.units == u, onClick = { onChange { it.copy(units = u) } },
                    shape = SegmentedButtonDefaults.itemShape(i, UnitSystem.entries.size),
                ) { Text(if (u == UnitSystem.METRIC) "kg, cm" else "lb, ft") }
            }
        }

        Text("Sex (used by the body-fat estimate)", style = MaterialTheme.typography.labelLarge)
        SingleChoiceSegmentedButtonRow(Modifier.fillMaxWidth()) {
            Sex.entries.forEachIndexed { i, sex ->
                SegmentedButton(
                    selected = s.sex == sex, onClick = { onChange { it.copy(sex = sex) } },
                    shape = SegmentedButtonDefaults.itemShape(i, Sex.entries.size),
                ) { Text(if (sex == Sex.MALE) "Male" else "Female") }
            }
        }

        OutlinedButton(onClick = { pickBirthday = true }, modifier = Modifier.fillMaxWidth()) {
            Text(s.birthEpochDay?.let { "Born ${formatDate(LocalDate.ofEpochDay(it).atStartOfDay(ZoneId.systemDefault()).toInstant().toEpochMilli())}" } ?: "Set your birthday")
        }

        HeightField(s, onChange)
        GoalField(s, onChange)
    }

    if (pickBirthday) {
        val initial = (s.birthEpochDay ?: LocalDate.now().minusYears(35).toEpochDay()) * 86_400_000L
        val state = rememberDatePickerState(initialSelectedDateMillis = initial, yearRange = 1920..LocalDate.now().year)
        DatePickerDialog(
            onDismissRequest = { pickBirthday = false },
            confirmButton = {
                TextButton(onClick = {
                    state.selectedDateMillis?.let { ms ->
                        val day = java.time.Instant.ofEpochMilli(ms).atZone(ZoneOffset.UTC).toLocalDate().toEpochDay()
                        onChange { it.copy(birthEpochDay = day) }
                    }
                    pickBirthday = false
                }) { Text("OK") }
            },
            dismissButton = { TextButton(onClick = { pickBirthday = false }) { Text("Cancel") } },
        ) { DatePicker(state) }
    }
}

@Composable
private fun HeightField(s: Settings, onChange: ((Settings) -> Settings) -> Unit) {
    if (s.units == UnitSystem.METRIC) {
        var text by remember { mutableStateOf(s.heightCm.roundToInt().toString()) }
        OutlinedTextField(
            text, { v ->
                text = v
                parseDecimal(v)?.takeIf { it in 100.0..250.0 }?.let { cm -> onChange { it.copy(heightCm = cm) } }
            },
            label = { Text("Height (cm)") }, singleLine = true, modifier = Modifier.fillMaxWidth(),
            keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Number),
            isError = parseDecimal(text)?.let { it !in 100.0..250.0 } ?: true,
        )
    } else {
        val (f0, i0) = Units.feetInches(s.heightCm)
        var feet by remember { mutableStateOf(f0.toString()) }
        var inches by remember { mutableStateOf(i0.toString()) }
        fun commit() {
            val f = feet.toIntOrNull() ?: return
            val i = inches.toIntOrNull() ?: return
            val cm = Units.cmFromFeetInches(f, i)
            if (cm in 100.0..250.0) onChange { it.copy(heightCm = cm) }
        }
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            OutlinedTextField(
                feet, { feet = it; commit() }, label = { Text("Height (ft)") }, singleLine = true, modifier = Modifier.weight(1f),
                keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Number),
            )
            OutlinedTextField(
                inches, { inches = it; commit() }, label = { Text("in") }, singleLine = true, modifier = Modifier.weight(1f),
                keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Number),
            )
        }
    }
}

@Composable
private fun GoalField(s: Settings, onChange: ((Settings) -> Settings) -> Unit) {
    var text by remember(s.units) { mutableStateOf(s.goalKg?.let { Units.weightNumber(it, s.units).trimEnd('0').trimEnd('.') } ?: "") }
    OutlinedTextField(
        text, { v ->
            text = v
            if (v.isBlank()) onChange { it.copy(goalKg = null) }
            else parseDecimal(v)?.let { Units.fromDisplay(it, s.units) }?.takeIf { it in 20.0..400.0 }?.let { kg -> onChange { it.copy(goalKg = kg) } }
        },
        label = { Text("Goal weight (${Units.weightUnit(s.units)}, optional)") }, singleLine = true, modifier = Modifier.fillMaxWidth(),
        keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Decimal),
    )
}
