package com.naryzach.weighin.ui.settings

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Spacer
import androidx.compose.material.icons.filled.DeleteOutline
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalClipboardManager
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.naryzach.weighin.ble.ScaleState
import com.naryzach.weighin.ui.components.LocalContainer
import com.naryzach.weighin.ui.components.LocalSnackbar
import kotlinx.coroutines.launch
import androidx.compose.runtime.rememberCoroutineScope

/**
 * For when something does not work, or a different Vitafit model shows up: every Bluetooth frame in and out, the
 * services the scale offers, and a simulated weigh-in that needs no scale at all.
 */
@Composable
fun DiagnosticsScreen(onBack: () -> Unit) {
    val c = LocalContainer.current
    val log by c.scale.log.collectAsStateWithLifecycle()
    val state by c.scale.state.collectAsStateWithLifecycle()
    val clipboard = LocalClipboardManager.current
    val snackbar = LocalSnackbar.current
    val scope = rememberCoroutineScope()
    val listState = rememberLazyListState()
    LaunchedEffect(log.size) { if (log.isNotEmpty()) listState.scrollToItem(log.size - 1) }

    Column(Modifier.fillMaxSize().padding(horizontal = 16.dp, vertical = 8.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            IconButton(onClick = onBack) { Icon(Icons.AutoMirrored.Filled.ArrowBack, "Back") }
            Text("Diagnostics", style = MaterialTheme.typography.headlineSmall, fontWeight = FontWeight.Bold)
        }
        Text("State: ${describe(state)}", style = MaterialTheme.typography.bodyMedium)
        Row(
            Modifier.fillMaxWidth(),
            horizontalArrangement = Arrangement.spacedBy(8.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            OutlinedButton(
                onClick = { c.scale.simulate() },
                contentPadding = PaddingValues(horizontal = 12.dp, vertical = 6.dp),
            ) {
                Text("Simulate")
            }
            OutlinedButton(
                onClick = { c.scale.simulate(slowdown = 4) },
                contentPadding = PaddingValues(horizontal = 12.dp, vertical = 6.dp),
            ) {
                Text("Slowly")
            }
            OutlinedButton(
                onClick = {
                    clipboard.setText(AnnotatedString(log.joinToString("\n")))
                    scope.launch { snackbar.showSnackbar("Log copied.") }
                },
                contentPadding = PaddingValues(horizontal = 12.dp, vertical = 6.dp),
            ) {
                Text("Copy")
            }
            Spacer(Modifier.weight(1f))
            IconButton(
                onClick = { c.scale.clearLog() },
                enabled = log.isNotEmpty(),
            ) {
                Icon(
                    Icons.Filled.DeleteOutline,
                    contentDescription = "Clear log",
                    tint = if (log.isNotEmpty()) MaterialTheme.colorScheme.onSurfaceVariant else MaterialTheme.colorScheme.onSurfaceVariant.copy(alpha = 0.38f),
                )
            }
        }
        Text(
            "The simulation runs the same code as a real scale (frame parsing, the weigh-in steps, body composition, saving and Health Connect) without Bluetooth. It does add a reading to your history.",
            style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant,
        )
        LazyColumn(Modifier.fillMaxSize(), state = listState) {
            items(log) { line ->
                Text(line, fontFamily = FontFamily.Monospace, fontSize = 11.sp, lineHeight = 14.sp,
                    color = if (" err " in line) MaterialTheme.colorScheme.error else MaterialTheme.colorScheme.onSurface)
            }
        }
    }
}

private fun describe(s: ScaleState) = when (s) {
    ScaleState.Idle -> "idle"
    ScaleState.BluetoothOff -> "Bluetooth off"
    ScaleState.NeedsPermission -> "needs permission"
    ScaleState.Searching -> "searching for the scale"
    ScaleState.Connecting -> "connecting"
    is ScaleState.Weighing -> "weighing ${s.kg} kg${if (s.stable) " (stable)" else ""}"
    is ScaleState.Measuring -> "measuring impedance at ${s.kg} kg"
    is ScaleState.Finished -> "finished: ${s.result.kg} kg, ${s.result.impedanceOhm ?: "no"} ohm"
    is ScaleState.Failed -> "failed: ${s.message}"
}
