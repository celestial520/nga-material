import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoPageTransitionsBuilder;
import 'package:material_ui/material_ui.dart';

import 'page_transitions.dart';

enum AppColorPreset {
  ngaClassic('NGA 经典暖黄', Color(0xFF7D5700), Color(0xFFFFF8E5)),
  m3Indigo('Material 3 靛蓝', Color(0xFF3F51B5), null),
  m3Teal('Material 3 青绿', Color(0xFF006A6A), null);

  const AppColorPreset(this.label, this.seedColor, this.warmLightSurface);

  final String label;
  final Color seedColor;
  final Color? warmLightSurface;
}

class AppThemeBuilder {
  AppThemeBuilder._();

  static final Map<AppColorPreset, ThemeData> _lightCache = {};
  static final Map<AppColorPreset, ThemeData> _darkCache = {};

  static ThemeData buildLight(AppColorPreset preset) =>
      _lightCache.putIfAbsent(preset, () => _createLight(preset));

  static ThemeData buildDark(AppColorPreset preset) =>
      _darkCache.putIfAbsent(preset, () => _createDark(preset));

  static ThemeData _createLight(AppColorPreset preset) {
    var scheme = ColorScheme.fromSeed(
      seedColor: preset.seedColor,
      brightness: Brightness.light,
    );
    if (preset.warmLightSurface != null) {
      scheme = scheme.copyWith(
        surface: preset.warmLightSurface,
        surfaceContainerLowest: const Color(0xFFFFFCF2),
        surfaceContainerLow: const Color(0xFFFFF3D4),
        surfaceContainer: const Color(0xFFFAECC8),
        surfaceContainerHigh: const Color(0xFFF3E4BC),
        surfaceContainerHighest: const Color(0xFFEBDAB0),
      );
    }
    return _buildFromScheme(scheme);
  }

  static ThemeData _createDark(AppColorPreset preset) {
    final scheme = ColorScheme.fromSeed(
      seedColor: preset.seedColor,
      brightness: Brightness.dark,
    );
    return _buildFromScheme(scheme);
  }

  static ThemeData _buildFromScheme(ColorScheme scheme) {
    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor: scheme.surface,
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.android: ParallaxDepthPageTransitionsBuilder(),
          TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
          TargetPlatform.fuchsia: ParallaxDepthPageTransitionsBuilder(),
          TargetPlatform.linux: ParallaxDepthPageTransitionsBuilder(),
          TargetPlatform.windows: ParallaxDepthPageTransitionsBuilder(),
        },
      ),
      appBarTheme: AppBarTheme(
        centerTitle: false,
        scrolledUnderElevation: 2,
        backgroundColor: scheme.surface,
        foregroundColor: scheme.onSurface,
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        color: scheme.surfaceContainerLow,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
        ),
        margin: EdgeInsets.zero,
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: scheme.surfaceContainer,
        indicatorColor: scheme.secondaryContainer,
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        height: 76,
      ),
      navigationRailTheme: NavigationRailThemeData(
        backgroundColor: scheme.surfaceContainerLow,
        indicatorColor: scheme.secondaryContainer,
        selectedIconTheme: IconThemeData(color: scheme.onSecondaryContainer),
        unselectedIconTheme: IconThemeData(color: scheme.onSurfaceVariant),
        selectedLabelTextStyle: TextStyle(
          color: scheme.onSurface,
          fontWeight: FontWeight.w600,
        ),
        unselectedLabelTextStyle: TextStyle(color: scheme.onSurfaceVariant),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: scheme.surfaceContainerHigh,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: scheme.inverseSurface,
        contentTextStyle: TextStyle(color: scheme.onInverseSurface),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: scheme.surfaceContainerHighest,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: scheme.primary, width: 2),
        ),
      ),
      dividerTheme: DividerThemeData(
        color: scheme.outlineVariant.withValues(alpha: 0.6),
        thickness: 1,
      ),
      chipTheme: ChipThemeData(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
    );
  }
}
