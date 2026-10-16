package com.naryzach.weighin.ui.components

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.gestures.detectDragGestures
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.text.TextMeasurer
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.drawText
import androidx.compose.ui.text.rememberTextMeasurer
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.naryzach.weighin.core.Sample
import com.naryzach.weighin.ui.theme.extra
import java.util.Locale
import kotlin.math.abs
import kotlin.math.ceil
import kotlin.math.floor
import kotlin.math.log10
import kotlin.math.max
import kotlin.math.min
import kotlin.math.pow

/**
 * Readings as dots, the smoothed trend as a line, an optional goal line. Values come in already converted to display
 * units. Touch or drag to read a point. [fromMs] to [toMs] is the visible time span (a range with no readings still
 * draws its axis).
 */
@Composable
fun TrendChart(
    samples: List<Sample>,
    trend: List<Double>,
    fromMs: Long,
    toMs: Long,
    modifier: Modifier = Modifier,
    height: Dp = 220.dp,
    goal: Double? = null,
    decimals: Int = 1,
    unit: String = "",
    compact: Boolean = false,
) {
    val measurer = rememberTextMeasurer()
    var selected by remember(samples, fromMs, toMs) { mutableIntStateOf(-1) }
    val axis = MaterialTheme.colorScheme.onSurfaceVariant
    val grid = MaterialTheme.colorScheme.outlineVariant
    val trendColor = MaterialTheme.extra.trend
    val dotColor = MaterialTheme.extra.dots
    val goalColor = MaterialTheme.extra.goal
    val tipBg = MaterialTheme.colorScheme.inverseSurface
    val tipFg = MaterialTheme.colorScheme.inverseOnSurface

    Canvas(
        modifier
            .fillMaxWidth()
            .height(height)
            .pointerInput(samples, fromMs, toMs) {
                val left = if (compact) 0f else 44.dp.toPx()
                fun pick(x: Float) {
                    if (samples.isEmpty()) return
                    val w = size.width - left - 8.dp.toPx()
                    val t = fromMs + ((x - left) / w).coerceIn(0f, 1f) * (toMs - fromMs)
                    selected = samples.indices.minByOrNull { abs(samples[it].timeMs - t) } ?: -1
                }
                detectTapGestures(onTap = { pick(it.x) })
            }
            .pointerInput(samples, fromMs, toMs) {
                val left = if (compact) 0f else 44.dp.toPx()
                detectDragGestures(onDrag = { change, _ ->
                    change.consume()
                    if (samples.isNotEmpty()) {
                        val w = size.width - left - 8.dp.toPx()
                        val t = fromMs + ((change.position.x - left) / w).coerceIn(0f, 1f) * (toMs - fromMs)
                        selected = samples.indices.minByOrNull { abs(samples[it].timeMs - t) } ?: -1
                    }
                })
            },
    ) {
        val left = if (compact) 0f else 44.dp.toPx()
        val right = 8.dp.toPx()
        val top = 10.dp.toPx()
        val bottom = if (compact) 4.dp.toPx() else 24.dp.toPx()
        val w = size.width - left - right
        val h = size.height - top - bottom
        if (w <= 0 || h <= 0) return@Canvas

        val values = samples.map { it.value } + trend + listOfNotNull(goal)
        val (lo, hi, step) = niceRange(values.minOrNull() ?: 0.0, values.maxOrNull() ?: 1.0)
        fun x(t: Long) = left + ((t - fromMs).toFloat() / max(1L, toMs - fromMs).toFloat()) * w
        fun y(v: Double) = top + (1f - ((v - lo) / (hi - lo)).toFloat()) * h

        // gridlines and value labels
        if (!compact) {
            var v = lo
            while (v <= hi + step * 1e-6) {
                val yy = y(v)
                drawLine(grid, Offset(left, yy), Offset(left + w, yy), strokeWidth = 1.dp.toPx())
                val label = measurer.measure(fmt(v, step), TextStyle(fontSize = 10.sp, color = axis))
                drawText(label, topLeft = Offset(left - label.size.width - 6.dp.toPx(), yy - label.size.height / 2f))
                v += step
            }
            xLabels(measurer, fromMs, toMs, left, w, size.height - bottom + 4.dp.toPx(), axis)
        }

        goal?.let {
            drawLine(goalColor, Offset(left, y(it)), Offset(left + w, y(it)), strokeWidth = 1.5.dp.toPx(),
                pathEffect = PathEffect.dashPathEffect(floatArrayOf(10f, 8f)))
        }

        // dots
        for (s in samples) drawCircle(dotColor.copy(alpha = 0.55f), radius = if (compact) 2.dp.toPx() else 3.dp.toPx(), center = Offset(x(s.timeMs), y(s.value)))

        // trend
        if (samples.size >= 2) {
            val path = Path()
            samples.forEachIndexed { i, s ->
                val p = Offset(x(s.timeMs), y(trend[i]))
                if (i == 0) path.moveTo(p.x, p.y) else path.lineTo(p.x, p.y)
            }
            drawPath(path, trendColor, style = Stroke(width = 2.5.dp.toPx(), cap = StrokeCap.Round, join = StrokeJoin.Round))
        }

        // selection
        val sel = selected
        if (sel in samples.indices) {
            val s = samples[sel]
            val px = x(s.timeMs)
            drawLine(axis.copy(alpha = 0.5f), Offset(px, top), Offset(px, top + h), strokeWidth = 1.dp.toPx())
            drawCircle(trendColor, 5.dp.toPx(), Offset(px, y(s.value)))
            val text = "${formatDay(s.timeMs)}  ${fmtValue(s.value, decimals)} $unit".trim() +
                "\ntrend ${fmtValue(trend[sel], decimals)} $unit".trimEnd()
            tooltip(measurer, text, px, top, tipBg, tipFg)
        }
    }
}

private fun fmtValue(v: Double, decimals: Int) = String.format(Locale.US, "%.${decimals}f", v)

private fun fmt(v: Double, step: Double): String = if (step >= 1.0 || abs(v - Math.round(v)) < 1e-9) "${Math.round(v)}" else String.format(Locale.US, "%.1f", v)

private fun DrawScope.xLabels(measurer: TextMeasurer, fromMs: Long, toMs: Long, left: Float, w: Float, y: Float, color: Color) {
    val count = if (w > 600) 5 else 4
    for (i in 0..count) {
        val t = fromMs + (toMs - fromMs) * i / count
        val spanDays = (toMs - fromMs) / 86_400_000.0
        val text = if (spanDays > 400) formatShort(t, withYear = true) else formatShort(t)
        val layout = measurer.measure(text, TextStyle(fontSize = 10.sp, color = color))
        val cx = left + w * i / count
        drawText(layout, topLeft = Offset((cx - layout.size.width / 2f).coerceIn(0f, size.width - layout.size.width), y))
    }
}

private fun DrawScope.tooltip(measurer: TextMeasurer, text: String, anchorX: Float, topY: Float, bg: Color, fg: Color) {
    val tip = measurer.measure(text, TextStyle(fontSize = 11.sp, color = fg))
    val pad = 6.dp.toPx()
    val tx = (anchorX - tip.size.width / 2f - pad).coerceIn(0f, max(0f, size.width - tip.size.width - pad * 2))
    drawRoundRect(bg, Offset(tx, topY), Size(tip.size.width + pad * 2, tip.size.height + 6.dp.toPx()), CornerRadius(7.dp.toPx()))
    drawText(tip, topLeft = Offset(tx + pad, topY + 3.dp.toPx()))
}

/** A range of round numbers that holds [min]..[max] with a bit of air, as (low, high, step) for 3-5 gridlines. */
internal fun niceRange(min: Double, max: Double): Triple<Double, Double, Double> {
    var lo = min
    var hi = max
    if (hi - lo < 1e-9) { lo -= 1.0; hi += 1.0 }
    val pad = (hi - lo) * 0.12
    lo -= pad; hi += pad
    val rough = (hi - lo) / 4
    val base = 10.0.pow(floor(log10(rough)))
    val step = listOf(1.0, 2.0, 2.5, 5.0, 10.0).map { it * base }.first { it >= rough }
    return Triple(floor(lo / step) * step, ceil(hi / step) * step, step)
}
