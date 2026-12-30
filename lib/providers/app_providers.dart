import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/app_icon_service.dart';
import '../core/nga_domains.dart';
import '../core/theme.dart';
import '../core/thread_read_mode.dart';
import '../data/core/app_database.dart';
import '../data/core/nga_dio_configurator.dart';
import '../data/models/base_url_config.dart';
import '../data/models/block.dart';
import '../data/models/forum.dart';
import '../data/models/user.dart';
import '../data/repositories/forum_repository.dart';
import '../data/repositories/message_repository.dart';
import '../data/repositories/saved_topic_store.dart';
import '../data/repositories/topic_repository.dart';
import '../data/repositories/update_repository.dart';
import '../data/hupu/hupu_models.dart';
import '../data/hupu/hupu_repository.dart';
import '../data/repositories/user_repository.dart';
import '../data/sources/federated_search_service.dart';
import '../data/sources/forum_adapters.dart';
import '../data/sources/forum_source.dart';

final appStorageProvider = Provider<AppStorage>((ref) {
  throw UnimplementedError('AppStorage must be overridden in ProviderScope');
});

class AppSettingsState {
  const AppSettingsState({
    required this.themeMode,
    required this.colorPreset,
    required this.baseUrlPreset,
    required this.userAgentPreset,
    required this.fontScale,
    required this.listFontScale,
    required this.lineHeight,
    required this.blockUsers,
    required this.blockWords,
    required this.followedUsers,
    required this.userNotes,
    this.blockedTopics = const [],
    this.downloadMirror = DownloadMirror.ghProxyEdgeOneOrg,
    this.appIconStyle = AppIconStyle.iconN02,
    this.autoCheckIn = true,
    this.autoCheckUpdate = true,
    this.lastCheckInByUid = const {},
    this.threadReadMode = ThreadReadMode.list,
    this.showFloorIpLocation = true,
  });

  final ThemeMode themeMode;
  final AppColorPreset colorPreset;
  final BaseUrlPreset baseUrlPreset;
  final UserAgentPreset userAgentPreset;
  final double fontScale;
  final double listFontScale;
  final double lineHeight;
  final List<String> blockUsers;
  final List<String> blockWords;
  final Map<String, String> followedUsers;
  final Map<String, String> userNotes;

  /// 已屏蔽的主题规则（已剔除过期项）。
  final List<BlockedTopicRule> blockedTopics;
  final DownloadMirror downloadMirror;
  final AppIconStyle appIconStyle;

  /// 启动后已登录时自动每日签到（默认开启）。
  final bool autoCheckIn;

  /// 冷启动时静默检查 GitHub 新版本（默认开启）。
  final bool autoCheckUpdate;

  /// 每个 uid 最近一次签到日期（`YYYY-MM-DD`）。
  final Map<String, String> lastCheckInByUid;

  /// 帖子默认阅读样式（列表 / 递进树，默认列表）。
  final ThreadReadMode threadReadMode;

  /// 接口返回 IP 属地时是否在楼层中直接展示（默认开启）。
  final bool showFloorIpLocation;

  AppSettingsState copyWith({
    ThemeMode? themeMode,
    AppColorPreset? colorPreset,
    BaseUrlPreset? baseUrlPreset,
    UserAgentPreset? userAgentPreset,
    double? fontScale,
    double? listFontScale,
    double? lineHeight,
    List<String>? blockUsers,
    List<String>? blockWords,
    Map<String, String>? followedUsers,
    Map<String, String>? userNotes,
    List<BlockedTopicRule>? blockedTopics,
    DownloadMirror? downloadMirror,
    AppIconStyle? appIconStyle,
    bool? autoCheckIn,
    bool? autoCheckUpdate,
    Map<String, String>? lastCheckInByUid,
    ThreadReadMode? threadReadMode,
    bool? showFloorIpLocation,
  }) => AppSettingsState(
        themeMode: themeMode ?? this.themeMode,
        colorPreset: colorPreset ?? this.colorPreset,
        baseUrlPreset: baseUrlPreset ?? this.baseUrlPreset,
        userAgentPreset: userAgentPreset ?? this.userAgentPreset,
        fontScale: fontScale ?? this.fontScale,
        listFontScale: listFontScale ?? this.listFontScale,
        lineHeight: lineHeight ?? this.lineHeight,
        blockUsers: blockUsers ?? this.blockUsers,
        blockWords: blockWords ?? this.blockWords,
        followedUsers: followedUsers ?? this.followedUsers,
        userNotes: userNotes ?? this.userNotes,
        blockedTopics: blockedTopics ?? this.blockedTopics,
        downloadMirror: downloadMirror ?? this.downloadMirror,
        appIconStyle: appIconStyle ?? this.appIconStyle,
        autoCheckIn: autoCheckIn ?? this.autoCheckIn,
        autoCheckUpdate: autoCheckUpdate ?? this.autoCheckUpdate,
        lastCheckInByUid: lastCheckInByUid ?? this.lastCheckInByUid,
        threadReadMode: threadReadMode ?? this.threadReadMode,
        showFloorIpLocation: showFloorIpLocation ?? this.showFloorIpLocation,
      );
}

class AppSettingsNotifier extends Notifier<AppSettingsState> {
  static const _kThemeMode = 'settings_theme_mode';
  static const _kColorPreset = 'settings_color_preset';
  static const _kBaseUrl = 'settings_base_url';
  static const _kUserAgent = 'settings_user_agent';
  static const _kFontScale = 'settings_font_scale';
  static const _kListFontScale = 'settings_list_font_scale';
  static const _kLineHeight = 'settings_line_height';
  static const _kBlockUsers = 'settings_block_users';
  static const _kBlockWords = 'settings_block_words';
  static const _kFollowedUsers = 'settings_followed_users';
  static const _kUserNotes = 'settings_user_notes';
  static const _kDownloadMirror = 'settings_download_mirror';
  static const _kAppIconStyle = 'settings_app_icon_style';
  static const _kBlockedTopics = 'settings_blocked_topics';
  static const _kAutoCheckIn = 'settings_auto_check_in';
  static const _kAutoCheckUpdate = 'settings_auto_check_update';
  static const _kLastCheckInByUid = 'settings_last_check_in_by_uid';
  static const _kThreadReadMode = 'settings_thread_read_mode';
  static const _kShowFloorIpLocation = 'settings_show_floor_ip_location';

  /// 与 settings_page.dart 的 Slider 完全一致的缩放上下限。
  static const double minFontScale = 0.85;
  static const double maxFontScale = 1.45;
  static const double minListFontScale = 0.85;
  static const double maxListFontScale = 1.45;
  static const double minLineHeight = 1.2;
  static const double maxLineHeight = 1.9;

  static Map<String, String> _decodeStringMap(String? raw) {
    if (raw == null || raw.isEmpty) return const {};
    try {
      final decoded = json.decode(raw);
      if (decoded is Map) {
        return {
          for (final e in decoded.entries) '${e.key}': '${e.value}',
        };
      }
    } catch (_) {}
    return const {};
  }

  @override
  AppSettingsState build() {
    final prefs = ref.watch(appStorageProvider).prefs;
    final themeIdx = prefs.getInt(_kThemeMode) ?? ThemeMode.system.index;
    final presetIdx = prefs.getInt(_kColorPreset) ?? 0;
    return AppSettingsState(
      themeMode: ThemeMode.values[themeIdx.clamp(0, ThemeMode.values.length - 1)],
      colorPreset: AppColorPreset
          .values[presetIdx.clamp(0, AppColorPreset.values.length - 1)],
      baseUrlPreset: BaseUrlPreset.fromKey(prefs.getString(_kBaseUrl)),
      userAgentPreset: UserAgentPreset.fromKey(prefs.getString(_kUserAgent)),
      fontScale: (prefs.getDouble(_kFontScale) ?? 1.0).clamp(
        minFontScale,
        maxFontScale,
      ).toDouble(),
      listFontScale: (prefs.getDouble(_kListFontScale) ?? 1.0).clamp(
        minListFontScale,
        maxListFontScale,
      ).toDouble(),
      lineHeight: (prefs.getDouble(_kLineHeight) ?? 1.5).clamp(
        minLineHeight,
        maxLineHeight,
      ).toDouble(),
      blockUsers: prefs.getStringList(_kBlockUsers) ?? const [],
      blockWords: prefs.getStringList(_kBlockWords) ?? const [],
      followedUsers: _decodeStringMap(prefs.getString(_kFollowedUsers)),
      userNotes: _decodeStringMap(prefs.getString(_kUserNotes)),
      blockedTopics: decodeBlockedTopicRules(prefs.getString(_kBlockedTopics)),
      downloadMirror: DownloadMirror.fromName(prefs.getString(_kDownloadMirror)),
      appIconStyle: AppIconStyle.fromId(prefs.getString(_kAppIconStyle)),
      autoCheckIn: prefs.getBool(_kAutoCheckIn) ?? true,
      autoCheckUpdate: prefs.getBool(_kAutoCheckUpdate) ?? true,
      lastCheckInByUid: _decodeStringMap(prefs.getString(_kLastCheckInByUid)),
      threadReadMode: ThreadReadMode.fromKey(
        prefs.getString(_kThreadReadMode),
      ),
      showFloorIpLocation: prefs.getBool(_kShowFloorIpLocation) ?? true,
    );
  }

  Future<void> setAutoCheckIn(bool value) async {
    state = state.copyWith(autoCheckIn: value);
    await ref.read(appStorageProvider).prefs.setBool(_kAutoCheckIn, value);
  }

  Future<void> setAutoCheckUpdate(bool value) async {
    state = state.copyWith(autoCheckUpdate: value);
    await ref.read(appStorageProvider).prefs.setBool(_kAutoCheckUpdate, value);
  }

  Future<void> setThreadReadMode(ThreadReadMode mode) async {
    state = state.copyWith(threadReadMode: mode);
    await ref
        .read(appStorageProvider)
        .prefs
        .setString(_kThreadReadMode, mode.key);
  }

  Future<void> setShowFloorIpLocation(bool value) async {
    state = state.copyWith(showFloorIpLocation: value);
    await ref
        .read(appStorageProvider)
        .prefs
        .setBool(_kShowFloorIpLocation, value);
  }

  /// 记录某个 uid 的签到日期，仅当该 uid 当天尚未签到时写入。
  Future<bool> markCheckInIfNeeded(String uid, String today) async {
    if (uid.isEmpty || state.lastCheckInByUid[uid] == today) return false;
    final next = Map<String, String>.from(state.lastCheckInByUid);
    next[uid] = today;
    state = state.copyWith(lastCheckInByUid: next);
    await ref
        .read(appStorageProvider)
        .prefs
        .setString(_kLastCheckInByUid, json.encode(next));
    return true;
  }

  Future<void> setThemeMode(ThemeMode mode) async {
    state = state.copyWith(themeMode: mode);
    await ref.read(appStorageProvider).prefs.setInt(_kThemeMode, mode.index);
  }

  Future<void> setColorPreset(AppColorPreset preset) async {
    state = state.copyWith(colorPreset: preset);
    await ref
        .read(appStorageProvider)
        .prefs
        .setInt(_kColorPreset, preset.index);
  }

  Future<void> setBaseUrlPreset(BaseUrlPreset preset) async {
    state = state.copyWith(baseUrlPreset: preset);
    await ref.read(appStorageProvider).prefs.setString(_kBaseUrl, preset.key);
  }

  Future<void> setUserAgentPreset(UserAgentPreset preset) async {
    state = state.copyWith(userAgentPreset: preset);
    await ref
        .read(appStorageProvider)
        .prefs
        .setString(_kUserAgent, preset.key);
  }

  Future<void> setFontScale(double value) async {
    final clamped = value.clamp(minFontScale, maxFontScale);
    state = state.copyWith(fontScale: clamped);
    await ref.read(appStorageProvider).prefs.setDouble(_kFontScale, clamped);
  }

  Future<void> setListFontScale(double value) async {
    final clamped = value.clamp(minListFontScale, maxListFontScale);
    state = state.copyWith(listFontScale: clamped);
    await ref
        .read(appStorageProvider)
        .prefs
        .setDouble(_kListFontScale, clamped);
  }

  Future<void> setLineHeight(double value) async {
    final clamped = value.clamp(minLineHeight, maxLineHeight);
    state = state.copyWith(lineHeight: clamped);
    await ref.read(appStorageProvider).prefs.setDouble(_kLineHeight, clamped);
  }

  Future<void> addBlockUser(String user) async {
    final trimmed = user.trim();
    if (trimmed.isEmpty || state.blockUsers.contains(trimmed)) return;
    final next = [...state.blockUsers, trimmed];
    state = state.copyWith(blockUsers: next);
    await ref.read(appStorageProvider).prefs.setStringList(_kBlockUsers, next);
  }

  Future<void> removeBlockUser(String user) async {
    final next = state.blockUsers.where((e) => e != user).toList();
    state = state.copyWith(blockUsers: next);
    await ref.read(appStorageProvider).prefs.setStringList(_kBlockUsers, next);
  }

  Future<void> addBlockWord(String word) async {
    final trimmed = word.trim();
    if (trimmed.isEmpty || state.blockWords.contains(trimmed)) return;
    final next = [...state.blockWords, trimmed];
    state = state.copyWith(blockWords: next);
    await ref.read(appStorageProvider).prefs.setStringList(_kBlockWords, next);
  }

  Future<void> removeBlockWord(String word) async {
    final next = state.blockWords.where((e) => e != word).toList();
    state = state.copyWith(blockWords: next);
    await ref.read(appStorageProvider).prefs.setStringList(_kBlockWords, next);
  }

  Future<void> replaceBlockLists({
    required List<String> users,
    required List<String> words,
  }) async {
    state = state.copyWith(blockUsers: users, blockWords: words);
    final prefs = ref.read(appStorageProvider).prefs;
    await prefs.setStringList(_kBlockUsers, users);
    await prefs.setStringList(_kBlockWords, words);
  }

  Future<void> toggleFollowUser(String uid, String username) async {
    final key = uid.trim();
    if (key.isEmpty) return;
    final next = Map<String, String>.from(state.followedUsers);
    if (next.containsKey(key)) {
      next.remove(key);
    } else {
      next[key] = username;
    }
    state = state.copyWith(followedUsers: next);
    await ref
        .read(appStorageProvider)
        .prefs
        .setString(_kFollowedUsers, json.encode(next));
  }

  Future<void> setUserNote(String uid, String note) async {
    final key = uid.trim();
    if (key.isEmpty) return;
    final trimmed = note.trim();
    final next = Map<String, String>.from(state.userNotes);
    if (trimmed.isEmpty) {
      next.remove(key);
    } else {
      next[key] = trimmed;
    }
    state = state.copyWith(userNotes: next);
    await ref
        .read(appStorageProvider)
        .prefs
        .setString(_kUserNotes, json.encode(next));
  }

  Future<void> addBlockedTopic(BlockedTopicRule rule) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    final next = <BlockedTopicRule>[];
    for (final r in state.blockedTopics) {
      if (!r.isActiveAt(now)) continue;
      if (r.tid != rule.tid) {
        next.add(r);
        continue;
      }
      if (rule.source == null) {
        // 通用规则覆盖同 tid 旧规则
        continue;
      }
      if (r.source == rule.source) {
        // 同站规则直接被新规则替换
        continue;
      }
      if (r.source == null) {
        // 写时拆分：保留旧版通用规则对另一站点的屏蔽效果，避免误删另一侧
        final otherSource = rule.source == ForumSource.nga
            ? ForumSource.hupu
            : ForumSource.nga;
        next.add(r.copyWith(source: otherSource));
        continue;
      }
      next.add(r);
    }
    next.add(rule);
    state = state.copyWith(blockedTopics: next);
    await _persistBlockedTopics(next);
  }

  Future<void> removeBlockedTopic(int tid, {ForumSource? source}) async {
    final next = <BlockedTopicRule>[];
    for (final r in state.blockedTopics) {
      if (r.tid != tid) {
        next.add(r);
        continue;
      }
      if (source == null) {
        // 未指定站点：移除全部同 tid 规则
        continue;
      }
      if (r.source == source) {
        continue;
      }
      if (r.source == null) {
        // 写时拆分：在单站解除旧版通用规则时，为另一站点保留屏蔽
        final otherSource = source == ForumSource.nga
            ? ForumSource.hupu
            : ForumSource.nga;
        next.add(r.copyWith(source: otherSource));
        continue;
      }
      next.add(r);
    }
    state = state.copyWith(blockedTopics: next);
    await _persistBlockedTopics(next);
  }

  /// 清掉所有已过期规则（进入屏蔽管理页时调用）。
  Future<void> pruneExpiredBlockedTopics() async {
    final now = DateTime.now().millisecondsSinceEpoch;
    final next = state.blockedTopics.where((r) => r.isActiveAt(now)).toList();
    if (next.length == state.blockedTopics.length) return;
    state = state.copyWith(blockedTopics: next);
    await _persistBlockedTopics(next);
  }

  Future<void> _persistBlockedTopics(List<BlockedTopicRule> rules) async {
    await ref.read(appStorageProvider).prefs.setString(
          _kBlockedTopics,
          json.encode([for (final r in rules) r.toJson()]),
        );
  }

  /// Persist the user's preferred APK download mirror route.
  Future<void> setDownloadMirror(DownloadMirror mirror) async {
    state = state.copyWith(downloadMirror: mirror);
    await ref
        .read(appStorageProvider)
        .prefs
        .setString(_kDownloadMirror, mirror.name);
  }

  /// Switch launcher icon via Android activity-alias and persist preference.
  Future<bool> setAppIconStyle(AppIconStyle style) async {
    final ok = await AppIconService.setAppIcon(style);
    if (!ok) return false;
    state = state.copyWith(appIconStyle: style);
    await ref
        .read(appStorageProvider)
        .prefs
        .setString(_kAppIconStyle, style.id);
    return true;
  }

  /// 导出所有非敏感配置。**绝不**导出 lastCheckInByUid 或任何账号信息。
  Future<void> importLastCheckInByUid(Map<String, String> map) async {
    if (map.isEmpty) return;
    final merged = {...state.lastCheckInByUid, ...map};
    state = state.copyWith(lastCheckInByUid: merged);
    await ref
        .read(appStorageProvider)
        .prefs
        .setString(_kLastCheckInByUid, json.encode(merged));
  }

  Map<String, dynamic> exportSettingsMap() {
    return {
      'themeMode': state.themeMode.index,
      'colorPreset': state.colorPreset.index,
      'baseUrlPreset': state.baseUrlPreset.key,
      'userAgentPreset': state.userAgentPreset.key,
      'fontScale': state.fontScale,
      'listFontScale': state.listFontScale,
      'lineHeight': state.lineHeight,
      'downloadMirror': state.downloadMirror.name,
      'appIconStyle': state.appIconStyle.id,
      'autoCheckIn': state.autoCheckIn,
      'autoCheckUpdate': state.autoCheckUpdate,
      'threadReadMode': state.threadReadMode.key,
      'showFloorIpLocation': state.showFloorIpLocation,
      'blockUsers': List<String>.of(state.blockUsers),
      'blockWords': List<String>.of(state.blockWords),
      'followedUsers': Map<String, String>.of(state.followedUsers),
      'userNotes': Map<String, String>.of(state.userNotes),
      'blockedTopics': state.blockedTopics.map((r) => r.toJson()).toList(),
    };
  }

  /// 从备份配置恢复设置：字段缺失或类型不对时保留当前值，绝不抛异常。
  Future<void> importSettingsMap(Map<String, dynamic> map) async {
    final prefs = ref.read(appStorageProvider).prefs;

    var themeMode = state.themeMode;
    final themeModeRaw = map['themeMode'];
    if (themeModeRaw is int) {
      themeMode =
          ThemeMode.values[themeModeRaw.clamp(0, ThemeMode.values.length - 1)];
      await prefs.setInt(_kThemeMode, themeMode.index);
    }

    var colorPreset = state.colorPreset;
    final colorPresetRaw = map['colorPreset'];
    if (colorPresetRaw is int) {
      colorPreset = AppColorPreset
          .values[colorPresetRaw.clamp(0, AppColorPreset.values.length - 1)];
      await prefs.setInt(_kColorPreset, colorPreset.index);
    }

    var baseUrlPreset = state.baseUrlPreset;
    final baseUrlRaw = map['baseUrlPreset'];
    if (baseUrlRaw is String) {
      baseUrlPreset = BaseUrlPreset.fromKey(baseUrlRaw);
      await prefs.setString(_kBaseUrl, baseUrlPreset.key);
    }

    var userAgentPreset = state.userAgentPreset;
    final userAgentRaw = map['userAgentPreset'];
    if (userAgentRaw is String) {
      userAgentPreset = UserAgentPreset.fromKey(userAgentRaw);
      await prefs.setString(_kUserAgent, userAgentPreset.key);
    }

    var fontScale = state.fontScale;
    final fontScaleRaw = map['fontScale'];
    if (fontScaleRaw is num) {
      fontScale = fontScaleRaw.toDouble().clamp(minFontScale, maxFontScale);
      await prefs.setDouble(_kFontScale, fontScale);
    }

    var listFontScale = state.listFontScale;
    final listFontScaleRaw = map['listFontScale'];
    if (listFontScaleRaw is num) {
      listFontScale = listFontScaleRaw
          .toDouble()
          .clamp(minListFontScale, maxListFontScale);
      await prefs.setDouble(_kListFontScale, listFontScale);
    }

    var lineHeight = state.lineHeight;
    final lineHeightRaw = map['lineHeight'];
    if (lineHeightRaw is num) {
      lineHeight = lineHeightRaw.toDouble().clamp(minLineHeight, maxLineHeight);
      await prefs.setDouble(_kLineHeight, lineHeight);
    }

    var downloadMirror = state.downloadMirror;
    final downloadMirrorRaw = map['downloadMirror'];
    if (downloadMirrorRaw is String) {
      downloadMirror = DownloadMirror.fromName(downloadMirrorRaw);
      await prefs.setString(_kDownloadMirror, downloadMirror.name);
    }

    var appIconStyle = state.appIconStyle;
    final appIconStyleRaw = map['appIconStyle'];
    if (appIconStyleRaw is String) {
      appIconStyle = AppIconStyle.fromId(appIconStyleRaw);
      await prefs.setString(_kAppIconStyle, appIconStyle.id);
      if (appIconStyle != state.appIconStyle) {
        try {
          await AppIconService.setAppIcon(appIconStyle);
        } catch (_) {
          // 单测环境无原生通道时静默跳过
        }
      }
    }

    var autoCheckIn = state.autoCheckIn;
    final autoCheckInRaw = map['autoCheckIn'];
    if (autoCheckInRaw is bool) {
      autoCheckIn = autoCheckInRaw;
      await prefs.setBool(_kAutoCheckIn, autoCheckIn);
    }

    var autoCheckUpdate = state.autoCheckUpdate;
    final autoCheckUpdateRaw = map['autoCheckUpdate'];
    if (autoCheckUpdateRaw is bool) {
      autoCheckUpdate = autoCheckUpdateRaw;
      await prefs.setBool(_kAutoCheckUpdate, autoCheckUpdate);
    }

    var threadReadMode = state.threadReadMode;
    final threadReadModeRaw = map['threadReadMode'];
    if (threadReadModeRaw is String) {
      threadReadMode = ThreadReadMode.fromKey(threadReadModeRaw);
      await prefs.setString(_kThreadReadMode, threadReadMode.key);
    }

    var showFloorIpLocation = state.showFloorIpLocation;
    final showFloorIpLocationRaw = map['showFloorIpLocation'];
    if (showFloorIpLocationRaw is bool) {
      showFloorIpLocation = showFloorIpLocationRaw;
      await prefs.setBool(_kShowFloorIpLocation, showFloorIpLocation);
    }

    List<String> readStringList(Object? raw) {
      if (raw is! List) return const <String>[];
      final result = <String>[];
      final seen = <String>{};
      for (final item in raw) {
        if (item is! String) continue;
        final trimmed = item.trim();
        if (trimmed.isEmpty || seen.contains(trimmed)) continue;
        seen.add(trimmed);
        result.add(trimmed);
      }
      return result;
    }

    Map<String, String> readStringMap(Object? raw) {
      if (raw is! Map) return const <String, String>{};
      final result = <String, String>{};
      for (final entry in raw.entries) {
        final key = entry.key?.toString().trim() ?? '';
        if (key.isEmpty) continue;
        result[key] = entry.value?.toString() ?? '';
      }
      return result;
    }

    var blockUsers = state.blockUsers;
    if (map['blockUsers'] is List) {
      blockUsers = readStringList(map['blockUsers']);
      await prefs.setStringList(_kBlockUsers, blockUsers);
    }

    var blockWords = state.blockWords;
    if (map['blockWords'] is List) {
      blockWords = readStringList(map['blockWords']);
      await prefs.setStringList(_kBlockWords, blockWords);
    }

    var followedUsers = state.followedUsers;
    if (map['followedUsers'] is Map) {
      followedUsers = readStringMap(map['followedUsers']);
      await prefs.setString(_kFollowedUsers, json.encode(followedUsers));
    }

    var userNotes = state.userNotes;
    if (map['userNotes'] is Map) {
      userNotes = readStringMap(map['userNotes']);
      await prefs.setString(_kUserNotes, json.encode(userNotes));
    }

    var blockedTopics = state.blockedTopics;
    final blockedTopicsRaw = map['blockedTopics'];
    if (blockedTopicsRaw is List) {
      blockedTopics = decodeBlockedTopicRules(json.encode(blockedTopicsRaw));
      await prefs.setString(
        _kBlockedTopics,
        json.encode([for (final r in blockedTopics) r.toJson()]),
      );
    }

    state = state.copyWith(
      themeMode: themeMode,
      colorPreset: colorPreset,
      baseUrlPreset: baseUrlPreset,
      userAgentPreset: userAgentPreset,
      fontScale: fontScale,
      listFontScale: listFontScale,
      lineHeight: lineHeight,
      downloadMirror: downloadMirror,
      appIconStyle: appIconStyle,
      autoCheckIn: autoCheckIn,
      autoCheckUpdate: autoCheckUpdate,
      threadReadMode: threadReadMode,
      showFloorIpLocation: showFloorIpLocation,
      blockUsers: blockUsers,
      blockWords: blockWords,
      followedUsers: followedUsers,
      userNotes: userNotes,
      blockedTopics: blockedTopics,
    );
  }
}

final settingsProvider =
    NotifierProvider<AppSettingsNotifier, AppSettingsState>(
      AppSettingsNotifier.new,
    );

/// 生效中的 NGA 主题屏蔽规则，按 tid 索引。
final blockedTopicRulesProvider = Provider<Map<int, BlockedTopicRule>>((ref) {
  final rules = ref.watch(settingsProvider.select((s) => s.blockedTopics));
  final now = DateTime.now().millisecondsSinceEpoch;
  return {
    for (final rule in rules)
      if (rule.isActiveAt(now) && rule.matchesSource(ForumSource.nga))
        rule.tid: rule,
  };
});

/// 生效中的虎扑主题屏蔽规则，按数字 tid 索引。
final hupuBlockedTopicRulesProvider = Provider<Map<int, BlockedTopicRule>>((
  ref,
) {
  final rules = ref.watch(settingsProvider.select((s) => s.blockedTopics));
  final now = DateTime.now().millisecondsSinceEpoch;
  return {
    for (final rule in rules)
      if (rule.isActiveAt(now) && rule.matchesSource(ForumSource.hupu))
        rule.tid: rule,
  };
});

final savedTopicStoreProvider = Provider<SavedTopicStore>((ref) {
  return SavedTopicStore(ref.watch(appStorageProvider).database);
});

final blockMatcherProvider = Provider<BlockMatcher>((ref) {
  final (blockUsers, blockWords) = ref.watch(
    settingsProvider.select((s) => (s.blockUsers, s.blockWords)),
  );
  return BlockMatcher(users: blockUsers, words: blockWords);
});

final dioProvider = Provider<Dio>((ref) {
  final storage = ref.watch(appStorageProvider);
  final (baseUrlPreset, userAgentPreset) = ref.watch(
    settingsProvider.select((s) => (s.baseUrlPreset, s.userAgentPreset)),
  );
  final userRepoForCookie = UserRepository(storage.database, Dio());
  final dio = Dio(
    BaseOptions(
      baseUrl: baseUrlPreset.url,
      headers: {'User-Agent': userAgentPreset.userAgent},
    ),
  );
  NgaDioConfigurator(userRepoForCookie.getDefaultUser).configure(dio);
  return dio;
});

final userRepositoryProvider = Provider<UserRepository>((ref) {
  return UserRepository(
    ref.watch(appStorageProvider).database,
    ref.watch(dioProvider),
  );
});

final forumRepositoryProvider = Provider<ForumRepository>((ref) {
  final userRepo = ref.watch(userRepositoryProvider);
  return ForumRepository(
    ref.watch(appStorageProvider).database,
    ref.watch(dioProvider),
    userRepo.getDefaultUser,
  );
});

final topicRepositoryProvider = Provider<TopicRepository>((ref) {
  return TopicRepository(
    ref.watch(appStorageProvider).database,
    ref.watch(dioProvider),
    ref.watch(userRepositoryProvider).getDefaultUser,
  );
});

final messageRepositoryProvider = Provider<MessageRepository>((ref) {
  return MessageRepository(
    ref.watch(dioProvider),
    loadDefaultUser: ref.watch(userRepositoryProvider).getDefaultUser,
  );
});

/// 未读通知数（小铃铛角标）。登录后进入首页刷新一次，通知页也可刷新。
class NotificationUnreadNotifier extends Notifier<int> {
  @override
  int build() => 0;

  void set(int value) => state = value < 0 ? 0 : value;
}

final notificationUnreadProvider =
    NotifierProvider<NotificationUnreadNotifier, int>(
  NotificationUnreadNotifier.new,
);

class AccountState {
  const AccountState({this.activeUser, this.accounts = const []});

  final CacheUser? activeUser;
  final List<CacheUser> accounts;
}

class AccountNotifier extends AsyncNotifier<AccountState> {
  @override
  Future<AccountState> build() async {
    final repo = ref.watch(userRepositoryProvider);
    final accounts = await repo.getAllLoginUsers();
    final active = await repo.getDefaultUser();
    return AccountState(activeUser: active, accounts: accounts);
  }

  Future<void> refresh() async {
    state = const AsyncValue.loading();
    state = await AsyncValue.guard(() async {
      final repo = ref.read(userRepositoryProvider);
      return AccountState(
        activeUser: await repo.getDefaultUser(),
        accounts: await repo.getAllLoginUsers(),
      );
    });
  }

  Future<void> saveCookies(String cookies) async {
    final repo = ref.read(userRepositoryProvider);
    await repo.saveLoginCookies(cookies);
    ref.read(topicRepositoryProvider).clearTopicDetailCache();
    await refresh();
    ref.invalidate(favouriteForumsProvider);
  }

  Future<void> saveLogin(String uid, String cid, String username) async {
    final repo = ref.read(userRepositoryProvider);
    await repo.saveLogin(uid, cid, username);
    ref.read(topicRepositoryProvider).clearTopicDetailCache();
    await refresh();
    ref.invalidate(favouriteForumsProvider);
  }

  Future<void> switchAccount(CacheUser user) async {
    await ref.read(userRepositoryProvider).setDefault(user);
    ref.read(topicRepositoryProvider).clearTopicDetailCache();
    await refresh();
    ref.invalidate(favouriteForumsProvider);
  }

  Future<void> deleteAccount(CacheUser user) async {
    await ref.read(userRepositoryProvider).deleteCacheUser(user);
    ref.read(topicRepositoryProvider).clearTopicDetailCache();
    await refresh();
    ref.invalidate(favouriteForumsProvider);
  }

  Future<void> logoutAll() async {
    await ref.read(userRepositoryProvider).quitAllLoginUsers();
    ref.read(topicRepositoryProvider).clearTopicDetailCache();
    await refresh();
    ref.invalidate(favouriteForumsProvider);
  }
}

final accountProvider =
    AsyncNotifierProvider<AccountNotifier, AccountState>(AccountNotifier.new);

final activeUserAvatarProvider = FutureProvider<String?>((ref) async {
  final active = ref.watch(accountProvider).value?.activeUser;
  if (active == null) return null;
  final prefs = ref.watch(appStorageProvider).prefs;
  final cacheKey = 'user_avatar_${active.uid}';
  try {
    final info = await ref.read(userRepositoryProvider).getUserInfoByUid(
      active.uid,
    );
    final raw = info.avatar?.trim() ?? '';
    if (raw.isNotEmpty) {
      final normalized = normalizeNgaImageUrl(raw);
      await prefs.setString(cacheKey, normalized);
      return normalized;
    }
  } catch (_) {}
  final cached = prefs.getString(cacheKey);
  return (cached != null && cached.isNotEmpty) ? cached : null;
});

final forumCategoriesProvider = FutureProvider<List<ForumCategory>>((ref) async {
  final repo = ref.watch(forumRepositoryProvider);
  final cached = await repo.getCachedForumCategoriesEntry();
  if (cached != null && cached.categories.isNotEmpty) {
    final updatedAt = cached.updatedAt;
    final isStale = updatedAt == null ||
        DateTime.now().difference(updatedAt) > ForumRepository.categoryCacheTtl;
    if (isStale) {
      var disposed = false;
      ref.onDispose(() => disposed = true);
      unawaited(
        repo
            .fetchForumCategories()
            .then((_) {
              if (!disposed) {
                ref.invalidateSelf();
              }
            })
            .catchError((_) {}),
      );
    }
    return cached.categories;
  }
  return repo.fetchForumCategories();
});

class FavouriteForumsNotifier extends AsyncNotifier<List<Forum>> {
  @override
  Future<List<Forum>> build() async {
    final repo = ref.watch(forumRepositoryProvider);
    return repo.getFavouriteList();
  }

  Future<void> toggle(Forum forum) async {
    final repo = ref.read(forumRepositoryProvider);
    final current = state.value ?? const <Forum>[];
    final exists = current.any((f) => f.identity == forum.identity);
    if (exists) {
      await repo.deleteFavourite(forum);
    } else {
      await repo.saveFavourite(forum);
    }
    state = AsyncValue.data(await repo.getFavouriteList());
  }

  /// Persist reordered favourite boards immediately without reload flicker.
  Future<void> reorder(List<Forum> ordered) async {
    final snapshot = List<Forum>.unmodifiable(ordered);
    state = AsyncValue.data(snapshot);
    await ref.read(forumRepositoryProvider).saveFavouriteOrder(snapshot);
  }

  Future<void> syncRemote() async {
    final repo = ref.read(forumRepositoryProvider);
    state = const AsyncValue.loading();
    state = await AsyncValue.guard(repo.syncFavouriteList);
  }
}

final favouriteForumsProvider =
    AsyncNotifierProvider<FavouriteForumsNotifier, List<Forum>>(
      FavouriteForumsNotifier.new,
    );

final historyTopicIdsProvider = FutureProvider<Set<int>>((ref) async {
  return ref.watch(topicRepositoryProvider).getHistoryTopicIds();
});

final savedTopicIdsProvider = FutureProvider<Set<int>>((ref) async {
  final records = await ref.watch(savedTopicStoreProvider).list();
  return {for (final r in records) r.tid};
});

/// 会话级用户 IP 属地缓存（手动点击查询或访问用户主页后写入，避免重复触发 NGA ucp 限流）。
class UserIpLocationCacheNotifier extends Notifier<Map<String, String>> {
  @override
  Map<String, String> build() => const {};

  void remember(String uid, String? ipLoc) {
    final key = uid.trim();
    final value = ipLoc?.trim() ?? '';
    if (key.isEmpty || value.isEmpty || state[key] == value) return;
    state = {...state, key: value};
  }

  Future<String?> lookup(String uid) async {
    final key = uid.trim();
    if (key.isEmpty) return null;
    final existing = state[key];
    if (existing != null && existing.isNotEmpty) return existing;
    final info = await ref.read(userRepositoryProvider).getUserInfoByUid(key);
    final loc = info.ipLoc?.trim();
    if (loc != null && loc.isNotEmpty) {
      remember(key, loc);
      return loc;
    }
    return null;
  }
}

final userIpLocationCacheProvider =
    NotifierProvider<UserIpLocationCacheNotifier, Map<String, String>>(
      UserIpLocationCacheNotifier.new,
    );

/// 虎扑专用 Dio（与 NGA Cookie 严格隔离，仅向 *.hupu.com 注入虎扑登录凭证）。
final hupuDioProvider = Provider<Dio>((ref) {
  return HupuRepository.createDefaultDio(
    cookieProvider: () => ref.read(hupuAccountProvider)?.cookieHeader,
  );
});

final hupuRepositoryProvider = Provider<HupuRepository>((ref) {
  return HupuRepository(ref.watch(hupuDioProvider));
});

/// 跨站并发聚合搜索引擎（NGA + 虎扑）。
final federatedSearchServiceProvider = Provider<FederatedSearchService>((ref) {
  return FederatedSearchService([
    NgaSearchAdapter(ref.watch(topicRepositoryProvider)),
    HupuSearchAdapter(ref.watch(hupuRepositoryProvider)),
  ]);
});

/// 首页当前选中的论坛数据源（默认 NGA）。
class ActiveForumSourceNotifier extends Notifier<ForumSource> {
  @override
  ForumSource build() => ForumSource.nga;

  void select(ForumSource source) => state = source;
}

final activeForumSourceProvider =
    NotifierProvider<ActiveForumSourceNotifier, ForumSource>(
      ActiveForumSourceNotifier.new,
    );

/// 虎扑「我的版块」收藏与自定义排序（持久化到 SharedPreferences，首次默认置顶步行街热榜）。
class HupuFavouriteBoardsNotifier extends Notifier<List<HupuBoard>> {
  static const String _kPrefKey = 'hupu_favourite_boards_v1';

  @override
  List<HupuBoard> build() {
    final raw = ref.read(appStorageProvider).prefs.getString(_kPrefKey);
    if (raw == null || raw.trim().isEmpty) {
      return buildDefaultFavouriteHupuBoards();
    }
    try {
      final decoded = json.decode(raw);
      if (decoded is List) {
        final seen = <String>{};
        final boards = <HupuBoard>[];
        for (final item in decoded) {
          if (item is Map) {
            final board = HupuBoard.fromJson(Map<String, dynamic>.from(item));
            if (board.slug.isNotEmpty && seen.add(board.slug)) {
              boards.add(board);
            }
          }
        }
        final migrated = migrateHupuBoards(boards);
        if (migrated.changed) {
          Future.microtask(() => _persist(migrated.boards));
        }
        return migrated.boards;
      }
    } catch (_) {}
    return buildDefaultFavouriteHupuBoards();
  }

  Future<void> _persist(List<HupuBoard> boards) async {
    state = boards;
    await ref
        .read(appStorageProvider)
        .prefs
        .setString(_kPrefKey, json.encode([for (final b in boards) b.toJson()]));
  }

  bool isFavourite(String slug) {
    final clean = normalizeHupuBoardSlug(slug);
    return state.any((b) => normalizeHupuBoardSlug(b.slug) == clean);
  }

  Future<bool> toggle(HupuBoard board) async {
    final targetSlug = normalizeHupuBoardSlug(board.slug);
    final targetNameKey = normalizeHupuBoardNameKey(board.name);
    final idx = state.indexWhere((b) {
      if (normalizeHupuBoardSlug(b.slug) == targetSlug) return true;
      if (targetNameKey.isNotEmpty &&
          normalizeHupuBoardNameKey(b.name) == targetNameKey) {
        return true;
      }
      return false;
    });
    if (idx >= 0) {
      final next = List<HupuBoard>.of(state)..removeAt(idx);
      await _persist(next);
      return false;
    }
    final next = dedupeHupuBoards([...state, board]);
    await _persist(next);
    return true;
  }

  Future<void> addCustom(String slug, {String? name}) async {
    final cleanSlug = normalizeHupuBoardSlug(slug);
    if (cleanSlug.isEmpty) return;
    final candidate = HupuBoard(
      slug: cleanSlug,
      name: (name?.trim().isNotEmpty ?? false) ? name!.trim() : cleanSlug,
      category: '自定义',
      description: 'bbs.hupu.com/$cleanSlug',
    );
    final next = dedupeHupuBoards([...state, candidate]);
    if (next.length == state.length) return;
    await _persist(next);
  }

  Future<void> reorder(List<HupuBoard> ordered) async {
    await _persist(dedupeHupuBoards(ordered));
  }

  /// 尝试从虎扑云端同步当前已登录账号的关注版块，并与本地收藏按 slug 与名称双重去重合并。
  /// 返回本次从云端获取到的版块数量（0 表示未登录或云端接口未返回关注列表）。
  Future<int> syncRemote() async {
    final account = ref.read(hupuAccountProvider);
    if (account == null || !account.isValid) return 0;
    final remote = await ref.read(hupuRepositoryProvider).fetchFollowedBoards();
    if (!ref.mounted) return 0;
    if (remote.isEmpty) return 0;
    final merged = dedupeHupuBoards([...remote, ...state]);
    await _persist(merged);
    return remote.length;
  }
}

final hupuFavouriteBoardsProvider =
    NotifierProvider<HupuFavouriteBoardsNotifier, List<HupuBoard>>(
      HupuFavouriteBoardsNotifier.new,
    );

/// 虎扑「全部版块」缓存优先动态目录（内置已验证目录 + 线上拉取合并，12 小时缓存，支持下拉刷新）。
class HupuBoardDirectoryNotifier extends Notifier<List<HupuBoard>> {
  static const String _kCacheKey = 'hupu_board_directory_v1';
  static const String _kUpdatedAtKey = 'hupu_board_directory_updated_at_v1';
  static const Duration _kTtl = Duration(hours: 12);

  bool _refreshing = false;

  @override
  List<HupuBoard> build() {
    final prefs = ref.read(appStorageProvider).prefs;
    final cached = _loadCached(prefs);
    final updatedAtMs = prefs.getInt(_kUpdatedAtKey) ?? 0;
    final age = DateTime.now().millisecondsSinceEpoch - updatedAtMs;
    if (updatedAtMs <= 0 || age > _kTtl.inMilliseconds) {
      Future.microtask(() => refresh(silent: true));
    }
    return cached;
  }

  List<HupuBoard> _loadCached(SharedPreferences prefs) {
    final collected = <HupuBoard>[...kHupuDefaultBoards];
    final raw = prefs.getString(_kCacheKey);
    if (raw != null && raw.trim().isNotEmpty) {
      try {
        final decoded = json.decode(raw);
        if (decoded is List) {
          for (final item in decoded) {
            if (item is Map) {
              collected.add(
                HupuBoard.fromJson(Map<String, dynamic>.from(item)),
              );
            }
          }
        }
      } catch (_) {}
    }
    return dedupeHupuBoards(collected, normalizeCategory: true);
  }

  Future<int> refresh({bool silent = false}) async {
    if (_refreshing) return state.length;
    _refreshing = true;
    try {
      final merged = await ref
          .read(hupuRepositoryProvider)
          .fetchAllBoardDirectory();
      if (!ref.mounted) return merged.length;
      state = merged;
      final prefs = ref.read(appStorageProvider).prefs;
      await prefs.setString(
        _kCacheKey,
        json.encode([for (final b in merged) b.toJson()]),
      );
      await prefs.setInt(_kUpdatedAtKey, DateTime.now().millisecondsSinceEpoch);
      return merged.length;
    } catch (_) {
      return state.length;
    } finally {
      _refreshing = false;
    }
  }
}

final hupuBoardDirectoryProvider =
    NotifierProvider<HupuBoardDirectoryNotifier, List<HupuBoard>>(
      HupuBoardDirectoryNotifier.new,
    );

/// 虎扑已读帖子 ID 记录（最多保留最近 300 条，用于列表已读标题置灰）。
class HupuVisitedTopicIdsNotifier extends Notifier<Set<String>> {
  static const String _kPrefKey = 'hupu_visited_tids_v1';
  static const int _maxEntries = 300;

  @override
  Set<String> build() {
    final list = ref.read(appStorageProvider).prefs.getStringList(_kPrefKey);
    if (list == null || list.isEmpty) return const {};
    return Set<String>.from(list);
  }

  Future<void> markVisited(String tid) async {
    final clean = tid.trim();
    if (clean.isEmpty || state.contains(clean)) return;
    final ordered = <String>[...state, clean];
    if (ordered.length > _maxEntries) {
      ordered.removeRange(0, ordered.length - _maxEntries);
    }
    state = Set<String>.from(ordered);
    await ref.read(appStorageProvider).prefs.setStringList(_kPrefKey, ordered);
  }

  Future<void> replaceAll(List<String> tids) async {
    final cleaned = <String>[];
    final seen = <String>{};
    for (final raw in tids) {
      final tid = raw.trim();
      if (tid.isNotEmpty && seen.add(tid)) {
        cleaned.add(tid);
      }
    }
    if (cleaned.length > _maxEntries) {
      cleaned.removeRange(0, cleaned.length - _maxEntries);
    }
    state = Set<String>.from(cleaned);
    await ref.read(appStorageProvider).prefs.setStringList(_kPrefKey, cleaned);
  }
}

/// 虎扑独立递进树阅读开关（与 NGA `settingsProvider.threadReadMode` 完全隔离，互不覆盖）。
class HupuTreeModeNotifier extends Notifier<bool> {
  static const String _kPrefKey = 'hupu_tree_mode_v1';

  @override
  bool build() {
    final prefs = ref.read(appStorageProvider).prefs;
    final stored = prefs.getBool(_kPrefKey);
    if (stored != null) return stored;
    return ref.read(settingsProvider).threadReadMode == ThreadReadMode.tree;
  }

  Future<void> setEnabled(bool enabled) async {
    state = enabled;
    await ref.read(appStorageProvider).prefs.setBool(_kPrefKey, enabled);
  }
}

final hupuTreeModeProvider = NotifierProvider<HupuTreeModeNotifier, bool>(
  HupuTreeModeNotifier.new,
);

final hupuVisitedTopicIdsProvider =
    NotifierProvider<HupuVisitedTopicIdsNotifier, Set<String>>(
      HupuVisitedTopicIdsNotifier.new,
    );

/// 虎扑独立账号状态管理（持久化至本地 SharedPreferences，绝不参与配置备份导出）。
class HupuAccountNotifier extends Notifier<HupuAccount?> {
  static const String _kPrefKey = 'hupu_account_v1';

  @override
  HupuAccount? build() {
    final raw = ref.read(appStorageProvider).prefs.getString(_kPrefKey);
    if (raw == null || raw.trim().isEmpty) return null;
    try {
      final decoded = json.decode(raw);
      if (decoded is Map) {
        final acc = HupuAccount.fromJson(Map<String, dynamic>.from(decoded));
        if (acc.isValid) return acc;
      }
    } catch (_) {}
    return null;
  }

  Future<void> saveAccount(HupuAccount account) async {
    if (!account.isValid) {
      throw ArgumentError('虎扑 Cookie 不能为空');
    }
    state = account;
    ref.read(hupuRepositoryProvider).invalidateTopicDetailCache();
    await ref
        .read(appStorageProvider)
        .prefs
        .setString(_kPrefKey, json.encode(account.toJson()));
  }

  Future<HupuAccount> saveCookieString(
    String rawCookie, {
    String? username,
  }) async {
    final parsed = HupuAccount.parseFromCookieString(
      rawCookie,
      usernameHint: username,
    );
    if (parsed == null) {
      throw const FormatException('未能识别有效的虎扑 Cookie（格式示例：u=...; us=...）');
    }
    await saveAccount(parsed);
    return parsed;
  }

  Future<void> logout() async {
    state = null;
    ref.read(hupuRepositoryProvider).invalidateTopicDetailCache();
    await ref.read(appStorageProvider).prefs.remove(_kPrefKey);
  }
}

final hupuAccountProvider =
    NotifierProvider<HupuAccountNotifier, HupuAccount?>(
      HupuAccountNotifier.new,
    );

/// 虎扑本地收藏帖子列表（持久化到 SharedPreferences，按最新收藏倒序）。
class HupuFavouriteTopicsNotifier extends Notifier<List<HupuSavedTopic>> {
  static const String _kPrefKey = 'hupu_favourite_topics_v1';

  @override
  List<HupuSavedTopic> build() {
    final raw = ref.read(appStorageProvider).prefs.getString(_kPrefKey);
    if (raw == null || raw.trim().isEmpty) return const [];
    try {
      final decoded = json.decode(raw);
      if (decoded is List) {
        final seen = <String>{};
        final items = <HupuSavedTopic>[];
        for (final entry in decoded) {
          if (entry is Map) {
            final topic = HupuSavedTopic.fromJson(
              Map<String, dynamic>.from(entry),
            );
            if (topic.tid.isNotEmpty && seen.add(topic.tid)) {
              items.add(topic);
            }
          }
        }
        return items;
      }
    } catch (_) {}
    return const [];
  }

  Future<void> _persist(List<HupuSavedTopic> items) async {
    state = items;
    await ref
        .read(appStorageProvider)
        .prefs
        .setString(_kPrefKey, json.encode([for (final t in items) t.toJson()]));
  }

  bool isFavourite(String tid) => state.any((t) => t.tid == tid.trim());

  Future<bool> toggle(HupuSavedTopic topic) async {
    final cleanTid = topic.tid.trim();
    if (cleanTid.isEmpty) return false;
    final idx = state.indexWhere((t) => t.tid == cleanTid);
    if (idx >= 0) {
      final next = List<HupuSavedTopic>.of(state)..removeAt(idx);
      await _persist(next);
      return false;
    }
    final next = <HupuSavedTopic>[topic, ...state];
    await _persist(next);
    return true;
  }

  Future<void> remove(String tid) async {
    final cleanTid = tid.trim();
    final next = state.where((t) => t.tid != cleanTid).toList();
    if (next.length != state.length) {
      await _persist(next);
    }
  }

  Future<void> clear() async {
    if (state.isEmpty) return;
    await _persist(const []);
  }

  Future<void> replaceAll(List<HupuSavedTopic> items) async {
    final seen = <String>{};
    final deduped = <HupuSavedTopic>[];
    for (final item in items) {
      if (item.tid.trim().isNotEmpty && seen.add(item.tid.trim())) {
        deduped.add(item);
      }
    }
    await _persist(deduped);
  }
}

final hupuFavouriteTopicsProvider =
    NotifierProvider<HupuFavouriteTopicsNotifier, List<HupuSavedTopic>>(
      HupuFavouriteTopicsNotifier.new,
    );

/// 虎扑本地浏览历史（持久化到 SharedPreferences，去重按最近浏览倒序，最多保留 200 条）。
class HupuHistoryNotifier extends Notifier<List<HupuSavedTopic>> {
  static const String _kPrefKey = 'hupu_history_v1';
  static const int _maxEntries = 200;

  @override
  List<HupuSavedTopic> build() {
    final raw = ref.read(appStorageProvider).prefs.getString(_kPrefKey);
    if (raw == null || raw.trim().isEmpty) return const [];
    try {
      final decoded = json.decode(raw);
      if (decoded is List) {
        final seen = <String>{};
        final items = <HupuSavedTopic>[];
        for (final entry in decoded) {
          if (entry is Map) {
            final topic = HupuSavedTopic.fromJson(
              Map<String, dynamic>.from(entry),
            );
            if (topic.tid.isNotEmpty && seen.add(topic.tid)) {
              items.add(topic);
            }
          }
        }
        return items;
      }
    } catch (_) {}
    return const [];
  }

  Future<void> _persist(List<HupuSavedTopic> items) async {
    state = items;
    await ref
        .read(appStorageProvider)
        .prefs
        .setString(_kPrefKey, json.encode([for (final t in items) t.toJson()]));
  }

  Future<void> record(HupuSavedTopic topic) async {
    final cleanTid = topic.tid.trim();
    if (cleanTid.isEmpty) return;
    final filtered = state.where((t) => t.tid != cleanTid).toList();
    final next = <HupuSavedTopic>[topic, ...filtered];
    if (next.length > _maxEntries) {
      next.removeRange(_maxEntries, next.length);
    }
    await _persist(next);
  }

  Future<void> remove(String tid) async {
    final cleanTid = tid.trim();
    final next = state.where((t) => t.tid != cleanTid).toList();
    if (next.length != state.length) {
      await _persist(next);
    }
  }

  int lastPageFor(String tid) {
    final cleanTid = tid.trim();
    for (final item in state) {
      if (item.tid == cleanTid) return item.lastPage.clamp(1, 9999);
    }
    return 1;
  }

  Future<void> updatePage(String tid, int page) async {
    final cleanTid = tid.trim();
    if (cleanTid.isEmpty) return;
    final idx = state.indexWhere((t) => t.tid == cleanTid);
    if (idx < 0) return;
    final safePage = page.clamp(1, 9999);
    if (state[idx].lastPage == safePage) return;
    final next = List<HupuSavedTopic>.of(state);
    next[idx] = next[idx].copyWith(
      lastPage: safePage,
      savedAtMs: DateTime.now().millisecondsSinceEpoch,
    );
    await _persist(next);
  }

  Future<void> replaceAll(List<HupuSavedTopic> items) async {
    final seen = <String>{};
    final deduped = <HupuSavedTopic>[];
    for (final item in items) {
      if (item.tid.trim().isNotEmpty && seen.add(item.tid.trim())) {
        deduped.add(item);
        if (deduped.length >= _maxEntries) break;
      }
    }
    await _persist(deduped);
  }

  Future<void> clear() async {
    if (state.isEmpty) return;
    await _persist(const []);
  }
}

final hupuHistoryProvider =
    NotifierProvider<HupuHistoryNotifier, List<HupuSavedTopic>>(
      HupuHistoryNotifier.new,
    );

/// 虎扑整帖离线副本存储（对齐 NGA 离线存帖，持久化至本地 SharedPreferences，按最新保存倒序）。
class HupuOfflineTopicsNotifier extends Notifier<List<HupuOfflineTopic>> {
  static const String _kIndexKey = 'hupu_offline_index_v1';
  static const String _kTopicPrefix = 'hupu_offline_topic_v1_';
  static const int _maxEntries = 40;

  @override
  List<HupuOfflineTopic> build() {
    final prefs = ref.read(appStorageProvider).prefs;
    final tids = prefs.getStringList(_kIndexKey) ?? const [];
    final items = <HupuOfflineTopic>[];
    for (final tid in tids) {
      final raw = prefs.getString('$_kTopicPrefix$tid');
      if (raw == null || raw.isEmpty) continue;
      try {
        final decoded = json.decode(raw);
        if (decoded is Map) {
          final topic = HupuOfflineTopic.fromJson(
            Map<String, dynamic>.from(decoded),
          );
          if (topic.tid.isNotEmpty) {
            items.add(topic);
          }
        }
      } catch (_) {}
    }
    return items;
  }

  bool isSaved(String tid) => state.any((t) => t.tid == tid.trim());

  HupuOfflineTopic? getByTid(String tid) {
    final clean = tid.trim();
    for (final t in state) {
      if (t.tid == clean) return t;
    }
    return null;
  }

  Future<void> save(HupuOfflineTopic record) async {
    final cleanTid = record.tid.trim();
    if (cleanTid.isEmpty) return;
    final prefs = ref.read(appStorageProvider).prefs;
    final filtered = state.where((t) => t.tid != cleanTid).toList();
    final next = <HupuOfflineTopic>[record, ...filtered];
    final dropped = <HupuOfflineTopic>[];
    if (next.length > _maxEntries) {
      dropped.addAll(next.sublist(_maxEntries));
      next.removeRange(_maxEntries, next.length);
    }
    await prefs.setString(
      '$_kTopicPrefix$cleanTid',
      json.encode(record.toJson()),
    );
    for (final old in dropped) {
      await prefs.remove('$_kTopicPrefix${old.tid}');
    }
    await prefs.setStringList(_kIndexKey, [for (final t in next) t.tid]);
    state = next;
  }

  Future<void> remove(String tid) async {
    final cleanTid = tid.trim();
    final next = state.where((t) => t.tid != cleanTid).toList();
    if (next.length == state.length) return;
    final prefs = ref.read(appStorageProvider).prefs;
    await prefs.remove('$_kTopicPrefix$cleanTid');
    await prefs.setStringList(_kIndexKey, [for (final t in next) t.tid]);
    state = next;
  }

  Future<void> clear() async {
    if (state.isEmpty) return;
    final prefs = ref.read(appStorageProvider).prefs;
    for (final t in state) {
      await prefs.remove('$_kTopicPrefix${t.tid}');
    }
    await prefs.remove(_kIndexKey);
    state = const [];
  }

  List<Map<String, dynamic>> exportRawList() => [
    for (final t in state) t.toJson(),
  ];

  Future<void> importRawList(List<Map<String, dynamic>> items) async {
    for (final raw in items.reversed) {
      try {
        final record = HupuOfflineTopic.fromJson(raw);
        if (record.tid.isNotEmpty) {
          await save(record);
        }
      } catch (_) {}
    }
  }
}

final hupuOfflineTopicsProvider =
    NotifierProvider<HupuOfflineTopicsNotifier, List<HupuOfflineTopic>>(
      HupuOfflineTopicsNotifier.new,
    );
