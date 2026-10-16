package com.naryzach.weighin.ui.settings

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Button
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.naryzach.weighin.ui.components.LocalContainer
import com.naryzach.weighin.ui.components.SectionCard
import kotlinx.coroutines.launch

@Composable
fun OnboardingScreen() {
    val c = LocalContainer.current
    val settings by c.settingsState.collectAsStateWithLifecycle()
    val s = settings ?: return
    val scope = rememberCoroutineScope()
    Column(
        Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(16.dp),
        verticalArrangement = Arrangement.spacedBy(16.dp),
    ) {
        Text("Welcome to WeighIn", style = MaterialTheme.typography.headlineMedium, fontWeight = FontWeight.Bold)
        Text(
            "Your Vitafit scale sends two things: your weight and how much your body resists a tiny electrical current. " +
                "WeighIn turns that into body fat, lean mass and water using published equations, which need a few facts about you. " +
                "They stay on this phone.",
            style = MaterialTheme.typography.bodyLarge, color = MaterialTheme.colorScheme.onSurfaceVariant,
        )
        SectionCard { ProfileForm(s) { f -> scope.launch { c.settings.update(f) } } }
        Button(
            onClick = { scope.launch { c.settings.update { it.copy(profileSet = true) } } },
            modifier = Modifier.fillMaxWidth(),
        ) { Text("Continue") }
    }
}
