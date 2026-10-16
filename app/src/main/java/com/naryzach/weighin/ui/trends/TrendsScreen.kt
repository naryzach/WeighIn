package com.naryzach.weighin.ui.trends

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.horizontalScroll
import androidx.compose.material3.FilterChip
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.naryzach.weighin.core.Metric
import com.naryzach.weighin.core.Series
import com.naryzach.weighin.core.Trend
import com.naryzach.weighin.core.UnitSystem
import com.naryzach.weighin.core.Units
import com.naryzach.weighin.ui.components.LocalContainer
import com.naryzach.weighin.ui.components.SectionCard
import com.naryzach.weighin.ui.components.StatTile
import com.naryzach.weighin.ui.components.TrendChart
import java.util.Locale

private const val DAY_MS = 86_400_000L

private enum class Range(val label: String, val days: Int?) {
    WEEK("1W", 7), MONTH("1M", 30), QUARTER("3M", 90), HALF("6M", 182), YEAR("1Y", 365), ALL("All", null)
}

@Composable
fun TrendsScreen() {
    val c = LocalContainer.current
    val settings by c.settingsState.collectAsStateWithLifecycle()
    val analysis by c.analysis.collectAsStateWithLifecycle()
    val s = settings ?: return
    var metric by rememberSaveable { mutableStateOf(Metric.WEIGHT) }
    var range by rememberSaveable { mutableStateOf(Range.MONTH) }

    val series = remember(analysis, metric, s.heightCm) { analysis.series(metric, s.heightCm) }
    val now = System.currentTimeMillis()
    val from = range.days?.let { now - it * DAY_MS } ?: (series.samples.firstOrNull()?.timeMs ?: (now - 30 * DAY_MS))
    val visible = series.between(from, now)

    LazyColumn(
        Modifier.fillMaxSize(),
        contentPadding = PaddingValues(start = 16.dp, end = 16.dp, top = 8.dp, bottom = 24.dp),
        verticalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        item { Text("Trends", style = MaterialTheme.typography.headlineMedium, fontWeight = FontWeight.Bold) }
        item {
            Row(Modifier.horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                Metric.entries.forEach { m ->
                    val enough = m == Metric.WEIGHT || analysis.series(m, s.heightCm).samples.size >= 2
                    FilterChip(selected = metric == m, onClick = { metric = m }, enabled = enough, label = { Text(m.label) })
                }
            }
        }
        item {
            Row(Modifier.horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                Range.entries.forEach { r -> FilterChip(selected = range == r, onClick = { range = r }, label = { Text(r.label) }) }
            }
        }
        item {
            SectionCard {
                if (visible.samples.isEmpty()) {
                    Text(
                        if (series.isEmpty) "No ${metric.label.lowercase()} readings yet." else "No readings in this range.",
                        style = MaterialTheme.typography.bodyLarge, color = MaterialTheme.colorScheme.onSurfaceVariant,
                        modifier = Modifier.padding(vertical = 48.dp).fillMaxWidth(),
                    )
                } else {
                    val display = fun(v: Double) = if (metric.isMass) Units.toDisplay(v, s.units) else v
                    val shown = visible.convert(display)
                    TrendChart(
                        samples = shown.samples, trend = shown.trend, fromMs = from, toMs = maxOf(now, from + DAY_MS),
                        goal = if (metric == Metric.WEIGHT) s.goalKg?.let(display) else null,
                        decimals = if (metric.isMass || metric == Metric.BMI) 1 else 1,
                        unit = unitLabel(metric, s.units),
                    )
                    Text(
                        "Dots are single readings; the line is the trend, which smooths out water and food.",
                        style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant,
                    )
                }
            }
        }
        if (visible.samples.isNotEmpty()) item { Summary(metric, s.units, series, visible, range.days, now, s.goalKg) }
    }
}

private fun unitLabel(metric: Metric, u: UnitSystem) = when (metric) {
    Metric.WEIGHT, Metric.LEAN -> Units.weightUnit(u)
    Metric.BODY_FAT, Metric.WATER -> "%"
    Metric.BMI -> ""
}

private fun format(metric: Metric, v: Double, u: UnitSystem) = when (metric) {
    Metric.WEIGHT, Metric.LEAN -> Units.weight(v, u)
    Metric.BODY_FAT, Metric.WATER -> String.format(Locale.US, "%.1f%%", v)
    Metric.BMI -> String.format(Locale.US, "%.1f", v)
}

private fun formatDelta(metric: Metric, v: Double, u: UnitSystem) = when (metric) {
    Metric.WEIGHT, Metric.LEAN -> Units.delta(v, u)
    Metric.BODY_FAT, Metric.WATER -> String.format(Locale.US, "%+.1f pts", v)
    Metric.BMI -> String.format(Locale.US, "%+.1f", v)
}

@Composable
private fun Summary(metric: Metric, u: UnitSystem, all: Series, visible: Series, days: Int?, now: Long, goalKg: Double?) {
    val values = visible.samples.map { it.value }
    val change = if (days != null) Trend.changeOver(all.samples, all.trend, days, now)
    else if (visible.trend.size >= 2) visible.trend.last() - visible.trend.first() else null
    val perWeek = Trend.slopePerWeek(all.samples)
    val tiles = listOf(
        "Latest" to format(metric, values.last(), u),
        "Trend" to format(metric, visible.trend.last(), u),
        "Change" to (change?.let { formatDelta(metric, it, u) } ?: "–"),
        "Average" to format(metric, values.average(), u),
        "Lowest" to format(metric, values.min(), u),
        "Highest" to format(metric, values.max(), u),
        "Pace" to (perWeek?.let { formatDelta(metric, it, u) + " / wk" } ?: "–"),
        "Readings" to "${values.size}",
    )
    SectionCard(title = "This range") {
        tiles.chunked(2).forEach { row ->
            Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                row.forEach { (label, value) -> StatTile(label, value, Modifier.weight(1f)) }
            }
        }
        if (days != null && change == null) {
            Text(
                "Not enough history yet for a ${days}-day change.",
                style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant,
            )
        }
    }
}
