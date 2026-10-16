package com.naryzach.weighin.ui.settings

import android.bluetooth.BluetoothAdapter
import android.content.Intent
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material3.Button
import androidx.compose.material3.Card
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.naryzach.weighin.ble.FoundDevice
import com.naryzach.weighin.ble.ScaleManager
import com.naryzach.weighin.ui.components.LocalContainer
import kotlinx.coroutines.launch

/** Setup: wake the scale by stepping on it, pick it from the list, done. */
@Composable
fun PairScreen(onBack: () -> Unit) {
    val c = LocalContainer.current
    val scope = rememberCoroutineScope()
    val found by c.scale.found.collectAsStateWithLifecycle()
    // a counter that changes when permission or Bluetooth state may have changed, to re-check below
    var recheck by remember { mutableIntStateOf(0) }
    val permissions = rememberLauncherForActivityResult(ActivityResultContracts.RequestMultiplePermissions()) { recheck++ }
    val enableBluetooth = rememberLauncherForActivityResult(ActivityResultContracts.StartActivityForResult()) { recheck++ }
    val ready = recheck >= 0 && c.scale.hasPermissions() && c.scale.isBluetoothOn()
    var showUnnamed by remember { mutableStateOf(false) }
    val shown = found.filter { showUnnamed || it.name != null }

    DisposableEffect(ready) {
        if (ready) c.scale.startDiscovery()
        onDispose { c.scale.stopDiscovery() }
    }

    Column(Modifier.fillMaxSize().padding(horizontal = 16.dp, vertical = 8.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            IconButton(onClick = onBack) { Icon(Icons.AutoMirrored.Filled.ArrowBack, "Back") }
            Text("Set up your scale", style = MaterialTheme.typography.headlineSmall, fontWeight = FontWeight.Bold)
        }
        when {
            !c.scale.hasPermissions() -> {
                Text("WeighIn needs permission to look for nearby Bluetooth devices.", style = MaterialTheme.typography.bodyLarge)
                Button(onClick = { permissions.launch(ScaleManager.requiredPermissions()) }) { Text("Allow") }
            }
            !c.scale.isBluetoothOn() -> {
                Text("Bluetooth is off.", style = MaterialTheme.typography.bodyLarge)
                Button(onClick = { enableBluetooth.launch(Intent(BluetoothAdapter.ACTION_REQUEST_ENABLE)) }) { Text("Turn on Bluetooth") }
            }
            else -> {
                Text(
                    "Step on the scale with bare feet and keep standing there. It only shows up here while it is awake. " +
                        "Close manufacturer apps (like Vitafit or Renpho) first, because a scale talks to one app/phone at a time.",
                    style = MaterialTheme.typography.bodyLarge,
                )
                LinearProgressIndicator(Modifier.fillMaxWidth())
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Text("Also show devices without a name", style = MaterialTheme.typography.bodyMedium, modifier = Modifier.weight(1f))
                    Switch(showUnnamed, { showUnnamed = it })
                }
                LazyColumn(verticalArrangement = Arrangement.spacedBy(8.dp), contentPadding = PaddingValues(bottom = 24.dp)) {
                    if (shown.isEmpty()) {
                        item { Text("Looking…", style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant) }
                    }
                    items(shown, key = { it.address }) { d ->
                        DeviceRow(d) {
                            scope.launch {
                                c.settings.update { it.copy(scaleAddress = d.address, scaleName = d.name ?: d.address) }
                                onBack()
                            }
                        }
                    }
                }
            }
        }
    }
}

@Composable
private fun DeviceRow(d: FoundDevice, onPick: () -> Unit) {
    Card(
        Modifier.fillMaxWidth().clickable(onClick = onPick),
        colors = CardDefaults.cardColors(containerColor = if (d.likely) MaterialTheme.colorScheme.primaryContainer else MaterialTheme.colorScheme.surfaceContainerLow),
    ) {
        Column(Modifier.padding(16.dp)) {
            Text(d.name ?: "Unnamed device", style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.SemiBold)
            val hint = d.brandHint?.let { "$it  ·  " }
                ?: if (d.likely) "Looks like your scale  ·  "
                else if (d.hasScaleService) "Smart scale service  ·  "
                else ""
            Text(
                hint + "${d.address}  ·  signal ${d.rssi} dBm",
                style = MaterialTheme.typography.bodySmall,
            )
        }
    }
}
