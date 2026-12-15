import 'package:flutter/services.dart';

/// Switchable launcher icons (N02 is default).
enum AppIconStyle {
  iconN02(
    id: 'icon_n02',
    title: 'N02 极简气泡红N',
    subtitle: '默认 · 纯白极简',
    assetPath: 'assets/images/icon_n02_preview.png',
    isDefault: true,
  ),
  icon03(
    id: 'icon_03',
    title: '03 极简红蓝掌机',
    subtitle: '极简红蓝',
    assetPath: 'assets/images/icon_03_preview.png',
    isDefault: false,
  ),
  icon67(
    id: 'icon_67',
    title: '67 游戏卡带与掌机',
    subtitle: '炭棕掌机卡带',
    assetPath: 'assets/images/icon_67_preview.png',
    isDefault: false,
  ),
  icon69(
    id: 'icon_69',
    title: '69 微缩3D游戏桌面',
    subtitle: '等距 3D 游戏桌',
    assetPath: 'assets/images/icon_69_preview.png',
    isDefault: false,
  );

  const AppIconStyle({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.assetPath,
    required this.isDefault,
  });

  final String id;
  final String title;
  final String subtitle;
  final String assetPath;
  final bool isDefault;

  static AppIconStyle fromId(String? id) {
    for (final style in AppIconStyle.values) {
      if (style.id == id) return style;
    }
    return AppIconStyle.iconN02;
  }
}

/// Bridges Flutter settings to Android `activity-alias` launcher icon switching.
class AppIconService {
  AppIconService._();

  static const MethodChannel _channel = MethodChannel(
    'com.nga.material/app_icon',
  );

  /// Queries the currently active Android launcher alias (`icon_n02` / `icon_03` / `icon_67` / `icon_69`).
  static Future<AppIconStyle> getAppIcon() async {
    try {
      final id = await _channel.invokeMethod<String>('getAppIcon');
      return AppIconStyle.fromId(id);
    } on MissingPluginException {
      return AppIconStyle.iconN02;
    }
  }

  /// Switches the active Android launcher alias without killing the app.
  static Future<bool> setAppIcon(AppIconStyle style) async {
    try {
      final ok = await _channel.invokeMethod<bool>('setAppIcon', {
        'iconId': style.id,
      });
      return ok ?? true;
    } on MissingPluginException {
      return true;
    } on PlatformException {
      return false;
    }
  }
}
