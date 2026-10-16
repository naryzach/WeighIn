package com.naryzach.weighin.ui.settings

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp

/** Also what Health Connect shows when it asks "why does WeighIn want this?". */
@Composable
fun PrivacyScreen(onBack: () -> Unit) {
    Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(horizontal = 16.dp, vertical = 8.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            IconButton(onClick = onBack) { Icon(Icons.AutoMirrored.Filled.ArrowBack, "Back") }
            Text("Privacy", style = MaterialTheme.typography.headlineSmall, fontWeight = FontWeight.Bold)
        }
        Section("What is stored", "Your weigh-ins (time, weight, the scale's impedance reading and the body composition estimated from it), your sex, birthday, height and goal. All of it is on this phone, in the app's private storage. There is no account and no server.")
        Section("Bluetooth", "WeighIn uses Bluetooth only to find and talk to your scale. The Nearby devices permission is declared as not used to work out where you are.")
        Section("Health Connect", "If you turn sharing on, WeighIn writes your weight and body fat percentage (and, only if you also choose that, lean body mass, body water mass and basal metabolic rate) to Health Connect, so apps such as Google Health can show them. WeighIn only writes; it never reads anything back from Health Connect. You can turn sharing off at any time, and deleting readings here removes them from Health Connect too.")
        Section("Backups", "Android's own backup may copy the app's data to your Google account if you have device backup on. Exporting a CSV from Settings gives you a copy you control.")
    }
}

@Composable
private fun Section(title: String, body: String) {
    Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
        Text(title, style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.SemiBold)
        Text(body, style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
    }
}
