package com.naryzach.weighin.ui.components

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.Card
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.SnackbarHostState
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.compositionLocalOf
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import com.naryzach.weighin.AppContainer
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.time.format.FormatStyle
import java.util.Locale

val LocalContainer = compositionLocalOf<AppContainer> { error("AppContainer not provided") }
val LocalSnackbar = compositionLocalOf<SnackbarHostState> { error("SnackbarHostState not provided") }

/** "72,5" and "72.5" both work; null for anything that is not a number. */
fun parseDecimal(text: String): Double? = text.trim().replace(',', '.').toDoubleOrNull()

private val dateFmt = DateTimeFormatter.ofLocalizedDate(FormatStyle.MEDIUM)
private val timeFmt = DateTimeFormatter.ofLocalizedTime(FormatStyle.SHORT)
private val dayFmt = DateTimeFormatter.ofPattern("EEE, MMM d", Locale.getDefault())
private val monthFmt = DateTimeFormatter.ofPattern("MMMM yyyy", Locale.getDefault())
private val shortFmt = DateTimeFormatter.ofPattern("MMM d", Locale.getDefault())
private val shortYearFmt = DateTimeFormatter.ofPattern("MMM d, yy", Locale.getDefault())

private fun zoned(ms: Long) = Instant.ofEpochMilli(ms).atZone(ZoneId.systemDefault())

fun formatDate(ms: Long): String = dateFmt.format(zoned(ms))
fun formatTime(ms: Long): String = timeFmt.format(zoned(ms))
fun formatDay(ms: Long): String = dayFmt.format(zoned(ms))
fun formatMonth(ms: Long): String = monthFmt.format(zoned(ms))
fun formatShort(ms: Long, withYear: Boolean = false): String = (if (withYear) shortYearFmt else shortFmt).format(zoned(ms))

fun localDate(ms: Long): LocalDate = zoned(ms).toLocalDate()

/** "just now", "3 h ago", "yesterday", "Oct 4". */
fun relativeTime(ms: Long, now: Long = System.currentTimeMillis()): String {
    val minutes = (now - ms) / 60_000
    return when {
        minutes < 1 -> "just now"
        minutes < 60 -> "$minutes min ago"
        localDate(ms) == localDate(now) -> "${minutes / 60} h ago"
        localDate(ms) == localDate(now).minusDays(1) -> "yesterday"
        minutes < 60 * 24 * 7 -> "${minutes / (60 * 24)} days ago"
        else -> formatShort(ms, withYear = localDate(ms).year != localDate(now).year)
    }
}

@Composable
fun SectionCard(
    modifier: Modifier = Modifier,
    title: String? = null,
    content: @Composable ColumnScope.() -> Unit,
) {
    Card(
        modifier = modifier.fillMaxWidth(),
        colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surfaceContainerLow),
        elevation = CardDefaults.cardElevation(0.dp),
    ) {
        Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
            if (title != null) Text(title, style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.SemiBold)
            content()
        }
    }
}

@Composable
fun StatTile(label: String, value: String, modifier: Modifier = Modifier, hint: String? = null) {
    Column(modifier) {
        Text(label, style = MaterialTheme.typography.labelMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
        Text(value, style = MaterialTheme.typography.titleLarge, fontWeight = FontWeight.SemiBold)
        if (hint != null) Text(hint, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
    }
}

@Composable
fun SwitchRow(title: String, subtitle: String?, checked: Boolean, onChange: (Boolean) -> Unit, enabled: Boolean = true) {
    Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
        Column(Modifier.weight(1f)) {
            Text(title, style = MaterialTheme.typography.bodyLarge)
            if (subtitle != null) Text(subtitle, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
        }
        Switch(checked = checked, onCheckedChange = onChange, enabled = enabled)
    }
}
