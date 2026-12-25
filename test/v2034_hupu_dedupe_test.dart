import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nga_material/data/core/app_database.dart';
import 'package:nga_material/data/hupu/hupu_models.dart';
import 'package:nga_material/data/hupu/hupu_parser.dart';
import 'package:nga_material/data/hupu/hupu_repository.dart';
import 'package:nga_material/providers/app_providers.dart';
import 'package:sembast/sembast_memory.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _DedupeStubAdapter implements HttpClientAdapter {
  _DedupeStubAdapter(this.handler);

  final ResponseBody Function(RequestOptions options) handler;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) async => handler(options);

  @override
  void close({bool force = false}) {}
}

void main() {
  group('v2.0.34 Hupu board deduplication & category normalization', () {
    test('normalizeHupuBoardNameKey merges suffix variants without colliding distinct boards', () {
      expect(normalizeHupuBoardNameKey('英雄联盟'), '英雄联盟');
      expect(normalizeHupuBoardNameKey('英雄联盟版'), '英雄联盟');
      expect(normalizeHupuBoardNameKey('英雄联盟专区'), '英雄联盟');
      expect(normalizeHupuBoardNameKey('汽车区'), '汽车');
      expect(normalizeHupuBoardNameKey('机车区'), '机车');
      expect(normalizeHupuBoardNameKey('数码区'), '数码');
      expect(normalizeHupuBoardNameKey('手机区'), '手机');
      expect(normalizeHupuBoardNameKey('CBA热榜'), 'cba热榜');
      expect(normalizeHupuBoardNameKey('CBA专区'), 'cba');

      // 确认全部 31 个内置预设版块两两互不冲突
      final keys = kHupuDefaultBoards
          .map((b) => normalizeHupuBoardNameKey(b.name))
          .toSet();
      expect(keys.length, kHupuDefaultBoards.length);
    });

    test('dedupeHupuBoards and migrateHupuBoards collapse alias/numeric/suffix duplicates', () {
      final raw = [
        const HupuBoard(slug: 'lol', name: '英雄联盟', category: '游戏电竞'),
        const HupuBoard(slug: '3441', name: '英雄联盟', category: '我的关注'),
        const HupuBoard(slug: 'all-lol', name: '英雄联盟版', category: '我的关注'),
        const HupuBoard(slug: 'cars', name: '汽车区', category: '数码与生活'),
        const HupuBoard(slug: 'moto', name: '机车区', category: '汽车'),
      ];

      final migrated = migrateHupuBoards(raw);
      expect(migrated.changed, isTrue);
      expect(migrated.boards.map((b) => b.slug).toList(), ['lol', 'cars', 'moto']);
      expect(migrated.boards.first.name, '英雄联盟');
    });

    test('normalizeHupuBoardCategory merges fragmented remote categories', () {
      expect(normalizeHupuBoardCategory('数码'), '数码与生活');
      expect(normalizeHupuBoardCategory('汽车'), '数码与生活');
      expect(normalizeHupuBoardCategory('中超'), '足球与综合体育');
      expect(normalizeHupuBoardCategory('NBA'), '篮球专区');
      expect(normalizeHupuBoardCategory('电竞'), '游戏电竞');
    });

    test('parseBoardDirectory deduplicates by name and normalizes fragmented categories', () {
      final rawJson = jsonEncode({
        'data': {
          'nav': [
            {
              'name': '数码',
              'children': [
                {'name': '手机区', 'url': '/phone'},
                {'name': '数码区', 'url': '/all-digital'},
              ],
            },
            {
              'name': '汽车',
              'children': [
                {'name': '机车区', 'url': '/moto'},
              ],
            },
            {
              'name': '电竞',
              'children': [
                {'name': '英雄联盟', 'url': '/lol'},
                {'name': '英雄联盟版', 'url': '/lol_alt'},
              ],
            },
          ],
        },
      });

      final boards = HupuParser.parseBoardDirectory(rawJson);
      expect(boards.where((b) => b.name.contains('英雄联盟')).length, 1);
      final phone = boards.firstWhere((b) => b.slug == 'phone');
      final moto = boards.firstWhere((b) => b.slug == 'moto');
      expect(phone.category, '数码与生活');
      expect(moto.category, '数码与生活');
    });

    test('HupuFavouriteBoardsNotifier.syncRemote and toggle prevent same-name duplicates', () async {
      SharedPreferences.setMockInitialValues({
        'hupu_favourite_boards_v1': jsonEncode([
          const HupuBoard(slug: 'lol', name: '英雄联盟', category: '游戏电竞').toJson(),
          const HupuBoard(slug: '3441', name: '英雄联盟', category: '我的关注').toJson(),
          const HupuBoard(slug: 'lol_alt', name: '英雄联盟版', category: '我的关注').toJson(),
        ]),
      });
      final prefs = await SharedPreferences.getInstance();
      final db = await databaseFactoryMemory.openDatabase(
        'v2034_fav_${DateTime.now().microsecondsSinceEpoch}.db',
      );
      final storage = AppStorage.forTesting(database: db, prefs: prefs);

      final adapter = _DedupeStubAdapter((options) {
        if (options.uri.path == '/api/v2/nav') {
          return ResponseBody.fromString(
            jsonEncode({
              'data': {
                'myTopic': [
                  {'name': '英雄联盟版', 'slug': 'all-lol'},
                  {'name': '手机区', 'slug': 'phone'},
                ],
              },
            }),
            200,
          );
        }
        return ResponseBody.fromString('{}', 404);
      });
      final dio = HupuRepository.createDefaultDio()..httpClientAdapter = adapter;
      final repo = HupuRepository(dio);

      final container = ProviderContainer(
        overrides: [
          appStorageProvider.overrideWithValue(storage),
          hupuRepositoryProvider.overrideWithValue(repo),
        ],
      );
      addTearDown(container.dispose);

      // 启动自动去重
      final initial = container.read(hupuFavouriteBoardsProvider);
      expect(initial.length, 1);
      expect(initial.first.slug, 'lol');

      // 登录后同步远端重复项，仍只保留一个「英雄联盟」
      await container
          .read(hupuAccountProvider.notifier)
          .saveCookieString('u=123456; us=abcdef');
      await container.read(hupuFavouriteBoardsProvider.notifier).syncRemote();
      final afterSync = container.read(hupuFavouriteBoardsProvider);
      expect(afterSync.where((b) => b.name.contains('英雄联盟')).length, 1);
      expect(afterSync.map((b) => b.slug).toList(), ['lol', 'phone']);
    });
  });
}
