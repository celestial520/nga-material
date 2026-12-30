import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nga_material/core/backup_coordinator.dart';
import 'package:nga_material/core/backup_service.dart';
import 'package:nga_material/core/webdav_service.dart';
import 'package:nga_material/data/core/app_database.dart';
import 'package:nga_material/data/hupu/hupu_models.dart';
import 'package:nga_material/data/models/forum.dart';
import 'package:nga_material/data/models/saved_topic.dart';
import 'package:nga_material/data/models/topic.dart';
import 'package:nga_material/data/models/topic_detail.dart';
import 'package:nga_material/data/models/topic_history.dart';
import 'package:nga_material/data/models/user.dart';
import 'package:nga_material/providers/app_providers.dart';
import 'package:nga_material/ui/pages/backup_restore_page.dart';
import 'package:sembast/sembast_memory.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _StubWebDavAdapter implements HttpClientAdapter {
  _StubWebDavAdapter(this.handler);

  final Future<ResponseBody> Function(RequestOptions options) handler;
  final List<RequestOptions> requests = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    return handler(options);
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  group('v2.0.51 全量备份 v3 编解码与兼容', () {
    test('v3 全量载荷（含账号/版块/历史/搜索偏好/虎扑开关/离线帖）往返无损', () {
      final payload = AppBackupPayload(
        version: AppBackupPayload.currentVersion,
        exportedAt: '2026-12-30T00:00:00.000Z',
        settings: const {'themeMode': 2, 'fontScale': 1.15},
        favouriteForums: const [
          Forum(-7, '网事杂谈'),
          Forum(-576177, '影音讨论区'),
        ],
        hupuFavouriteBoards: const [
          HupuBoard(slug: 'bxj', name: '步行街主干道', category: '步行街'),
        ],
        ngaAccounts: const [
          CacheUser('10001', 'cid_secret_a', '大号', true),
          CacheUser('10002', 'cid_secret_b', '小号', false),
        ],
        hupuAccount: const HupuAccount(
          uid: '8888',
          username: '虎扑JR',
          cookieHeader: 'u=8888; us=secret_token',
          updatedAtMs: 1700000000000,
        ),
        ngaHistory: [
          TopicHistory(
            tid: 420001,
            fid: -7,
            subject: '测试历史帖',
            author: '水友',
            time: 1700000001,
          ),
        ],
        hupuVisitedTids: const ['630001', '630002'],
        hupuTreeMode: true,
        searchPrefs: const {
          'sourceFilter': 'both',
          'forumMode': false,
          'includeContent': true,
          'sortMode': 'latest',
        },
        lastCheckInByUid: const {'10001': '2026-12-30'},
        ngaSavedTopics: const [
          {'tid': 12345, 'subject': '离线帖'},
        ],
        hupuOfflineTopics: const [
          {'tid': '630009', 'title': '虎扑离线帖'},
        ],
      );

      final encoded = encodeBackup(payload);
      final decoded = decodeBackup(encoded);

      expect(decoded.version, 3);
      expect(decoded.ngaAccounts.length, 2);
      expect(decoded.ngaAccounts.first.uid, '10001');
      expect(decoded.ngaAccounts.first.cid, 'cid_secret_a');
      expect(decoded.ngaAccounts.first.enabled, isTrue);
      expect(decoded.hupuAccount?.uid, '8888');
      expect(decoded.hupuAccount?.cookieHeader, 'u=8888; us=secret_token');
      expect(decoded.favouriteForums.map((f) => f.fid).toList(), [-7, -576177]);
      expect(decoded.ngaHistory.single.tid, 420001);
      expect(decoded.hupuVisitedTids, ['630001', '630002']);
      expect(decoded.hupuTreeMode, isTrue);
      expect(decoded.searchPrefs['sourceFilter'], 'both');
      expect(decoded.lastCheckInByUid['10001'], '2026-12-30');
      expect(decoded.ngaSavedTopics.single['tid'], 12345);
      expect(decoded.hupuOfflineTopics.single['tid'], '630009');
    });

    test('端到端 collectFullBackupPayload -> restoreFullBackupPayload 恢复账号后版块落入正确账号桶', () async {
      // 源设备
      SharedPreferences.setMockInitialValues({
        kSearchPrefSourceFilter: 'hupu',
        kSearchPrefIncludeContent: true,
        kSearchPrefForumMode: false,
        kSearchPrefSortMode: 'hot',
      });
      final srcPrefs = await SharedPreferences.getInstance();
      final srcDb = await databaseFactoryMemory.openDatabase(
        'v2051_src_${DateTime.now().microsecondsSinceEpoch}.db',
      );
      addTearDown(() => srcDb.close());
      final srcStorage = AppStorage.forTesting(database: srcDb, prefs: srcPrefs);
      final srcContainer = ProviderContainer(
        overrides: [appStorageProvider.overrideWithValue(srcStorage)],
      );
      addTearDown(srcContainer.dispose);

      // 在源设备写入账号、版块、设置、历史、虎扑数据与离线帖
      await srcContainer.read(userRepositoryProvider).saveLogin('20001', 'cid_20001', '测试主号');
      await srcContainer.read(forumRepositoryProvider).saveFavouriteOrder(const [
        Forum(-576177, '影音讨论区'),
        Forum(-7, '网事杂谈'),
      ]);
      await srcContainer.read(topicRepositoryProvider).insertTopicHistory(
        TopicHistory(tid: 500001, fid: -7, subject: '历史标题', author: 'A', time: 100),
      );
      await srcContainer.read(hupuAccountProvider.notifier).saveAccount(
        const HupuAccount(
          uid: '999',
          username: '虎扑测试号',
          cookieHeader: 'u=999; us=abc',
          updatedAtMs: 123456,
        ),
      );
      await srcContainer.read(hupuTreeModeProvider.notifier).setEnabled(true);
      await srcContainer.read(hupuVisitedTopicIdsProvider.notifier).markVisited('777001');
      await srcContainer.read(settingsProvider.notifier).setThemeMode(ThemeMode.dark);
      await srcContainer.read(savedTopicStoreProvider).save(
        SavedTopicRecord(
          tid: 500001,
          fid: -7,
          subject: '离线存帖测试',
          author: '楼主',
          savedAtMs: 999,
          totalPages: 1,
          pages: [
            TopicDetailData(
              topic: Topic(tid: 500001, fid: -7, subject: '离线存帖测试'),
              replyList: const {},
              userList: const {},
              groupList: const {},
              medalList: const {},
              rows: 1,
              currentRows: 1,
              replyPageRows: 20,
              hotReplies: const [],
            ).toJson(),
          ],
        ),
      );

      // 1) 不含账号导出时不得包含凭证
      final noAccPayload = await collectFullBackupPayload(
        srcContainer,
        includeAccounts: false,
        includeOfflineTopics: false,
      );
      final noAccJson = encodeBackup(noAccPayload);
      expect(noAccJson.contains('cid_20001'), isFalse);
      expect(noAccJson.contains('us=abc'), isFalse);
      expect(noAccPayload.favouriteForums.length, 2);

      // 2) 全量导出（含账号 + 离线帖）
      final fullPayload = await collectFullBackupPayload(
        srcContainer,
        includeAccounts: true,
        includeOfflineTopics: true,
      );
      final fullJson = encodeBackup(fullPayload);

      // 目标新设备（完全空白）
      SharedPreferences.setMockInitialValues({});
      final dstPrefs = await SharedPreferences.getInstance();
      final dstDb = await databaseFactoryMemory.openDatabase(
        'v2051_dst_${DateTime.now().microsecondsSinceEpoch}.db',
      );
      addTearDown(() => dstDb.close());
      final dstStorage = AppStorage.forTesting(database: dstDb, prefs: dstPrefs);
      final dstContainer = ProviderContainer(
        overrides: [appStorageProvider.overrideWithValue(dstStorage)],
      );
      addTearDown(dstContainer.dispose);

      await restoreFullBackupPayload(dstContainer, decodeBackup(fullJson));

      // 验证账号、对应账号桶的收藏版块、设置、虎扑状态、搜索偏好、历史和离线帖全部恢复到位
      final restoredUser = await dstContainer.read(userRepositoryProvider).getDefaultUser();
      expect(restoredUser?.uid, '20001');
      expect(restoredUser?.cid, 'cid_20001');

      final restoredForums = await dstContainer.read(forumRepositoryProvider).getFavouriteList();
      expect(restoredForums.map((f) => f.fid).toList(), [-576177, -7]);

      final restoredHupuAcc = dstContainer.read(hupuAccountProvider);
      expect(restoredHupuAcc?.uid, '999');
      expect(restoredHupuAcc?.cookieHeader, 'u=999; us=abc');
      expect(dstContainer.read(hupuTreeModeProvider), isTrue);
      expect(dstContainer.read(hupuVisitedTopicIdsProvider), contains('777001'));
      expect(dstContainer.read(settingsProvider).themeMode, ThemeMode.dark);
      expect(dstPrefs.getString(kSearchPrefSourceFilter), 'hupu');
      expect(dstPrefs.getBool(kSearchPrefIncludeContent), isTrue);

      final restoredHistory = await dstContainer.read(topicRepositoryProvider).getTopicHistories();
      expect(restoredHistory.single.tid, 500001);
      expect(await dstContainer.read(savedTopicStoreProvider).exists(500001), isTrue);
    });
  });

  group('v2.0.51 WebDAV 客户端与页面冒烟测试', () {
    test('WebDavConfig 规范化 URL 与路径，WebDavService 支持连接测试、自动建目录上传和下载恢复', () async {
      const cfg = WebDavConfig(
        url: 'dav.jianguoyun.com/dav///',
        username: 'user@example.com',
        password: 'app-password',
        remoteDir: '/NGA-Material/Backups/',
        fileName: 'nga_material_backup.json',
      );
      expect(cfg.normalizedBaseUrl(), 'https://dav.jianguoyun.com/dav');
      expect(
        cfg.buildBackupFileUrl(),
        'https://dav.jianguoyun.com/dav/NGA-Material/Backups/nga_material_backup.json',
      );

      String? storedBody;
      final adapter = _StubWebDavAdapter((options) async {
        final auth = options.headers['Authorization']?.toString() ?? '';
        expect(auth.startsWith('Basic '), isTrue);
        if (options.method == 'PROPFIND') {
          return ResponseBody.fromString('<multistatus/>', 207);
        }
        if (options.method == 'MKCOL') {
          return ResponseBody.fromString('', 201);
        }
        if (options.method == 'PUT') {
          storedBody = utf8.decode(options.data as List<int>);
          return ResponseBody.fromString('', 201);
        }
        if (options.method == 'GET') {
          return ResponseBody.fromBytes(
            utf8.encode(storedBody ?? ''),
            200,
          );
        }
        return ResponseBody.fromString('', 404);
      });

      final dio = Dio()..httpClientAdapter = adapter;
      final service = WebDavService(dio: dio);

      await service.testConnection(cfg);
      await service.uploadBackup(cfg, '{"app":"nga_material","version":3}');
      final downloaded = await service.downloadBackup(cfg);

      expect(downloaded, '{"app":"nga_material","version":3}');
      expect(
        adapter.requests.map((r) => r.method).toList(),
        ['PROPFIND', 'MKCOL', 'MKCOL', 'PUT', 'GET'],
      );
    });

    test('WebDavService 遇到 401/404 返回清晰中文错误提示', () async {
      final adapter = _StubWebDavAdapter((options) async {
        if (options.method == 'PROPFIND') {
          return ResponseBody.fromString('Unauthorized', 401);
        }
        return ResponseBody.fromString('Not Found', 404);
      });
      final service = WebDavService(dio: Dio()..httpClientAdapter = adapter);
      const cfg = WebDavConfig(
        url: 'https://dav.example.com',
        username: 'u',
        password: 'wrong',
      );

      await expectLater(
        () => service.testConnection(cfg),
        throwsA(predicate((e) => e.toString().contains('认证失败'))),
      );
      await expectLater(
        () => service.downloadBackup(cfg),
        throwsA(predicate((e) => e.toString().contains('尚未找到备份文件'))),
      );
    });

    testWidgets('BackupRestorePage 渲染全量概览、默认开启包含账号开关、WebDAV 与本地文件入口', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final db = await databaseFactoryMemory.openDatabase(
        'v2051_page_${DateTime.now().microsecondsSinceEpoch}.db',
      );
      addTearDown(() => db.close());
      final storage = AppStorage.forTesting(database: db, prefs: prefs);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [appStorageProvider.overrideWithValue(storage)],
          child: const MaterialApp(home: BackupRestorePage()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('当前本地数据概览'), findsOneWidget);
      expect(find.text('包含账号登录信息（NGA + 虎扑）'), findsOneWidget);
      expect(find.text('WebDAV 云端备份与恢复'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('导出保存到本地文件 (.json)'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('导出保存到本地文件 (.json)'), findsOneWidget);
      expect(find.text('从本地备份文件导入恢复 (.json)'), findsOneWidget);
    });
  });
}
