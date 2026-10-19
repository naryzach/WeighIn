package com.naryzach.weighin.ui.trends

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.ArrowDropDown
import androidx.compose.material.icons.filled.Check
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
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

import androidx.compose.runtime.rememberCoroutineScope
import kotlinx.coroutines.launch

private const val DAY_MS = 86_400_000L

private enum class Range(val shortLabel: String, val fullLabel: String, val days: Int?) {
    WEEK("1W", "1 Week", 7),
    MONTH("1M", "1 Month", 30),
    QUARTER("3M", "3 Months", 90),
    HALF("6M", "6 Months", 182),
    YEAR("1Y", "1 Year", 365),
    ALL("All", "All Time", null),
}

@Composable
fun TrendsScreen() {
    val c = LocalContainer.current
    val settings by c.settingsState.collectAsStateWithLifecycle()
    val analysis by c.analysis.collectAsStateWithLifecycle()
    val s = settings ?: return
    val scope = rememberCoroutineScope()

    val metric = remember(s.trendsMetric) {
        runCatching { Metric.valueOf(s.trendsMetric) }.getOrDefault(Metric.WEIGHT)
    }
    val range = remember(s.trendsRange) {
        runCatching { Range.valueOf(s.trendsRange) }.getOrDefault(Range.MONTH)
    }
    var metricExpanded by remember { mutableStateOf(false) }
    var rangeExpanded by remember { mutableStateOf(false) }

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
            Row(
                Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.spacedBy(10.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                // Metric dropdown
                Box(Modifier.weight(1.2f)) {
                    Surface(
                        onClick = { metricExpanded = true },
                        shape = RoundedCornerShape(10.dp),
                        border = BorderStroke(1.dp, MaterialTheme.colorScheme.outlineVariant),
                        color = MaterialTheme.colorScheme.surfaceContainerLow,
                        modifier = Modifier.fillMaxWidth(),
                    ) {
                        Row(
                            Modifier.padding(horizontal = 12.dp, vertical = 8.dp),
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.SpaceBetween,
                        ) {
                            Column(Modifier.weight(1f, fill = false)) {
                                Text(
                                    "Metric",
                                    style = MaterialTheme.typography.labelSmall,
                                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                                )
                                Text(
                                    metric.label,
                                    style = MaterialTheme.typography.bodyMedium,
                                    fontWeight = FontWeight.SemiBold,
                                    maxLines = 1,
                                    overflow = TextOverflow.Ellipsis,
                                )
                            }
                            Icon(
                                Icons.Filled.ArrowDropDown,
                                contentDescription = "Select metric",
                                tint = MaterialTheme.colorScheme.onSurfaceVariant,
                            )
                        }
                    }
                    DropdownMenu(
                        expanded = metricExpanded,
                        onDismissRequest = { metricExpanded = false },
                        modifier = Modifier.widthIn(min = 180.dp),
                    ) {
                        Metric.entries.forEach { m ->
                            val count = analysis.series(m, s.heightCm).samples.size
                            val enough = m == Metric.WEIGHT || count >= 2
                            DropdownMenuItem(
                                text = {
                                    Column {
                                        Text(
                                            m.label,
                                            fontWeight = if (metric == m) FontWeight.Bold else FontWeight.Normal,
                                            color = if (enough) MaterialTheme.colorScheme.onSurface else MaterialTheme.colorScheme.onSurface.copy(alpha = 0.38f),
                                        )
                                        if (!enough) {
                                            Text(
                                                "Need 2+ readings",
                                                style = MaterialTheme.typography.labelSmall,
                                                color = MaterialTheme.colorScheme.error,
                                            )
                                        }
                                    }
                                },
                                trailingIcon = if (metric == m) {
                                    {
                                        Icon(
                                            Icons.Filled.Check,
                                            contentDescription = null,
                                            tint = MaterialTheme.colorScheme.primary,
                                        )
                                    }
                                } else null,
                                onClick = {
                                    metricExpanded = false
                                    scope.launch { c.settings.update { it.copy(trendsMetric = m.name) } }
                                },
                                enabled = enough,
                            )
                        }
                    }
                }

                // Range dropdown
                Box(Modifier.weight(1f)) {
                    Surface(
                        onClick = { rangeExpanded = true },
                        shape = RoundedCornerShape(10.dp),
                        border = BorderStroke(1.dp, MaterialTheme.colorScheme.outlineVariant),
                        color = MaterialTheme.colorScheme.surfaceContainerLow,
                        modifier = Modifier.fillMaxWidth(),
                    ) {
                        Row(
                            Modifier.padding(horizontal = 12.dp, vertical = 8.dp),
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.SpaceBetween,
                        ) {
                            Column(Modifier.weight(1f, fill = false)) {
                                Text(
                                    "Range",
                                    style = MaterialTheme.typography.labelSmall,
                                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                                )
                                Text(
                                    range.fullLabel,
                                    style = MaterialTheme.typography.bodyMedium,
                                    fontWeight = FontWeight.SemiBold,
                                    maxLines = 1,
                                    overflow = TextOverflow.Ellipsis,
                                )
                            }
                            Icon(
                                Icons.Filled.ArrowDropDown,
                                contentDescription = "Select range",
                                tint = MaterialTheme.colorScheme.onSurfaceVariant,
                            )
                        }
                    }
                    DropdownMenu(
                        expanded = rangeExpanded,
                        onDismissRequest = { rangeExpanded = false },
                        modifier = Modifier.widthIn(min = 160.dp),
                    ) {
                        Range.entries.forEach { r ->
                            DropdownMenuItem(
                                text = {
                                    Text(
                                        "${r.fullLabel} (${r.shortLabel})",
                                        fontWeight = if (range == r) FontWeight.Bold else FontWeight.Normal,
                                    )
                                },
                                trailingIcon = if (range == r) {
                                    {
                                        Icon(
                                            Icons.Filled.Check,
                                            contentDescription = null,
                                            tint = MaterialTheme.colorScheme.primary,
                                        )
                                    }
                                } else null,
                                onClick = {
                                    rangeExpanded = false
                                    scope.launch { c.settings.update { it.copy(trendsRange = r.name) } }
                                },
                            )
                        }
                    }
                }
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
