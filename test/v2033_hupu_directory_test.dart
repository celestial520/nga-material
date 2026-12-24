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

class _DirectoryStubAdapter implements HttpClientAdapter {
  _DirectoryStubAdapter(this.handler);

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
  group('v2.0.33 Hupu expanded & dynamic board directory', () {
    test('kHupuDefaultBoards contains 31 verified boards across 5 categories', () {
      expect(kHupuDefaultBoards.length, 31);
      final slugs = kHupuDefaultBoards.map((b) => b.slug).toSet();
      expect(slugs.length, 31);
      expect(
        slugs,
        containsAll(<String>[
          'lakers',
          'warriors',
          'rockets',
          'celtics',
          'spurs',
          'all-cba',
          'gear',
          'selfie',
          '4836',
          'pubg',
          'chelsea',
          'f1',
        ]),
      );

      final categories = kHupuDefaultBoards.map((b) => b.category).toSet();
      expect(categories.length, 5);
    });

    test('parseBoardDirectory parses JSON nav trees and filters reserved slugs', () {
      final rawJson = jsonEncode({
        'data': {
          'nav': [
            {
              'name': '篮球',
              'children': [
                {'name': '湖人专区', 'url': 'https://bbs.hupu.com/lakers'},
                {'name': '快船专区', 'url': '/clippers'},
                {'name': '搜索', 'url': '/search'},
                {'name': '登录', 'url': '/login'},
                {'name': '帖子详情', 'url': '/644500123.html'},
              ],
            },
            {
              'name': '足球',
              'list': [
                {'title': '皇马专区', 'slug': 'realmadrid'},
                {'title': '阿森纳专区', 'url': 'https://bbs.hupu.com/arsenal'},
              ],
            },
          ],
        },
      });

      final boards = HupuParser.parseBoardDirectory(rawJson);
      final slugs = boards.map((b) => b.slug).toList();
      expect(slugs, containsAll(<String>['lakers', 'clippers', 'realmadrid', 'arsenal']));
      expect(slugs, isNot(contains('search')));
      expect(slugs, isNot(contains('login')));
      expect(slugs, isNot(contains('644500123.html')));
    });

    test('parseBoardDirectory extracts boards from HTML DOM nav links', () {
      const html = '''
      <html>
        <body>
          <nav>
            <a href="https://bbs.hupu.com/manutd">曼联专区</a>
            <a href="/barcelona">巴萨专区</a>
            <a href="/search">搜索</a>
            <a href="/login">登录</a>
            <a href="/63123456.html">某篇热帖</a>
          </nav>
        </body>
      </html>
      ''';

      final boards = HupuParser.parseBoardDirectory(html);
      final slugs = boards.map((b) => b.slug).toList();
      expect(slugs, containsAll(<String>['manutd', 'barcelona']));
      expect(slugs, isNot(contains('search')));
      expect(slugs, isNot(contains('login')));
    });

    test('HupuBoardDirectoryNotifier merges remote directory and persists cache', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final db = await databaseFactoryMemory.openDatabase(
        'v2033_dir_${DateTime.now().microsecondsSinceEpoch}.db',
      );
      final storage = AppStorage.forTesting(database: db, prefs: prefs);

      final adapter = _DirectoryStubAdapter((options) {
        if (options.uri.path == '/api/v2/nav') {
          return ResponseBody.fromString(
            jsonEncode({
              'data': {
                'nav': [
                  {
                    'name': '足球专区',
                    'children': [
                      {'name': '利物浦专区', 'url': '/liverpool'},
                      {'name': '阿森纳专区', 'url': 'https://bbs.hupu.com/arsenal'},
                    ],
                  },
                ],
              },
            }),
            200,
          );
        }
        return ResponseBody.fromString('', 404);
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

      // 初始立即可用内置 31 个已验证版块
      final initial = container.read(hupuBoardDirectoryProvider);
      expect(initial.length, greaterThanOrEqualTo(31));

      // 手动刷新后合并远端新增版块并写入 SharedPreferences 缓存
      final count = await container.read(hupuBoardDirectoryProvider.notifier).refresh();
      expect(count, greaterThanOrEqualTo(33));

      final refreshedSlugs =
          container.read(hupuBoardDirectoryProvider).map((b) => b.slug).toSet();
      expect(refreshedSlugs, containsAll(<String>['liverpool', 'arsenal', 'lakers']));
      expect(prefs.getString('hupu_board_directory_v1'), isNotNull);
      expect(prefs.getInt('hupu_board_directory_updated_at_v1'), greaterThan(0));
    });
  });
}
