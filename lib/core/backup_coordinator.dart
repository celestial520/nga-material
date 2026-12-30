import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/hupu/hupu_models.dart';
import '../data/models/forum.dart';
import '../data/models/user.dart';
import '../providers/app_providers.dart';
import 'backup_service.dart';

/// 搜索页偏好键（与 `SearchPage` 保持一致）。
const String kSearchPrefSourceFilter = 'search_source_filter';
const String kSearchPrefForumMode = 'search_forum_mode';
const String kSearchPrefIncludeContent = 'search_include_content';
const String kSearchPrefSortMode = 'search_sort_mode';

/// 当前本地数据概览统计（用于备份恢复页展示）。
class BackupOverviewStats {
  const BackupOverviewStats({
    required this.ngaAccounts,
    required this.activeNgaUser,
    required this.hupuAccount,
    required this.ngaForumsCount,
    required this.hupuBoardsCount,
    required this.ngaHistoryCount,
    required this.hupuFavTopicsCount,
    required this.hupuHistoryCount,
    required this.ngaSavedTopicsCount,
    required this.hupuOfflineTopicsCount,
  });

  final List<CacheUser> ngaAccounts;
  final CacheUser? activeNgaUser;
  final HupuAccount? hupuAccount;
  final int ngaForumsCount;
  final int hupuBoardsCount;
  final int ngaHistoryCount;
  final int hupuFavTopicsCount;
  final int hupuHistoryCount;
  final int ngaSavedTopicsCount;
  final int hupuOfflineTopicsCount;

  int get totalOfflineTopics => ngaSavedTopicsCount + hupuOfflineTopicsCount;
}

/// 聚合读取搜索页持久化筛选偏好。
Map<String, dynamic> exportSearchPrefs(SharedPreferences prefs) {
  final map = <String, dynamic>{};
  final source = prefs.getString(kSearchPrefSourceFilter);
  if (source != null && source.isNotEmpty) map['sourceFilter'] = source;
  final forumMode = prefs.getBool(kSearchPrefForumMode);
  if (forumMode != null) map['forumMode'] = forumMode;
  final includeContent = prefs.getBool(kSearchPrefIncludeContent);
  if (includeContent != null) map['includeContent'] = includeContent;
  final sortMode = prefs.getString(kSearchPrefSortMode);
  if (sortMode != null && sortMode.isNotEmpty) map['sortMode'] = sortMode;
  return map;
}

/// 恢复搜索页持久化筛选偏好。
Future<void> importSearchPrefs(
  SharedPreferences prefs,
  Map<String, dynamic> map,
) async {
  final source = map['sourceFilter'];
  if (source is String && source.isNotEmpty) {
    await prefs.setString(kSearchPrefSourceFilter, source);
  }
  final forumMode = map['forumMode'];
  if (forumMode is bool) {
    await prefs.setBool(kSearchPrefForumMode, forumMode);
  }
  final includeContent = map['includeContent'];
  if (includeContent is bool) {
    await prefs.setBool(kSearchPrefIncludeContent, includeContent);
  }
  final sortMode = map['sortMode'];
  if (sortMode is String && sortMode.isNotEmpty) {
    await prefs.setString(kSearchPrefSortMode, sortMode);
  }
}

/// 采集当前 App 全量可备份数据，直接从持久化仓库读取异步数据避免 Provider 未就绪导空。
Future<AppBackupPayload> collectFullBackupPayload(
  ProviderContainer container, {
  bool includeAccounts = true,
  bool includeOfflineTopics = false,
}) async {
  final storage = container.read(appStorageProvider);
  final settingsNotifier = container.read(settingsProvider.notifier);
  final settingsState = container.read(settingsProvider);
  final settingsMap = settingsNotifier.exportSettingsMap();

  final forumRepo = container.read(forumRepositoryProvider);
  final topicRepo = container.read(topicRepositoryProvider);
  final userRepo = container.read(userRepositoryProvider);
  final savedStore = container.read(savedTopicStoreProvider);

  final ngaForums = await forumRepo.getFavouriteList();
  final ngaHistory = await topicRepo.getTopicHistories(limit: 200);
  final hupuBoards = container.read(hupuFavouriteBoardsProvider);
  final hupuFavTopics = container.read(hupuFavouriteTopicsProvider);
  final hupuHistory = container.read(hupuHistoryProvider);
  final hupuVisitedTids = container.read(hupuVisitedTopicIdsProvider).toList();
  final hupuTreeMode = container.read(hupuTreeModeProvider);
  final searchPrefs = exportSearchPrefs(storage.prefs);

  final ngaAccounts = includeAccounts
      ? await userRepo.getAllLoginUsers()
      : const <CacheUser>[];
  final hupuAccount = includeAccounts
      ? container.read(hupuAccountProvider)
      : null;
  final lastCheckInByUid = includeAccounts
      ? Map<String, String>.of(settingsState.lastCheckInByUid)
      : const <String, String>{};

  final ngaSavedTopics = includeOfflineTopics
      ? await savedStore.exportRawList()
      : const <Map<String, dynamic>>[];
  final hupuOfflineTopics = includeOfflineTopics
      ? container.read(hupuOfflineTopicsProvider.notifier).exportRawList()
      : const <Map<String, dynamic>>[];

  return AppBackupPayload(
    version: AppBackupPayload.currentVersion,
    exportedAt: DateTime.now().toUtc().toIso8601String(),
    settings: settingsMap,
    favouriteForums: List<Forum>.of(ngaForums),
    hupuFavouriteBoards: List<HupuBoard>.of(hupuBoards),
    hupuFavouriteTopics: List<HupuSavedTopic>.of(hupuFavTopics),
    hupuHistory: List<HupuSavedTopic>.of(hupuHistory),
    ngaAccounts: ngaAccounts,
    hupuAccount: hupuAccount,
    ngaHistory: ngaHistory,
    hupuVisitedTids: hupuVisitedTids,
    hupuTreeMode: hupuTreeMode,
    searchPrefs: searchPrefs,
    lastCheckInByUid: lastCheckInByUid,
    ngaSavedTopics: ngaSavedTopics,
    hupuOfflineTopics: hupuOfflineTopics,
  );
}

/// 严格按依赖顺序恢复全量备份：
/// 1. 先恢复 NGA / 虎扑账号（确保后续 NGA 收藏版块写入对应活跃账号桶而非 guest 桶）
/// 2. 恢复全部应用设置、签到记录、虎扑阅读模式、搜索页偏好与已读置灰记录
/// 3. 恢复 NGA 与虎扑收藏版块
/// 4. 恢复 NGA 与虎扑浏览历史、收藏帖子
/// 5. 若备份包含离线整帖则一并恢复
Future<void> restoreFullBackupPayload(
  ProviderContainer container,
  AppBackupPayload payload,
) async {
  final storage = container.read(appStorageProvider);
  final userRepo = container.read(userRepositoryProvider);
  final forumRepo = container.read(forumRepositoryProvider);
  final topicRepo = container.read(topicRepositoryProvider);
  final savedStore = container.read(savedTopicStoreProvider);

  // 1. 恢复账号
  if (payload.ngaAccounts.isNotEmpty) {
    await userRepo.replaceAllLoginUsers(payload.ngaAccounts);
    topicRepo.clearTopicDetailCache();
    await container.read(accountProvider.notifier).refresh();
  }
  if (payload.hupuAccount != null && payload.hupuAccount!.isValid) {
    await container
        .read(hupuAccountProvider.notifier)
        .saveAccount(payload.hupuAccount!);
  }

  // 2. 恢复应用设置与扩展偏好
  if (payload.settings.isNotEmpty) {
    await container
        .read(settingsProvider.notifier)
        .importSettingsMap(payload.settings);
  }
  if (payload.lastCheckInByUid.isNotEmpty) {
    await container
        .read(settingsProvider.notifier)
        .importLastCheckInByUid(payload.lastCheckInByUid);
  }
  if (payload.hupuTreeMode != null) {
    await container
        .read(hupuTreeModeProvider.notifier)
        .setEnabled(payload.hupuTreeMode!);
  }
  if (payload.searchPrefs.isNotEmpty) {
    await importSearchPrefs(storage.prefs, payload.searchPrefs);
  }
  if (payload.hupuVisitedTids.isNotEmpty) {
    await container
        .read(hupuVisitedTopicIdsProvider.notifier)
        .replaceAll(payload.hupuVisitedTids);
  }

  // 3. 恢复版块（此时 NGA 活跃账号已落位，直接写入正确账号桶）
  if (payload.favouriteForums.isNotEmpty) {
    await forumRepo.saveFavouriteOrder(payload.favouriteForums);
    container.invalidate(favouriteForumsProvider);
  }
  if (payload.hupuFavouriteBoards.isNotEmpty) {
    await container
        .read(hupuFavouriteBoardsProvider.notifier)
        .reorder(payload.hupuFavouriteBoards);
  }

  // 4. 恢复浏览历史与收藏帖子
  if (payload.ngaHistory.isNotEmpty) {
    await topicRepo.replaceAllHistories(payload.ngaHistory);
    container.invalidate(historyTopicIdsProvider);
  }
  if (payload.hupuFavouriteTopics.isNotEmpty) {
    await container
        .read(hupuFavouriteTopicsProvider.notifier)
        .replaceAll(payload.hupuFavouriteTopics);
  }
  if (payload.hupuHistory.isNotEmpty) {
    await container
        .read(hupuHistoryProvider.notifier)
        .replaceAll(payload.hupuHistory);
  }

  // 5. 恢复离线整帖（如备份中包含）
  if (payload.ngaSavedTopics.isNotEmpty) {
    await savedStore.importRawList(payload.ngaSavedTopics);
    container.invalidate(savedTopicIdsProvider);
  }
  if (payload.hupuOfflineTopics.isNotEmpty) {
    await container
        .read(hupuOfflineTopicsProvider.notifier)
        .importRawList(payload.hupuOfflineTopics);
  }
}

/// 读取当前本地完整数据统计，供备份页概览卡片展示。
Future<BackupOverviewStats> loadBackupOverviewStats(
  ProviderContainer container,
) async {
  final userRepo = container.read(userRepositoryProvider);
  final forumRepo = container.read(forumRepositoryProvider);
  final topicRepo = container.read(topicRepositoryProvider);
  final savedStore = container.read(savedTopicStoreProvider);

  final ngaAccounts = await userRepo.getAllLoginUsers();
  final activeNgaUser = await userRepo.getDefaultUser();
  final ngaForums = await forumRepo.getFavouriteList();
  final ngaHistory = await topicRepo.getTopicHistories(limit: 200);
  final ngaSaved = await savedStore.list();

  return BackupOverviewStats(
    ngaAccounts: ngaAccounts,
    activeNgaUser: activeNgaUser,
    hupuAccount: container.read(hupuAccountProvider),
    ngaForumsCount: ngaForums.length,
    hupuBoardsCount: container.read(hupuFavouriteBoardsProvider).length,
    ngaHistoryCount: ngaHistory.length,
    hupuFavTopicsCount: container.read(hupuFavouriteTopicsProvider).length,
    hupuHistoryCount: container.read(hupuHistoryProvider).length,
    ngaSavedTopicsCount: ngaSaved.length,
    hupuOfflineTopicsCount: container.read(hupuOfflineTopicsProvider).length,
  );
}
