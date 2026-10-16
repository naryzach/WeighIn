package com.naryzach.weighin.ui.theme

import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Shapes
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.unit.dp
import com.naryzach.weighin.data.ThemeMode

/** Colours outside the Material scheme: what "good" and "watch this" look like, and the trend line. */
data class ExtraColors(val good: Color, val warn: Color, val trend: Color, val dots: Color, val goal: Color)

val LocalExtraColors = staticCompositionLocalOf {
    ExtraColors(Color(0xFF2E9E5B), Color(0xFFD97706), Color(0xFF00796B), Color(0xFF7A8B99), Color(0xFFC2570C))
}

val MaterialTheme.extra: ExtraColors
    @Composable get() = LocalExtraColors.current

private val LightScheme = lightColorScheme(
    primary = Color(0xFF00796B), onPrimary = Color.White,
    primaryContainer = Color(0xFFC8EFE8), onPrimaryContainer = Color(0xFF00201C),
    secondary = Color(0xFF3F6B8F), onSecondary = Color.White,
    secondaryContainer = Color(0xFFD3E6F6), onSecondaryContainer = Color(0xFF0B2538),
    tertiary = Color(0xFFC2570C), onTertiary = Color.White,
    tertiaryContainer = Color(0xFFFFE0CC), onTertiaryContainer = Color(0xFF3A1700),
    background = Color(0xFFF4F8F7), onBackground = Color(0xFF121C1A),
    surface = Color(0xFFF4F8F7), onSurface = Color(0xFF121C1A),
    surfaceVariant = Color(0xFFDDE8E5), onSurfaceVariant = Color(0xFF45524F),
    surfaceContainerLowest = Color.White, surfaceContainerLow = Color(0xFFF9FCFB), surfaceContainer = Color(0xFFEBF2F0),
    surfaceContainerHigh = Color(0xFFE4ECEA), surfaceContainerHighest = Color(0xFFDDE6E3),
    outline = Color(0xFF86948F), outlineVariant = Color(0xFFCFDBD7),
    error = Color(0xFFBA1A1A), errorContainer = Color(0xFFFFDAD6), onErrorContainer = Color(0xFF410002),
)

private val DarkScheme = darkColorScheme(
    primary = Color(0xFF58D6C4), onPrimary = Color(0xFF00382F),
    primaryContainer = Color(0xFF005046), onPrimaryContainer = Color(0xFFC8EFE8),
    secondary = Color(0xFF9CC7EA), onSecondary = Color(0xFF0B2538),
    secondaryContainer = Color(0xFF254A68), onSecondaryContainer = Color(0xFFD3E6F6),
    tertiary = Color(0xFFFFA566), onTertiary = Color(0xFF3A1700),
    tertiaryContainer = Color(0xFF7A3500), onTertiaryContainer = Color(0xFFFFE0CC),
    background = Color(0xFF0B1211), onBackground = Color(0xFFE2EBE8),
    surface = Color(0xFF0B1211), onSurface = Color(0xFFE2EBE8),
    surfaceVariant = Color(0xFF1D2A27), onSurfaceVariant = Color(0xFFA9BAB5),
    surfaceContainerLowest = Color(0xFF070D0C), surfaceContainerLow = Color(0xFF0F1716), surfaceContainer = Color(0xFF131D1B),
    surfaceContainerHigh = Color(0xFF192523), surfaceContainerHighest = Color(0xFF20302D),
    outline = Color(0xFF6E807B), outlineVariant = Color(0xFF273733),
    error = Color(0xFFFFB4AB), errorContainer = Color(0xFF93000A), onErrorContainer = Color(0xFFFFDAD6),
)

private val LightExtra = ExtraColors(Color(0xFF2E9E5B), Color(0xFFD97706), Color(0xFF00796B), Color(0xFF7A8B99), Color(0xFFC2570C))
private val DarkExtra = ExtraColors(Color(0xFF55C987), Color(0xFFF2A33C), Color(0xFF58D6C4), Color(0xFF8DA19B), Color(0xFFFFA566))

@Composable
fun WeighInTheme(mode: ThemeMode = ThemeMode.SYSTEM, content: @Composable () -> Unit) {
    val dark = when (mode) {
        ThemeMode.SYSTEM -> isSystemInDarkTheme()
        ThemeMode.LIGHT -> false
        ThemeMode.DARK -> true
    }
    val shapes = Shapes(
        extraSmall = RoundedCornerShape(6.dp), small = RoundedCornerShape(10.dp), medium = RoundedCornerShape(14.dp),
        large = RoundedCornerShape(18.dp), extraLarge = RoundedCornerShape(24.dp),
    )
    CompositionLocalProvider(LocalExtraColors provides (if (dark) DarkExtra else LightExtra)) {
        MaterialTheme(colorScheme = if (dark) DarkScheme else LightScheme, shapes = shapes, content = content)
    }
}
