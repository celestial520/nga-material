import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nga_material/data/core/app_database.dart';
import 'package:nga_material/data/hupu/hupu_models.dart';
import 'package:nga_material/data/hupu/hupu_parser.dart';
import 'package:nga_material/data/hupu/hupu_repository.dart';
import 'package:nga_material/data/models/forum.dart';
import 'package:nga_material/data/sources/federated_search_service.dart';
import 'package:nga_material/data/sources/forum_source.dart';
import 'package:nga_material/providers/app_providers.dart';
import 'package:nga_material/ui/pages/forums_page.dart';
import 'package:nga_material/ui/pages/hupu/hupu_topic_detail_page.dart';
import 'package:nga_material/ui/pages/search_page.dart';
import 'package:sembast/sembast_memory.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeHupuRepository extends HupuRepository {
  _FakeHupuRepository() : super(Dio());

  @override
  Future<HupuTopicListPage> fetchBoardTopics(
    String slug, {
    int page = 1,
    String? boardName,
    bool sortByHot = false,
  }) async {
    return const HupuTopicListPage(
          topics: [
            HupuTopic(
              tid: '63000001',
              title: '步行街热榜测试帖',
              author: 'JR_Test',
              boardSlug: 'all-gambia',
              boardName: '步行街热榜',
              replies: 128,
              lights: 42,
              timeText: '10分钟前',
            ),
          ],
          page: 1,
          hasMore: false,
        );
  }

  @override
  Future<HupuTopicDetail> fetchTopicDetail(
    String tid, {
    int page = 1,
    bool forceRefresh = false,
  }) async {
    return HupuTopicDetail(
          tid: tid,
          title: '虎扑测试帖子标题',
          author: '虎扑楼主',
          ipLocation: '上海',
          boardName: '数码区',
          timeText: '2026-12-24 09:00',
          contentHtml: '<p>主贴正文第一行</p><p>第二行内容</p>',
          repliesCount: 2,
          lightsCount: 15,
          page: 1,
          maxPage: 1,
          lights: const [
            HupuReply(
              pid: 'light_1',
              floor: 2,
              author: '亮评老哥',
              ipLocation: '北京',
              timeText: '5分钟前',
              contentHtml: '<p>这是一条高质量亮评</p>',
              lights: 88,
            ),
          ],
          replies: const [
            HupuReply(
              pid: 'reply_1',
              floor: 1,
              author: '沙发JR',
              ipLocation: '广东',
              timeText: '8分钟前',
              contentHtml: '<p>沙发普通回复内容</p>',
              lights: 3,
              quoteAuthor: '虎扑楼主',
              quoteContentHtml: '<p>主贴正文第一行</p>',
            ),
          ],
        );
  }
}

class _FakeSearchAdapter implements ForumSearchAdapter {
  _FakeSearchAdapter({
    required this.source,
    this.items = const [],
    this.hasMore = false,
    this.throwError,
  });

  @override
  final ForumSource source;
  final List<UnifiedTopic> items;
  final bool hasMore;
  final Object? throwError;

  @override
  Future<UnifiedSearchPageResult> searchTopics({
    required String keyword,
    int page = 1,
    bool includeContent = false,
    FederatedSortMode sort = FederatedSortMode.relevance,
  }) async {
    if (throwError != null) throw throwError!;
    return UnifiedSearchPageResult(
      source: source,
      items: items,
      hasMore: hasMore,
    );
  }
}

Future<AppStorage> _createTestStorage() async {
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  final db = await databaseFactoryMemory.openDatabase(
    'v2027_test_${DateTime.now().microsecondsSinceEpoch}.db',
  );
  return AppStorage.forTesting(database: db, prefs: prefs);
}

class _EmptyFavsNotifier extends FavouriteForumsNotifier {
  @override
  Future<List<Forum>> build() async => const <Forum>[];
}

void main() {
  group('HupuParser unit tests', () {
    test('parses board topics from __NEXT_DATA__ JSON', () {
      final payload = jsonEncode({
        'props': {
          'pageProps': {
            'threads': [
              {
                'tid': 62912345,
                'title': '新机体验分享',
                'username': '数码JR',
                'replies': 89,
                'lights': 12,
                'time': '5分钟前',
                'topicName': '数码区',
                'pics': ['//i1.hoopchina.com.cn/test.jpg'],
              },
            ],
          },
        },
      });
      final html =
          '<html><body><script id="__NEXT_DATA__" type="application/json">$payload</script></body></html>';

      final page = HupuParser.parseBoardTopics(
        html,
        boardSlug: 'digital',
        boardName: '数码区',
      );
      expect(page.topics.length, 1);
      final t = page.topics.first;
      expect(t.tid, '62912345');
      expect(t.title, '新机体验分享');
      expect(t.author, '数码JR');
      expect(t.replies, 89);
      expect(t.lights, 12);
      expect(t.hasImage, isTrue);
    });

    test('parses board topics from window.\$\$data JSON', () {
      const html = '''
<html><script>
window.\$\$data = {
  "topic": {
    "threads": [
      {"tid": "77001122", "title": "步行街日常讨论", "author": "老JR", "replies": 45}
    ]
  }
};
</script></html>
''';
      final page = HupuParser.parseBoardTopics(
        html,
        boardSlug: 'bxj',
        boardName: '步行街主干道',
      );
      expect(page.topics.length, 1);
      expect(page.topics.first.tid, '77001122');
      expect(page.topics.first.title, '步行街日常讨论');
      expect(page.topics.first.replies, 45);
    });

    test('parses board topics via HTML DOM fallback', () {
      const html = '''
<html><body>
  <div class="post-item">
    <a href="/88001122.html">HTML兜底解析标题</a>
    <span>33回复</span>
  </div>
</body></html>
''';
      final page = HupuParser.parseBoardTopics(html, boardSlug: 'bxj');
      expect(page.topics.length, 1);
      expect(page.topics.first.tid, '88001122');
      expect(page.topics.first.title, 'HTML兜底解析标题');
      expect(page.topics.first.replies, 33);
    });

    test('parses thread v2 API JSON with lights, replies, and quotes', () {
      final json = <String, dynamic>{
        'data': {
          'totalPage': 3,
          'thread': {
            'tid': '63012345',
            'title': '显卡选购对比',
            'username': '硬件楼主',
            'puid': '1001',
            'ipLocation': '江苏',
            'topicName': '数码区',
            'replies': 52,
            'content':
                '<p>第一段</p><center class="hupu-img"><img data-original="//img.hupu.com/a.jpg"/></center>',
          },
          'lights': [
            {
              'pid': 'l1',
              'floor': 4,
              'username': '懂哥',
              'puid': '2002',
              'lightCount': 66,
              'content': '<p>非常中肯的建议</p>',
            },
          ],
          'replies': [
            {
              'pid': 'r1',
              'floor': 1,
              'username': '硬件楼主',
              'puid': '1001',
              'content': '<p>补充一下预算</p>',
              'quote': {
                'username': '懂哥',
                'content': '<p>非常中肯的建议</p>',
              },
            },
          ],
        },
      };

      final detail = HupuParser.parseThreadApiJson(json, tid: '63012345');
      expect(detail, isNotNull);
      expect(detail!.title, '显卡选购对比');
      expect(detail.maxPage, 3);
      expect(detail.contentHtml, contains('src="https://img.hupu.com/a.jpg"'));
      expect(detail.lights.length, 1);
      expect(detail.lights.first.lights, 66);
      expect(detail.replies.length, 1);
      expect(detail.replies.first.isOp, isTrue);
      expect(detail.replies.first.quoteAuthor, '懂哥');
    });

    test('strips <em> highlights in search HTML and extracts plain text', () {
      final payload = jsonEncode({
        'props': {
          'pageProps': {
            'searchResult': {
              'list': [
                {
                  'tid': '99112233',
                  'title': '<em>极氪</em>001 长途实测',
                  'username': '车友A',
                  'replies': 19,
                },
              ],
            },
          },
        },
      });
      final html =
          '<script id="__NEXT_DATA__" type="application/json">$payload</script>';
      final result = HupuParser.parseSearchHtml(html);
      expect(result.topics.length, 1);
      expect(result.topics.first.title, '极氪001 长途实测');

      final plain = HupuParser.extractPlainText(
        '<p>第一行&nbsp;测试</p><br/><p>第二行</p><script>alert(1)</script>',
      );
      expect(plain, contains('第一行'));
      expect(plain, contains('第二行'));
      expect(plain, isNot(contains('alert')));
    });
  });

  group('FederatedSearchService unit tests', () {
    test('interleaves NGA and Hupu results in relevance mode and isolates errors', () async {
      final ngaAdapter = _FakeSearchAdapter(
        source: ForumSource.nga,
        hasMore: true,
        items: const [
          UnifiedTopic(
            source: ForumSource.nga,
            id: '101',
            title: 'NGA帖子1',
            author: 'A',
            replies: 10,
            postTimestamp: 1700000100,
          ),
          UnifiedTopic(
            source: ForumSource.nga,
            id: '102',
            title: 'NGA帖子2',
            author: 'B',
            replies: 50,
            postTimestamp: 1700000300,
          ),
        ],
      );
      final hupuAdapter = _FakeSearchAdapter(
        source: ForumSource.hupu,
        hasMore: false,
        items: const [
          UnifiedTopic(
            source: ForumSource.hupu,
            id: '201',
            title: '虎扑帖子1',
            author: 'C',
            replies: 80,
            postTimestamp: 1700000200,
          ),
        ],
      );

      final service = FederatedSearchService([ngaAdapter, hupuAdapter]);
      final relevance = await service.search(
        keyword: '测试',
        sources: {ForumSource.nga, ForumSource.hupu},
        sort: FederatedSortMode.relevance,
      );
      expect(
        relevance.items.map((e) => e.uniqueKey).toList(),
        ['nga:101', 'hupu:201', 'nga:102'],
      );
      expect(relevance.hasMore, isTrue);

      final byReplies = await service.search(
        keyword: '测试',
        sources: {ForumSource.nga, ForumSource.hupu},
        sort: FederatedSortMode.replies,
      );
      expect(
        byReplies.items.map((e) => e.uniqueKey).toList(),
        ['hupu:201', 'nga:102', 'nga:101'],
      );

      final failingService = FederatedSearchService([
        ngaAdapter,
        _FakeSearchAdapter(
          source: ForumSource.hupu,
          throwError: Exception('虎扑风控'),
        ),
      ]);
      final partial = await failingService.search(
        keyword: '测试',
        sources: {ForumSource.nga, ForumSource.hupu},
      );
      expect(partial.items.length, 2);
      expect(partial.errorsBySource.containsKey(ForumSource.hupu), isTrue);
    });
  });

  group('Widget integration tests', () {
    testWidgets('ForumsPage switches cleanly between NGA and Hupu', (
      tester,
    ) async {
      final storage = await _createTestStorage();
      final fakeHupu = _FakeHupuRepository();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appStorageProvider.overrideWithValue(storage),
            favouriteForumsProvider.overrideWith(_EmptyFavsNotifier.new),
            hupuRepositoryProvider.overrideWithValue(fakeHupu),
          ],
          child: const MaterialApp(
            home: ForumsPage(enableNetworkIcons: false),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 默认展示 NGA
      expect(find.text('我的收藏'), findsOneWidget);
      expect(find.text('全部版块'), findsOneWidget);

      // 点击顶部「虎扑」切换器
      await tester.tap(find.text('虎扑'));
      await tester.pumpAndSettle();

      expect(find.text('我的收藏'), findsOneWidget);
      expect(find.text('全部版块'), findsOneWidget);
      expect(find.text('步行街热榜'), findsOneWidget);
    });

    testWidgets('HupuTopicDetailPage renders OP, lights, SelectionArea, and copies text', (
      tester,
    ) async {
      final storage = await _createTestStorage();
      final fakeHupu = _FakeHupuRepository();

      String? copied;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            copied = (call.arguments as Map)['text'] as String?;
          }
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appStorageProvider.overrideWithValue(storage),
            hupuRepositoryProvider.overrideWithValue(fakeHupu),
          ],
          child: const MaterialApp(
            home: HupuTopicDetailPage(tid: '63000001'),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('虎扑测试帖子标题'), findsOneWidget);
      expect(find.text('亮了 (1)'), findsOneWidget);
      expect(find.text('全部回复 (1)'), findsOneWidget);
      expect(find.byType(SelectionArea), findsWidgets);

      await tester.tap(find.byTooltip('帖子选项'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('复制主贴正文'));
      await tester.pumpAndSettle();
      expect(copied, contains('虎扑测试帖子标题'));
      expect(copied, contains('主贴正文第一行'));
    });

    testWidgets('SearchPage runs federated search and displays source badges', (
      tester,
    ) async {
      final storage = await _createTestStorage();
      final fakeService = FederatedSearchService([
        _FakeSearchAdapter(
          source: ForumSource.nga,
          items: const [
            UnifiedTopic(
              source: ForumSource.nga,
              id: '5001',
              title: 'NGA 聚合搜索命中',
              author: 'NGA用户',
              replies: 20,
            ),
          ],
        ),
        _FakeSearchAdapter(
          source: ForumSource.hupu,
          items: const [
            UnifiedTopic(
              source: ForumSource.hupu,
              id: '6001',
              title: '虎扑聚合搜索命中',
              author: '虎扑用户',
              replies: 35,
              boardName: '数码区',
            ),
          ],
        ),
      ]);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appStorageProvider.overrideWithValue(storage),
            federatedSearchServiceProvider.overrideWithValue(fakeService),
          ],
          child: const MaterialApp(home: SearchPage()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('聚合搜索'), findsOneWidget);
      await tester.enterText(find.byType(SearchBar), '测试关键词');
      await tester.tap(find.byTooltip('搜索'));
      await tester.pumpAndSettle();

      // 默认仅搜 NGA，手动切换到「NGA+虎扑」后才聚合展示双站结果
      expect(find.text('NGA 聚合搜索命中'), findsOneWidget);
      expect(find.text('虎扑聚合搜索命中'), findsNothing);

      await tester.tap(find.text('NGA+虎扑'));
      await tester.pumpAndSettle();

      expect(find.text('NGA 聚合搜索命中'), findsOneWidget);
      expect(find.text('虎扑聚合搜索命中'), findsOneWidget);
    });
  });
}
