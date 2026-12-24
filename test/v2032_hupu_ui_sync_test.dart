import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nga_material/data/core/app_database.dart';
import 'package:nga_material/data/hupu/hupu_parser.dart';
import 'package:nga_material/data/hupu/hupu_repository.dart';
import 'package:nga_material/providers/app_providers.dart';
import 'package:sembast/sembast_memory.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _SyncStubAdapter implements HttpClientAdapter {
  _SyncStubAdapter(this.handler);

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
  group('v2.0.32 Hupu parser cleanup & followed boards sync', () {
    test('ignores PHP serialized attr string as ipLocation and parses userInfo nickName', () {
      final detail = HupuParser.parseThreadApiJson(
        {
          'data': {
            'thread': {
              'tid': '644500888',
              'title': '测试过滤 PHP attr 乱码',
              'content': '<p>主贴内容</p>',
              'userInfo': {'nickName': '真实楼主昵称'},
              'attr': 'a:2:{s:6:"source";s:3:"app";s:12:"audit_status";i:1;}',
            },
            'replies': [
              {
                'pid': '101',
                'floor': 1,
                'author_name': '真实回复者',
                'content': '<p>楼层回复</p>',
                'attr': 'a:2:{s:6:"source";s:3:"app";s:12:"audit_status";i:1;}',
              },
              {
                'pid': '102',
                'floor': 2,
                'user_name': '山东老铁',
                'content': '<p>带干净IP的回复</p>',
                'ip_location': '山东',
              },
            ],
          },
        },
        tid: '644500888',
      );

      expect(detail, isNotNull);
      expect(detail!.author, '真实楼主昵称');
      expect(detail.ipLocation, isNull);
      expect(detail.replies, hasLength(2));
      expect(detail.replies[0].author, '真实回复者');
      expect(detail.replies[0].ipLocation, isNull);
      expect(detail.replies[1].author, '山东老铁');
      expect(detail.replies[1].ipLocation, '山东');
    });

    test('parseFollowedBoards extracts user followed boards from nav JSON and SSR data', () {
      final jsonRaw = jsonEncode({
        'data': {
          'myTopic': [
            {'name': '英雄联盟', 'url': 'https://bbs.hupu.com/lol'},
            {'name': '影视区', 'url': '/movie'},
            {'name': 'F1赛车场', 'slug': 'f1'},
          ],
        },
      });
      final boards = HupuParser.parseFollowedBoards(jsonRaw);
      expect(boards.map((b) => b.slug).toList(), ['lol', 'ent', 'f1']);
      expect(boards[1].name, '影视区');
      expect(boards[2].name, 'F1赛车场');
    });

    test('HupuFavouriteBoardsNotifier.syncRemote merges followed boards when logged in', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final db = await databaseFactoryMemory.openDatabase(
        'v2032_sync_${DateTime.now().microsecondsSinceEpoch}.db',
      );
      final storage = AppStorage.forTesting(database: db, prefs: prefs);

      final adapter = _SyncStubAdapter((options) {
        if (options.uri.path == '/api/v2/nav') {
          return ResponseBody.fromString(
            jsonEncode({
              'data': {
                'myTopic': [
                  {'name': '汽车区', 'url': '/cars'},
                  {'name': 'F1赛车', 'slug': 'f1'},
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

      // 未登录时跳过同步
      expect(
        await container.read(hupuFavouriteBoardsProvider.notifier).syncRemote(),
        0,
      );

      // 登录后自动同步并合并到「我的收藏」顶部
      await container
          .read(hupuAccountProvider.notifier)
          .saveCookieString('u=123456; us=abcdef');
      final synced = await container
          .read(hupuFavouriteBoardsProvider.notifier)
          .syncRemote();
      expect(synced, 2);
      final favs = container.read(hupuFavouriteBoardsProvider);
      expect(favs.first.slug, 'cars');
      expect(favs[1].slug, 'f1');
    });
  });
}
