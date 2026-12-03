package com.example.calai.ui.theme

import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.ReadOnlyComposable
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp

/** Kotlin mirror of replica/design/tokens.json (light) and tokens.dark.json (dark), same roles as the iOS app. */
data class DsColors(
    val bg: Color,
    val surface: Color,
    val border: Color,
    val text: Color,
    val textMuted: Color,
    val accent: Color,
    val onAccent: Color,
    val danger: Color,
    val success: Color,
    val protein: Color,
    val carbs: Color,
    val fat: Color,
    val ringTrack: Color,
)

private val LightDs = DsColors(
    bg = Color(0xFFFFFFFF), surface = Color(0xFFF4F4F6), border = Color(0xFFE4E4E8),
    text = Color(0xFF121214), textMuted = Color(0xFF5F5F68), accent = Color(0xFF121214), onAccent = Color(0xFFFFFFFF),
    danger = Color(0xFFC42B2B), success = Color(0xFF1D7A4A),
    protein = Color(0xFFC2364F), carbs = Color(0xFFB45F06), fat = Color(0xFF2F6BC4), ringTrack = Color(0xFFE4E4E8),
)

private val DarkDs = DsColors(
    bg = Color(0xFF000000), surface = Color(0xFF1A1A1D), border = Color(0xFF2C2C31),
    text = Color(0xFFF5F5F7), textMuted = Color(0xFFA1A1AA), accent = Color(0xFFF5F5F7), onAccent = Color(0xFF000000),
    danger = Color(0xFFFF6B6B), success = Color(0xFF4CC38A),
    protein = Color(0xFFFF6B81), carbs = Color(0xFFF5A524), fat = Color(0xFF5B9CF5), ringTrack = Color(0xFF2C2C31),
)

private val LocalDs = staticCompositionLocalOf { LightDs }

object Ds {
    val colors: DsColors
        @Composable @ReadOnlyComposable get() = LocalDs.current
}

object Space {
    val xs = 4.dp
    val sm = 8.dp
    val md = 12.dp
    val lg = 16.dp
    val xl = 20.dp
    val xxl = 24.dp
    val xxxl = 32.dp
}

object Radius {
    val sm = 10.dp
    val md = 16.dp
    val lg = 24.dp
}

object DsText {
    val caption = TextStyle(fontSize = 12.sp, fontWeight = FontWeight.Medium)
    val footnote = TextStyle(fontSize = 13.sp, lineHeight = 18.sp)
    val body = TextStyle(fontSize = 16.sp, lineHeight = 22.sp)
    val headline = TextStyle(fontSize = 17.sp, fontWeight = FontWeight.SemiBold)
    val title = TextStyle(fontSize = 22.sp, fontWeight = FontWeight.Bold)
    val number = TextStyle(fontSize = 34.sp, fontWeight = FontWeight.Bold)
    val display = TextStyle(fontSize = 44.sp, fontWeight = FontWeight.ExtraBold)
    fun rounded(size: Int, weight: FontWeight = FontWeight.SemiBold) = TextStyle(fontSize = size.sp, fontWeight = weight)
}

@Composable
fun CalAiTheme(content: @Composable () -> Unit) {
    val dark = isSystemInDarkTheme()
    val c = if (dark) DarkDs else LightDs
    val scheme = if (dark) {
        darkColorScheme(
            primary = c.accent, onPrimary = c.onAccent, background = c.bg, onBackground = c.text,
            surface = c.bg, onSurface = c.text, surfaceVariant = c.surface, onSurfaceVariant = c.textMuted,
            surfaceContainer = c.surface, surfaceContainerHigh = c.surface, surfaceContainerLow = c.bg,
            secondaryContainer = c.surface, onSecondaryContainer = c.text,
            outline = c.border, error = c.danger,
        )
    } else {
        lightColorScheme(
            primary = c.accent, onPrimary = c.onAccent, background = c.bg, onBackground = c.text,
            surface = c.bg, onSurface = c.text, surfaceVariant = c.surface, onSurfaceVariant = c.textMuted,
            surfaceContainer = c.surface, surfaceContainerHigh = c.surface, surfaceContainerLow = c.bg,
            secondaryContainer = c.surface, onSecondaryContainer = c.text,
            outline = c.border, error = c.danger,
        )
    }
    CompositionLocalProvider(LocalDs provides c) {
        MaterialTheme(colorScheme = scheme, content = content)
    }
}
