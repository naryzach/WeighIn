package com.naryzach.weighin.ui.settings

import android.content.ActivityNotFoundException
import android.content.Intent
import android.net.Uri
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.SegmentedButton
import androidx.compose.material3.SegmentedButtonDefaults
import androidx.compose.material3.SingleChoiceSegmentedButtonRow
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.health.connect.client.HealthConnectClient
import androidx.health.connect.client.PermissionController
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.naryzach.weighin.BuildConfig
import com.naryzach.weighin.core.MeasurementCsv
import com.naryzach.weighin.data.ThemeMode
import com.naryzach.weighin.health.HealthSync
import com.naryzach.weighin.ui.components.LocalContainer
import com.naryzach.weighin.ui.components.LocalSnackbar
import com.naryzach.weighin.ui.components.SectionCard
import com.naryzach.weighin.ui.components.SwitchRow
import com.naryzach.weighin.ui.components.relativeTime
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun SettingsScreen(onBack: () -> Unit, onOpenPair: () -> Unit, onOpenDiagnostics: () -> Unit, onOpenPrivacy: () -> Unit) {
    val c = LocalContainer.current
    val context = LocalContext.current
    val settings by c.settingsState.collectAsStateWithLifecycle()
    val s = settings ?: return
    val scope = rememberCoroutineScope()
    val snackbar = LocalSnackbar.current
    val update: ((com.naryzach.weighin.data.Settings) -> com.naryzach.weighin.data.Settings) -> Unit = { f -> scope.launch { c.settings.update(f) } }
    var confirmDelete by remember { mutableStateOf(false) }

    fun say(text: String) { scope.launch { snackbar.showSnackbar(text) } }

    Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(horizontal = 16.dp, vertical = 8.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
        Row(verticalAlignment = androidx.compose.ui.Alignment.CenterVertically) {
            IconButton(onClick = onBack) { Icon(Icons.AutoMirrored.Filled.ArrowBack, "Back") }
            Text("Settings", style = MaterialTheme.typography.headlineSmall, fontWeight = FontWeight.Bold)
        }

        SectionCard(title = "About you") {
            ProfileForm(s, update)
            Text(
                "Sex, age and height go into the body-fat estimate. After changing them, use Recalculate below to update older readings too.",
                style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant,
            )
        }

        SectionCard(title = "Scale") {
            Text(
                s.scaleName?.let { "Paired with $it" } ?: if (s.scaleAddress != null) "Paired (${s.scaleAddress})" else "No scale paired yet.",
                style = MaterialTheme.typography.bodyLarge,
            )
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                Button(onClick = onOpenPair) { Text(if (s.scaleAddress == null) "Set up scale" else "Change scale") }
                if (s.scaleAddress != null) OutlinedButton(onClick = { update { it.copy(scaleAddress = null, scaleName = null) } }) { Text("Forget") }
            }
            TextButton(onClick = onOpenDiagnostics) { Text("Diagnostics and raw Bluetooth log") }
        }

        HealthConnectSection(s, ::say)

        SectionCard(title = "Your data") {
            val exportLauncher = rememberLauncherForActivityResult(ActivityResultContracts.CreateDocument("text/csv")) { uri: Uri? ->
                if (uri != null) scope.launch {
                    val text = MeasurementCsv.export(c.repo.snapshot())
                    val ok = withContext(Dispatchers.IO) {
                        runCatching { context.contentResolver.openOutputStream(uri)?.use { it.write(text.toByteArray()) } }.isSuccess
                    }
                    say(if (ok) "Exported." else "Could not write the file.")
                }
            }
            val importLauncher = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()) { uri: Uri? ->
                if (uri != null) scope.launch {
                    val text = withContext(Dispatchers.IO) { runCatching { context.contentResolver.openInputStream(uri)?.use { it.readBytes().decodeToString() } }.getOrNull() }
                    if (text == null) { say("Could not read the file."); return@launch }
                    val parsed = MeasurementCsv.parse(text, s.units)
                    if (parsed.problem != null) { say(parsed.problem); return@launch }
                    val added = c.repo.import(parsed.rows)
                    say("Imported $added new reading${if (added == 1) "" else "s"}" + (if (parsed.skipped > 0) ", skipped ${parsed.skipped} rows I could not read." else "."))
                }
            }
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                OutlinedButton(onClick = { exportLauncher.launch("weighin.csv") }) { Text("Export CSV") }
                OutlinedButton(onClick = { importLauncher.launch(arrayOf("*/*")) }) { Text("Import CSV") }
            }
            Text(
                "Import reads spreadsheets from other weight apps: it looks for a date column and a weight column (with kg or lb in the header) and optional body fat.",
                style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant,
            )
            OutlinedButton(onClick = {
                scope.launch { val n = c.repo.recalculateAll(); say("Recalculated $n reading${if (n == 1) "" else "s"}.") }
            }) { Text("Recalculate body composition") }
            TextButton(onClick = { confirmDelete = true }) { Text("Delete all readings", color = MaterialTheme.colorScheme.error) }
        }

        SectionCard(title = "Appearance") {
            SingleChoiceSegmentedButtonRow(Modifier.fillMaxWidth()) {
                ThemeMode.entries.forEachIndexed { i, mode ->
                    SegmentedButton(
                        selected = s.themeMode == mode, onClick = { update { it.copy(themeMode = mode) } },
                        shape = SegmentedButtonDefaults.itemShape(i, ThemeMode.entries.size),
                    ) { Text(mode.name.lowercase().replaceFirstChar { it.uppercase() }) }
                }
            }
        }

        SectionCard(title = "About") {
            Text("WeighIn ${BuildConfig.VERSION_NAME}", style = MaterialTheme.typography.bodyLarge)
            Text(
                "Talks to supported Bluetooth scales (Vitafit, Renpho, Xiaomi, and standard Bluetooth scales) directly, with no account. Reverse engineering inspired by the openScale project.",
                style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant,
            )
            TextButton(onClick = onOpenPrivacy) { Text("What this app stores and shares") }
        }
    }

    if (confirmDelete) {
        AlertDialog(
            onDismissRequest = { confirmDelete = false },
            title = { Text("Delete everything?") },
            text = { Text("All readings are removed from this app, and from Health Connect if you were sharing. This cannot be undone. Export a CSV first if you want a copy.") },
            confirmButton = { TextButton(onClick = { confirmDelete = false; scope.launch { c.repo.clearAll(); say("Deleted.") } }) { Text("Delete", color = MaterialTheme.colorScheme.error) } },
            dismissButton = { TextButton(onClick = { confirmDelete = false }) { Text("Cancel") } },
        )
    }
}

@Composable
private fun HealthConnectSection(s: com.naryzach.weighin.data.Settings, say: (String) -> Unit) {
    val c = LocalContainer.current
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    val pending by c.repo.pendingCount.collectAsStateWithLifecycle(0)
    val sync by c.lastSync.collectAsStateWithLifecycle()
    val availability = remember(s.healthConnect) { c.health.availability() }
    var busy by remember { mutableStateOf(false) }
    // what the permission screen was opened for, so the answer goes to the right place
    var wantExtras by remember { mutableStateOf(false) }

    val request = rememberLauncherForActivityResult(PermissionController.createRequestPermissionResultContract()) { granted ->
        scope.launch {
            val needed = HealthSync.permissions(wantExtras)
            if (granted.containsAll(needed)) {
                c.settings.update { it.copy(healthConnect = true, healthExtras = wantExtras) }
                busy = true
                val o = c.syncNow(resendAll = true)
                busy = false
                say(o.error ?: "Sent ${o.written} reading${if (o.written == 1) "" else "s"} to Health Connect.")
            } else {
                say("Health Connect access was not granted.")
            }
        }
    }

    SectionCard(title = "Google Health (via Health Connect)") {
        when (availability) {
            HealthSync.Availability.UNAVAILABLE, HealthSync.Availability.UPDATE_REQUIRED -> {
                Text(
                    if (availability == HealthSync.Availability.UPDATE_REQUIRED) "Health Connect needs an update before WeighIn can use it."
                    else "Health Connect is not installed on this phone.",
                    style = MaterialTheme.typography.bodyMedium,
                )
                Button(onClick = {
                    val id = "com.google.android.apps.healthdata"
                    try { context.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse("market://details?id=$id"))) }
                    catch (_: ActivityNotFoundException) { context.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse("https://play.google.com/store/apps/details?id=$id"))) }
                }) { Text("Open Play Store") }
            }
            HealthSync.Availability.AVAILABLE -> {
                SwitchRow(
                    "Share weigh-ins", "Writes weight and body fat to Health Connect after each reading.", s.healthConnect,
                    { on ->
                        if (on) { wantExtras = s.healthExtras; request.launch(HealthSync.permissions(s.healthExtras)) }
                        else scope.launch { c.settings.update { it.copy(healthConnect = false) } }
                    },
                )
                SwitchRow(
                    "Also share lean mass, body water and resting burn",
                    "Google Health does not read these, but other Health Connect apps can.",
                    s.healthExtras,
                    { on ->
                        if (on && s.healthConnect) { wantExtras = true; request.launch(HealthSync.permissions(true)) }
                        else scope.launch {
                            c.settings.update { it.copy(healthExtras = on) }
                            if (!on) c.health.removeExtras()
                        }
                    },
                )
                if (s.healthConnect) {
                    val error = sync?.outcome?.error
                    Text(
                        when {
                            error != null -> "Last sync failed: $error"
                            pending > 0 -> "$pending reading${if (pending == 1) "" else "s"} waiting to be sent."
                            sync != null -> "Up to date (last sync ${relativeTime(sync!!.atMs)})."
                            else -> "Up to date."
                        },
                        style = MaterialTheme.typography.bodyMedium,
                        color = if (error != null) MaterialTheme.colorScheme.error else MaterialTheme.colorScheme.onSurfaceVariant,
                    )
                    Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        OutlinedButton(enabled = !busy, onClick = {
                            scope.launch { busy = true; val o = c.syncNow(); busy = false; say(o.error ?: "Synced.") }
                        }) { Text("Sync now") }
                        OutlinedButton(enabled = !busy, onClick = {
                            scope.launch { busy = true; val o = c.syncNow(resendAll = true); busy = false; say(o.error ?: "Sent ${o.written} reading${if (o.written == 1) "" else "s"} again.") }
                        }) { Text("Send all again") }
                    }
                }
                OutlinedButton(onClick = {
                    runCatching { context.startActivity(Intent(HealthConnectClient.ACTION_HEALTH_CONNECT_SETTINGS)) }
                }) { Text("Open Health Connect") }
                Text(
                    "One more step lives on the Google side: open the Google Health app, go to Connections, then Partner apps, set up " +
                        "Health Connect sync and allow Weight and Body fat. Google Health reads only those two from other apps.",
                    style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant,
                )
            }
        }
    }
}
