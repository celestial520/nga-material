package com.nga.material.nga_material.ui.theme

import android.graphics.Color as AndroidColor
import androidx.activity.ComponentActivity
import androidx.activity.SystemBarStyle
import androidx.activity.enableEdgeToEdge
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.material3.ColorScheme
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalView
import com.nga.material.nga_material.data.AppSettings

enum class AppColorPreset(val label: String, val seed: Long) {
    NGA_CLASSIC("NGA 经典暖黄", 0xFF7D5700),
    M3_INDIGO("Material 3 靛蓝", 0xFF3F51B5),
    M3_TEAL("Material 3 青绿", 0xFF006A6A);

    companion object {
        fun fromIndex(index: Int): AppColorPreset = values().getOrElse(index) { NGA_CLASSIC }
    }
}

private fun buildScheme(preset: AppColorPreset, dark: Boolean): ColorScheme {
    if (preset == AppColorPreset.NGA_CLASSIC) {
        return if (dark) {
            darkColorScheme(
                primary = Color(0xFFFFD58A),
                onPrimary = Color(0xFF3F2E00),
                primaryContainer = Color(0xFF5B4300),
                onPrimaryContainer = Color(0xFFFFDEA6),
                secondary = Color(0xFFD8C3A0),
                surface = Color(0xFF1E1A12),
                onSurface = Color(0xFFECE1CC),
                surfaceVariant = Color(0xFF4E4535),
                onSurfaceVariant = Color(0xFFD2C5AE),
                surfaceContainerLowest = Color(0xFF17130C),
                surfaceContainerLow = Color(0xFF262117),
                surfaceContainer = Color(0xFF2B251A),
                surfaceContainerHigh = Color(0xFF352F22),
                surfaceContainerHighest = Color(0xFF40392B),
                outline = Color(0xFF9C907B),
                outlineVariant = Color(0xFF4E4535),
                background = Color(0xFF1E1A12),
                onBackground = Color(0xFFECE1CC),
            )
        } else {
            lightColorScheme(
                primary = Color(0xFF7D5700),
                onPrimary = Color.White,
                primaryContainer = Color(0xFFFFDEA6),
                onPrimaryContainer = Color(0xFF281900),
                secondary = Color(0xFF6E5B3E),
                onSecondary = Color.White,
                secondaryContainer = Color(0xFFF8E0BB),
                onSecondaryContainer = Color(0xFF261A04),
                tertiary = Color(0xFF4C6541),
                surface = Color(0xFFFFF8E5),
                onSurface = Color(0xFF211B10),
                surfaceVariant = Color(0xFFEBDAB0),
                onSurfaceVariant = Color(0xFF4E4535),
                surfaceContainerLowest = Color(0xFFFFFCF2),
                surfaceContainerLow = Color(0xFFFFF3D4),
                surfaceContainer = Color(0xFFFAECC8),
                surfaceContainerHigh = Color(0xFFF3E4BC),
                surfaceContainerHighest = Color(0xFFEBDAB0),
                outline = Color(0xFF807562),
                outlineVariant = Color(0xFFD2C5AE),
                background = Color(0xFFFFF8E5),
                onBackground = Color(0xFF211B10),
            )
        }
    }
    val seed = Color(preset.seed)
    return if (dark) {
        darkColorScheme(
            primary = Color(0xFFB8C3FF).takeIf { preset == AppColorPreset.M3_INDIGO }
                ?: Color(0xFF7FD8D8),
            onPrimary = Color(0xFF172260),
            primaryContainer = seed,
            onPrimaryContainer = Color.White,
            secondary = Color(0xFFC5C6D0),
            surface = Color(0xFF12131A),
            surfaceContainerLow = Color(0xFF1B1B22),
            surfaceContainer = Color(0xFF1F1F27),
            surfaceContainerHigh = Color(0xFF292A32),
            surfaceContainerHighest = Color(0xFF34343D),
        )
    } else {
        lightColorScheme(
            primary = seed,
            onPrimary = Color.White,
            primaryContainer = seed.copy(alpha = 0.18f),
            onPrimaryContainer = seed,
            secondary = seed,
            surface = Color(0xFFFBF8FF),
            surfaceContainerLow = Color(0xFFF3F1FA),
            surfaceContainer = Color(0xFFEEECF4),
            surfaceContainerHigh = Color(0xFFE8E6EF),
            surfaceContainerHighest = Color(0xFFE2E0E9),
        )
    }
}

@Composable
fun NgaTheme(settings: AppSettings, content: @Composable () -> Unit) {
    val dark = when (settings.themeMode) {
        1 -> false
        2 -> true
        else -> isSystemInDarkTheme()
    }
    val scheme = buildScheme(AppColorPreset.fromIndex(settings.colorPreset), dark)

    // 主题明暗切换时同步系统栏为透明，避免顶部状态栏黑条
    val view = LocalView.current
    val context = LocalContext.current
    DisposableEffect(dark) {
        (context as? ComponentActivity)?.enableEdgeToEdge(
            statusBarStyle = if (dark) {
                SystemBarStyle.dark(AndroidColor.TRANSPARENT)
            } else {
                SystemBarStyle.light(AndroidColor.TRANSPARENT, AndroidColor.TRANSPARENT)
            },
            navigationBarStyle = if (dark) {
                SystemBarStyle.dark(AndroidColor.TRANSPARENT)
            } else {
                SystemBarStyle.light(AndroidColor.TRANSPARENT, AndroidColor.TRANSPARENT)
            },
        )
        onDispose { }
    }

    MaterialTheme(
        colorScheme = scheme,
        content = content,
    )
}
