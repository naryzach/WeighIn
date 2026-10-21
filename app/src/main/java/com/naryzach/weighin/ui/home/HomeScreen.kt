package com.naryzach.weighin.ui.home

import android.bluetooth.BluetoothAdapter
import android.content.Intent
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.animation.core.RepeatMode
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.animation.core.tween
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.background
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.BluetoothDisabled
import androidx.compose.material.icons.filled.CheckCircle
import androidx.compose.material.icons.filled.MonitorWeight
import androidx.compose.material.icons.filled.Settings
import androidx.compose.material.icons.filled.SyncProblem
import androidx.compose.material3.Button
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.scale
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.naryzach.weighin.ble.ScaleManager
import com.naryzach.weighin.ble.ScaleState
import com.naryzach.weighin.core.BodyComposition
import com.naryzach.weighin.core.Sample
import com.naryzach.weighin.core.Trend
import com.naryzach.weighin.core.UnitSystem
import com.naryzach.weighin.core.Units
import com.naryzach.weighin.data.Measurement
import com.naryzach.weighin.data.Settings
import com.naryzach.weighin.ui.components.LocalContainer
import com.naryzach.weighin.ui.components.SectionCard
import com.naryzach.weighin.ui.components.StatTile
import com.naryzach.weighin.ui.components.TrendChart
import com.naryzach.weighin.ui.components.formatShort
import com.naryzach.weighin.ui.components.formatTime
import com.naryzach.weighin.ui.components.relativeTime
import com.naryzach.weighin.ui.theme.extra
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.lazy.items

private const val DAY_MS = 86_400_000L

@Composable
fun HomeScreen(
    onOpenSettings: () -> Unit,
    onOpenPair: () -> Unit,
    onOpenTrends: () -> Unit,
    onOpenHealthSettings: () -> Unit,
) {
    val c = LocalContainer.current
    val settings by c.settingsState.collectAsStateWithLifecycle()
    val analysis by c.analysis.collectAsStateWithLifecycle()
    val scaleState by c.scale.state.collectAsStateWithLifecycle()
    val s = settings ?: return

    val permissions = rememberLauncherForActivityResult(ActivityResultContracts.RequestMultiplePermissions()) { c.scale.refresh() }
    val enableBluetooth = rememberLauncherForActivityResult(ActivityResultContracts.StartActivityForResult()) { c.scale.refresh() }

    LazyColumn(
        Modifier.fillMaxSize(),
        contentPadding = PaddingValues(start = 16.dp, end = 16.dp, top = 8.dp, bottom = 24.dp),
        verticalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        item {
            Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                Text("WeighIn", style = MaterialTheme.typography.headlineMedium, fontWeight = FontWeight.Bold, modifier = Modifier.weight(1f))
                IconButton(onClick = onOpenSettings) { Icon(Icons.Filled.Settings, "Settings") }
            }
        }
        item {
            ScaleCard(
                state = scaleState,
                paired = s.scaleAddress != null,
                scaleName = s.scaleName,
                units = s.units,
                onSetup = onOpenPair,
                onGrantPermission = { permissions.launch(ScaleManager.requiredPermissions()) },
                onEnableBluetooth = { enableBluetooth.launch(Intent(BluetoothAdapter.ACTION_REQUEST_ENABLE)) },
                onDismiss = { c.scale.acknowledge() },
            )
        }
        val latest = analysis.latest
        if (latest != null) {
            item { LatestCard(latest, analysis.previous, s, analysis.weight.trend.lastOrNull(), analysis.weight.samples, analysis.weight.trend) }
            item { ChartCard(s, analysis.weight.samples, analysis.weight.trend, onOpenTrends) }
            if (s.goalKg != null) item { GoalCard(s, analysis.weight.samples, analysis.weight.trend) }
        } else if (s.scaleAddress != null) {
            item {
                SectionCard {
                    Text("No weigh-ins yet", style = MaterialTheme.typography.titleMedium)
                    Text(
                        "Step on the scale with this screen open and your first reading will appear here. You can also add one by hand from History.",
                        style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant,
                    )
                }
            }
        }
        item { HealthCard(s, onOpenHealthSettings) }
    }
}

// ---- the scale card ---------------------------------------------------------------------------------------------

@Composable
private fun ScaleCard(
    state: ScaleState,
    paired: Boolean,
    scaleName: String?,
    units: UnitSystem,
    onSetup: () -> Unit,
    onGrantPermission: () -> Unit,
    onEnableBluetooth: () -> Unit,
    onDismiss: () -> Unit,
) {
    SectionCard {
        when {
            state is ScaleState.Weighing -> Reading(
                number = Units.weightNumber(state.kg, units), unit = Units.weightUnit(units),
                caption = if (state.stable) "Locked in" else "Hold still…", showProgress = !state.stable,
            )
            state is ScaleState.Measuring -> Reading(
                number = Units.weightNumber(state.kg, units), unit = Units.weightUnit(units),
                caption = "Measuring body composition. Keep standing still.", showProgress = true,
            )
            state is ScaleState.Finished -> {
                Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                    Icon(Icons.Filled.CheckCircle, null, tint = MaterialTheme.extra.good, modifier = Modifier.size(36.dp))
                    Column(Modifier.weight(1f)) {
                        Text("${Units.weight(state.result.kg, units)} saved", style = MaterialTheme.typography.titleLarge, fontWeight = FontWeight.SemiBold)
                        Text(
                            if (state.result.impedanceOhm == null) "No body composition this time (the scale gave no impedance)."
                            else "Step off whenever you like.",
                            style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant,
                        )
                    }
                }
            }
            state is ScaleState.Failed -> {
                Header(Icons.Filled.SyncProblem, "That did not work")
                Body(state.message)
                OutlinedButton(onClick = onDismiss) { Text("Try again") }
            }
            state is ScaleState.Connecting -> {
                Header(Icons.Filled.MonitorWeight, "Connecting to your scale…")
                LinearProgressIndicator(Modifier.fillMaxWidth())
            }
            !paired -> {
                Header(Icons.Filled.MonitorWeight, "Connect your scale")
                Body("Pair it once and every weigh-in lands here by itself, with no account and no cloud in between.")
                Surface(
                    shape = RoundedCornerShape(8.dp),
                    color = MaterialTheme.colorScheme.surfaceContainerHigh,
                    modifier = Modifier.fillMaxWidth(),
                ) {
                    Column(
                        Modifier.padding(12.dp),
                        verticalArrangement = Arrangement.spacedBy(6.dp),
                    ) {
                        Text(
                            "Supported scales",
                            style = MaterialTheme.typography.labelLarge,
                            fontWeight = FontWeight.SemiBold,
                            color = MaterialTheme.colorScheme.primary,
                        )
                        Text(
                            "• Vitafit / Fitdays (VT701, Senssun, Runstar, Wellue)\n" +
                            "• Renpho / Yolanda (Elis, QN-Scale, ES series)\n" +
                            "• Xiaomi Mi Scale (Scale 1 & Body Composition Scale 2)\n" +
                            "• Standard Bluetooth SIG scales (Beurer, Sanitas, A&D, Omron)",
                            style = MaterialTheme.typography.bodySmall,
                            color = MaterialTheme.colorScheme.onSurface,
                        )
                        Spacer(Modifier.height(4.dp))
                        Text(
                            "Other scales",
                            style = MaterialTheme.typography.labelLarge,
                            fontWeight = FontWeight.SemiBold,
                            color = MaterialTheme.colorScheme.primary,
                        )
                        Text(
                            "Other Bluetooth scales using open or standard BLE protocols may connect automatically. Proprietary or cloud-locked scales (such as Garmin, Withings, or Fitbit) require custom protocol support; you can record their Bluetooth traffic via Diagnostics in Settings to help add drivers.",
                            style = MaterialTheme.typography.bodySmall,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                        )
                    }
                }
                Button(onClick = onSetup) { Text("Set up scale") }
            }
            state is ScaleState.NeedsPermission -> {
                Header(Icons.Filled.BluetoothDisabled, "Bluetooth permission needed")
                Body("WeighIn needs the Nearby devices permission to find your scale. It is not used for anything else.")
                Button(onClick = onGrantPermission) { Text("Allow") }
            }
            state is ScaleState.BluetoothOff -> {
                Header(Icons.Filled.BluetoothDisabled, "Bluetooth is off")
                Body("Turn Bluetooth on so the scale can reach the phone.")
                Button(onClick = onEnableBluetooth) { Text("Turn on") }
            }
            else -> Waiting(scaleName)
        }
    }
}

@Composable
private fun Header(icon: ImageVector, text: String) {
    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
        Icon(icon, null, tint = MaterialTheme.colorScheme.primary, modifier = Modifier.size(28.dp))
        Text(text, style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.SemiBold)
    }
}

@Composable
private fun Body(text: String) = Text(text, style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)

@Composable
private fun Waiting(scaleName: String?) {
    val transition = rememberInfiniteTransition(label = "pulse")
    val pulse by transition.animateFloat(0f, 1f, infiniteRepeatable(tween(1600), RepeatMode.Restart), label = "p")
    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(16.dp)) {
        Box(Modifier.size(56.dp), contentAlignment = Alignment.Center) {
            Box(
                Modifier.size(56.dp).scale(0.55f + 0.45f * pulse).alpha(1f - pulse)
                    .background(MaterialTheme.colorScheme.primary.copy(alpha = 0.35f), CircleShape),
            )
            Icon(Icons.Filled.MonitorWeight, null, tint = MaterialTheme.colorScheme.primary, modifier = Modifier.size(30.dp))
        }
        Column {
            Text("Step on the scale", style = MaterialTheme.typography.titleLarge, fontWeight = FontWeight.SemiBold)
            Text(
                "Bare feet, then stay still until it finishes." + (scaleName?.let { " Listening for $it." } ?: ""),
                style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant,
            )
        }
    }
}

@Composable
private fun Reading(number: String, unit: String, caption: String, showProgress: Boolean) {
    Column(Modifier.fillMaxWidth(), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(6.dp)) {
        Row(verticalAlignment = Alignment.Bottom) {
            Text(number, fontSize = 72.sp, fontWeight = FontWeight.Bold, color = MaterialTheme.colorScheme.primary)
            Text(unit, style = MaterialTheme.typography.titleLarge, modifier = Modifier.padding(start = 6.dp, bottom = 14.dp))
        }
        Text(caption, style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant, textAlign = TextAlign.Center)
        if (showProgress) LinearProgressIndicator(Modifier.fillMaxWidth())
    }
}

// ---- latest reading ---------------------------------------------------------------------------------------------

@Composable
private fun LatestCard(
    latest: Measurement,
    previous: Measurement?,
    s: Settings,
    trendNow: Double?,
    samples: List<Sample>,
    trend: List<Double>,
) {
    val u = s.units
    SectionCard {
        Row(verticalAlignment = Alignment.Bottom) {
            Text(Units.weightNumber(latest.weightKg, u), fontSize = 48.sp, fontWeight = FontWeight.Bold)
            Text(Units.weightUnit(u), style = MaterialTheme.typography.titleLarge, modifier = Modifier.padding(start = 6.dp, bottom = 8.dp))
            Spacer(Modifier.weight(1f))
            Column(horizontalAlignment = Alignment.End) {
                Text(relativeTime(latest.timeMs), style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
                Text(formatTime(latest.timeMs), style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
            }
        }
        val parts = ArrayList<String>()
        if (previous != null) parts += "${Units.delta(latest.weightKg - previous.weightKg, u)} since last"
        val week = Trend.changeOver(samples, trend, 7, latest.timeMs)
        if (week != null) parts += "${Units.delta(week, u)} trend over 7 days"
        if (parts.isNotEmpty()) Text(parts.joinToString("  ·  "), style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
        if (trendNow != null) Text("Trend weight ${Units.weight(trendNow, u)}", style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.primary)

        val bmi = BodyComposition.bmi(latest.weightKg, s.heightCm)
        val tiles = listOf(
            "Body fat" to (latest.fatPercent?.let { "%.1f%%".format(it) } ?: "–"),
            "Fat mass" to (latest.fatMassKg?.let { Units.weight(it, u) } ?: "–"),
            "Lean mass" to (latest.leanKg?.let { Units.weight(it, u) } ?: "–"),
            "Water" to (latest.waterPercent?.let { "%.1f%%".format(it) } ?: "–"),
            "BMI" to (bmi?.let { "%.1f".format(it) } ?: "–"),
            "Resting burn" to (latest.bmrKcal?.let { "%,d kcal".format(it.toInt()) } ?: "–"),
        )
        tiles.chunked(3).forEach { row ->
            Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                row.forEach { (label, value) -> StatTile(label, value, Modifier.weight(1f)) }
            }
        }
        if (latest.fatPercent != null) {
            Text(
                "Body composition is estimated from the scale's impedance reading. It is best for watching change over weeks, not for exact values.",
                style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant,
            )
        }
    }
}

@Composable
private fun ChartCard(s: Settings, samples: List<Sample>, trend: List<Double>, onOpenTrends: () -> Unit) {
    val now = System.currentTimeMillis()
    val recent = remember(samples, trend, now / 60_000) {
        val idx = samples.indices.filter { samples[it].timeMs >= now - 30 * DAY_MS }
        if (idx.size >= 2) idx else samples.indices.toList()
    }
    if (recent.size < 2) return
    val from = samples[recent.first()].timeMs
    val shown = recent.map { Sample(samples[it].timeMs, Units.toDisplay(samples[it].value, s.units)) }
    val shownTrend = recent.map { Units.toDisplay(trend[it], s.units) }
    SectionCard(Modifier.clickable(onClick = onOpenTrends)) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text(if (from >= now - 31 * DAY_MS) "Last 30 days" else "All readings", style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.SemiBold, modifier = Modifier.weight(1f))
            TextButton(onClick = onOpenTrends) { Text("Trends") }
        }
        TrendChart(shown, shownTrend, from, maxOf(samples[recent.last()].timeMs, from + DAY_MS), height = 150.dp, unit = Units.weightUnit(s.units), compact = true)
    }
}

@Composable
private fun GoalCard(s: Settings, samples: List<Sample>, trend: List<Double>) {
    val goal = s.goalKg ?: return
    if (samples.isEmpty()) return
    val now = System.currentTimeMillis()
    val start = samples.first().value
    val current = trend.last()
    val total = goal - start
    val progress = if (abs(total) < 0.05) 1f else ((current - start) / total).toFloat().coerceIn(0f, 1f)
    val slope = Trend.slopePerWeek(samples)
    val eta = Trend.goalEtaMs(current, goal, slope, now)
    SectionCard(title = "Goal ${Units.weight(goal, s.units)}") {
        LinearProgressIndicator(progress = { progress }, modifier = Modifier.fillMaxWidth().height(8.dp))
        val remaining = goal - current
        val text = when {
            abs(remaining) < 0.2 -> "You are at your goal."
            eta != null -> "${Units.weight(abs(remaining), s.units)} to go. At the current pace, around ${formatShort(eta, withYear = true)}."
            slope == null -> "${Units.weight(abs(remaining), s.units)} to go. A few more weeks of readings will show your pace."
            else -> "${Units.weight(abs(remaining), s.units)} to go. The trend is not moving toward the goal right now."
        }
        Text(text, style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
    }
}

private fun abs(v: Double) = kotlin.math.abs(v)

// ---- Health Connect ---------------------------------------------------------------------------------------------

@Composable
private fun HealthCard(s: Settings, onOpen: () -> Unit) {
    val c = LocalContainer.current
    val pending by c.repo.pendingCount.collectAsStateWithLifecycle(0)
    val sync by c.lastSync.collectAsStateWithLifecycle()
    SectionCard(Modifier.clickable(onClick = onOpen)) {
        if (!s.healthConnect) {
            Text("Google Health", style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.SemiBold)
            Text(
                "Not sharing yet. Turn on Health Connect sharing to send every weigh-in to the Google Health app.",
                style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant,
            )
            OutlinedButton(onClick = onOpen) { Text("Set up sharing") }
        } else {
            val error = sync?.outcome?.error
            Text("Google Health", style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.SemiBold)
            Text(
                when {
                    error != null -> "Sharing is on but the last sync failed: $error"
                    pending > 0 -> "Sharing is on. $pending weigh-in${if (pending == 1) "" else "s"} waiting to be sent."
                    sync != null -> "Sharing is on. Everything is sent (${relativeTime(sync!!.atMs)})."
                    else -> "Sharing is on. Everything is sent."
                },
                style = MaterialTheme.typography.bodyMedium,
                color = if (error != null) MaterialTheme.colorScheme.error else MaterialTheme.colorScheme.onSurfaceVariant,
            )
        }
    }
}
