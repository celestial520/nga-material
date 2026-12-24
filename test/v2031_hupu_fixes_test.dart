import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nga_material/data/hupu/hupu_models.dart';
import 'package:nga_material/data/hupu/hupu_parser.dart';
import 'package:nga_material/data/hupu/hupu_repository.dart';
import 'package:nga_material/data/core/app_database.dart';
import 'package:nga_material/providers/app_providers.dart';
import 'package:nga_material/ui/pages/hupu/hupu_login_page.dart';
import 'package:sembast/sembast_memory.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _StubAdapter implements HttpClientAdapter {
  _StubAdapter(this.handler);

  final ResponseBody Function(RequestOptions options) handler;
  final List<RequestOptions> requests = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    return handler(options);
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  group('v2.0.31 Hupu Login UA & Captcha Compatibility', () {
    test('sanitizeHupuWebViewUserAgent preserves real Chromium version and strips wv', () {
      const raw =
          'Mozilla/5.0 (Linux; Android 15; PKB110 Build/AP3A.240905.015.A2; wv) '
          'AppleWebKit/537.36 (KHTML, like Gecko) Version/4.0 '
          'Chrome/136.0.7103.60 Mobile Safari/537.36';

      final mobileUa = sanitizeHupuWebViewUserAgent(raw, desktop: false);
      expect(mobileUa, isNot(contains('; wv')));
      expect(mobileUa, isNot(contains('Version/4.0')));
      expect(mobileUa, contains('Android 15; PKB110'));
      expect(mobileUa, contains('Chrome/136.0.7103.60'));

      final desktopUa = sanitizeHupuWebViewUserAgent(raw, desktop: true);
      expect(desktopUa, contains('Windows NT 10.0; Win64; x64'));
      expect(desktopUa, contains('Chrome/136.0.7103.60'));
      expect(desktopUa, isNot(contains('Mobile')));
    });

    test('sanitizeHupuWebViewUserAgent handles empty UA gracefully', () {
      expect(
        sanitizeHupuWebViewUserAgent('', desktop: false),
        HupuRepository.mobileUserAgent,
      );
      expect(
        sanitizeHupuWebViewUserAgent('', desktop: true),
        contains('Chrome/131.0.0.0'),
      );
    });
  });

  group('v2.0.31 Hupu Board Slugs, Auto-Migration & Desktop SSR Parsing', () {
    test('kHupuDefaultBoards uses verified slugs and migrates legacy broken slugs', () {
      final slugs = kHupuDefaultBoards.map((b) => b.slug).toSet();
      expect(slugs, containsAll(<String>['ent', 'game', 'vote', 'topic', 'history', 'all-nba', 'all-soccer', 'dota2']));
      expect(slugs, isNot(contains('movie')));
      expect(slugs, isNot(contains('pcgames')));
      expect(slugs, isNot(contains('soccer')));
      expect(slugs, isNot(contains('job')));

      expect(normalizeHupuBoardSlug('movie'), 'ent');
      expect(normalizeHupuBoardSlug('PCGAMES'), 'game');
      expect(normalizeHupuBoardSlug('nba'), 'vote');
      expect(normalizeHupuBoardSlug('soccer'), 'topic');
      expect(normalizeHupuBoardSlug('job'), 'history');
      expect(normalizeHupuBoardSlug('digital'), 'digital');

      final migrated = migrateHupuBoards(const [
        HupuBoard(slug: 'all-gambia', name: '步行街热榜', category: '热门精选'),
        HupuBoard(slug: 'movie', name: '影视区', category: '数码与生活'),
        HupuBoard(slug: 'ent', name: '影视区', category: '数码与生活'),
        HupuBoard(slug: 'pcgames', name: '单机主机', category: '游戏电竞'),
      ]);
      expect(migrated.changed, isTrue);
      expect(
        migrated.boards.map((b) => b.slug).toList(),
        ['all-gambia', 'ent', 'game'],
      );
    });

    test('HupuFavouriteBoardsNotifier auto-heals persisted legacy broken slugs', () async {
      final legacyPersisted = json.encode([
        const HupuBoard(slug: 'all-gambia', name: '步行街热榜', category: '热门精选').toJson(),
        const HupuBoard(slug: 'movie', name: '影视区', category: '数码与生活').toJson(),
        const HupuBoard(slug: 'nba', name: '湿乎乎的话题', category: '体育竞技').toJson(),
      ]);
      SharedPreferences.setMockInitialValues({
        'hupu_favourite_boards_v1': legacyPersisted,
      });
      final prefs = await SharedPreferences.getInstance();
      final db = await databaseFactoryMemory.openDatabase(
        'v2031_migrate_${DateTime.now().microsecondsSinceEpoch}.db',
      );
      final storage = AppStorage.forTesting(database: db, prefs: prefs);

      final container = ProviderContainer(
        overrides: [appStorageProvider.overrideWithValue(storage)],
      );
      addTearDown(container.dispose);

      final boards = container.read(hupuFavouriteBoardsProvider);
      expect(boards.map((b) => b.slug).toList(), ['all-gambia', 'ent', 'vote']);
      expect(boards[1].name, '影视区');
      expect(boards[2].name, '湿乎乎的话题');
    });

    test('HupuRepository.fetchBoardTopics migrates legacy slug, uses desktop UA, and falls back to -hot', () async {
      const sampleDesktopHtml = '''
      <html><body>
        <div class="bbs-sl-web-post-layout">
          <div class="post-title"><a class="p-title" href="/644499999.html">2026年最佳电影盘点</a></div>
          <div class="post-auth">影迷老王</div>
          <div class="post-datum">128 / 9500</div>
          <div class="post-time">10分钟前</div>
        </div>
      </body></html>
      ''';

      final adapter = _StubAdapter((options) {
        if (options.uri.path == '/ent') {
          return ResponseBody.fromString(sampleDesktopHtml, 200);
        }
        if (options.uri.path == '/love') {
          return ResponseBody.fromString('<html><body>empty</body></html>', 200);
        }
        if (options.uri.path == '/love-hot') {
          return ResponseBody.fromString(sampleDesktopHtml, 200);
        }
        return ResponseBody.fromString('', 404);
      });

      final dio = HupuRepository.createDefaultDio()..httpClientAdapter = adapter;
      final repo = HupuRepository(dio);

      final entPage = await repo.fetchBoardTopics('movie', boardName: '影视区');
      expect(entPage.topics, hasLength(1));
      expect(entPage.topics.first.tid, '644499999');
      expect(entPage.topics.first.title, '2026年最佳电影盘点');
      expect(entPage.topics.first.author, '影迷老王');
      expect(entPage.topics.first.replies, 128);
      expect(entPage.topics.first.timeText, '10分钟前');
      expect(entPage.topics.first.boardSlug, 'ent');
      expect(adapter.requests.first.uri.toString(), 'https://bbs.hupu.com/ent');
      expect(
        adapter.requests.first.headers['User-Agent'],
        HupuRepository.desktopUserAgent,
      );

      final lovePage = await repo.fetchBoardTopics('love', boardName: '恋爱区');
      expect(lovePage.topics, hasLength(1));
      expect(
        adapter.requests.any((r) => r.uri.toString() == 'https://bbs.hupu.com/love-hot'),
        isTrue,
      );
    });

    test('HupuParser.parseBoardTopics extracts desktop DOM metadata cleanly', () {
      const html = '''
      <ul class="bbs-sl-web-post">
        <li class="bbs-sl-web-post-body">
          <div class="post-title"><a class="p-title" href="/644500123.html">桌面SSR解析测试帖</a></div>
          <span class="post-auth">步行街JR</span>
          <span class="post-datum">42 / 1200</span>
          <span class="post-time">刚刚</span>
        </li>
      </ul>
      ''';
      final page = HupuParser.parseBoardTopics(
        html,
        boardSlug: 'ent',
        boardName: '影视区',
      );
      expect(page.topics, hasLength(1));
      expect(page.topics.first.author, '步行街JR');
      expect(page.topics.first.replies, 42);
      expect(page.topics.first.timeText, '刚刚');
    });
  });
}
