import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nga_material/data/core/app_database.dart';
import 'package:nga_material/data/hupu/hupu_models.dart';
import 'package:nga_material/data/hupu/hupu_repository.dart';
import 'package:nga_material/data/sources/forum_source.dart';
import 'package:nga_material/providers/app_providers.dart';
import 'package:nga_material/ui/pages/hupu/hupu_board_page.dart';
import 'package:nga_material/ui/pages/hupu/hupu_topic_detail_page.dart';
import 'package:nga_material/ui/pages/hupu/hupu_tree_tile.dart';
import 'package:nga_material/ui/pages/search_page.dart';
import 'package:nga_material/ui/pages/share_card_page.dart';
import 'package:sembast/sembast_memory.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _StubHupuAdapter implements HttpClientAdapter {
  _StubHupuAdapter(this.handler);

  final Future<ResponseBody> Function(RequestOptions options) handler;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) => handler(options);

  @override
  void close({bool force = false}) {}
}

class _FakeHupuRepo extends HupuRepository {
  _FakeHupuRepo({
    this.detail,
    this.topics = const [],
  }) : super(Dio());

  final HupuTopicDetail? detail;
  final List<HupuTopic> topics;
  bool? lastSortByHot;

  @override
  Future<HupuTopicListPage> fetchBoardTopics(
    String slug, {
    int page = 1,
    String? boardName,
    bool sortByHot = false,
  }) async {
    lastSortByHot = sortByHot;
    return HupuTopicListPage(topics: topics, page: page, hasMore: false);
  }

  @override
  Future<HupuTopicDetail> fetchTopicDetail(
    String tid, {
    int page = 1,
    bool forceRefresh = false,
  }) async {
    return detail!;
  }
}

void main() {
  group('v2.0.36 Hupu full NGA parity', () {
    test('HupuRepository.fetchBoardTopics requests -hot slug first when sortByHot is true', () async {
      final requestedUrls = <String>[];
      final dio = Dio();
      dio.httpClientAdapter = _StubHupuAdapter((options) async {
        requestedUrls.add(options.uri.toString());
        final html =
            '<html><body><a href="/63990001.html">热门讨论贴</a></body></html>';
        return ResponseBody.fromBytes(
          utf8.encode(html),
          200,
          headers: {
            Headers.contentTypeHeader: ['text/html; charset=utf-8'],
          },
        );
      });

      final repo = HupuRepository(dio);
      final page = await repo.fetchBoardTopics('digital', sortByHot: true);
      expect(requestedUrls.first, 'https://bbs.hupu.com/digital-hot');
      expect(page.topics, hasLength(1));
    });

    testWidgets(
      'HupuBoardPage supports hot sort toggle, blockMatcher filtering, and long-press sheet',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        final prefs = await SharedPreferences.getInstance();
        final db = await databaseFactoryMemory.openDatabase('v2036_board.db');
        final storage = AppStorage.forTesting(database: db, prefs: prefs);
        addTearDown(() => db.close());

        final repo = _FakeHupuRepo(
          topics: const [
            HupuTopic(
              tid: '1001',
              title: '正常数码评测贴',
              author: '老王',
              replies: 20,
              boardName: '数码区',
            ),
            HupuTopic(
              tid: '1002',
              title: '包含屏蔽广告词的帖子',
              author: '广告号',
              replies: 3,
              boardName: '数码区',
            ),
          ],
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              appStorageProvider.overrideWithValue(storage),
              hupuRepositoryProvider.overrideWithValue(repo),
            ],
            child: const MaterialApp(
              home: HupuBoardPage(slug: 'digital', title: '数码区'),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('正常数码评测贴'), findsOneWidget);
        expect(find.text('包含屏蔽广告词的帖子'), findsOneWidget);

        // 切换热门排序
        await tester.tap(find.byTooltip('切换为热门帖子'));
        await tester.pumpAndSettle();
        expect(repo.lastSortByHot, isTrue);
        expect(find.text('虎扑 · 数码区（热门）'), findsOneWidget);

        // 长按帖子弹出快捷操作并屏蔽作者
        await tester.longPress(find.text('包含屏蔽广告词的帖子'));
        await tester.pumpAndSettle();
        expect(find.text('复制帖子链接'), findsOneWidget);
        expect(find.text('屏蔽作者「广告号」'), findsOneWidget);
        await tester.tap(find.text('屏蔽作者「广告号」'));
        await tester.pumpAndSettle();

        // 被屏蔽作者的帖子立即消失
        expect(find.text('包含屏蔽广告词的帖子'), findsNothing);
        expect(find.text('正常数码评测贴'), findsOneWidget);
      },
    );

    testWidgets(
      'HupuTopicDetailPage renders floating pager bar, supports only-author filter, blockMatcher, and ShareCardPage',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        final prefs = await SharedPreferences.getInstance();
        final db = await databaseFactoryMemory.openDatabase('v2036_detail.db');
        final storage = AppStorage.forTesting(database: db, prefs: prefs);
        addTearDown(() => db.close());

        final detail = HupuTopicDetail(
          tid: '88888',
          title: '虎扑全面对标测试贴',
          author: '楼主大大',
          contentHtml: '<p>主贴内容测试</p>',
          boardName: '数码区',
          lightsCount: 15,
          page: 1,
          maxPage: 3,
          lights: const [
            HupuReply(
              pid: '1',
              floor: 1,
              author: '热评哥',
              lights: 99,
              contentHtml: '<p>这是一条高亮回复</p>',
            ),
          ],
          replies: const [
            HupuReply(
              pid: '1',
              floor: 1,
              author: '热评哥',
              lights: 99,
              contentHtml: '<p>这是一条高亮回复</p>',
            ),
            HupuReply(
              pid: '2',
              floor: 2,
              author: '普通水友',
              lights: 2,
              contentHtml: '<p>普通讨论内容</p>',
            ),
          ],
        );
        final repo = _FakeHupuRepo(detail: detail);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              appStorageProvider.overrideWithValue(storage),
              hupuRepositoryProvider.overrideWithValue(repo),
            ],
            child: const MaterialApp(
              home: HupuTopicDetailPage(tid: '88888'),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // 悬浮翻页胶囊底栏显示页码 1 / 3
        expect(find.text('1 / 3'), findsOneWidget);
        expect(find.byTooltip('上一页'), findsOneWidget);
        expect(find.byTooltip('下一页'), findsOneWidget);

        // 滚动并点击「普通水友」弹出只看此人菜单并过滤
        await tester.scrollUntilVisible(
          find.text('普通水友'),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('普通水友').first);
        await tester.pumpAndSettle();
        expect(find.text('只看此人'), findsOneWidget);
        await tester.tap(find.text('只看此人'));
        await tester.pumpAndSettle();
        expect(find.text('只看：普通水友'), findsOneWidget);
        expect(find.text('全部回复 (1)'), findsOneWidget);

        // 通过底部快捷操作菜单生成主楼卡片进入 ShareCardPage
        await tester.tap(find.byTooltip('快捷操作'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('生成主楼卡片'));
        await tester.pumpAndSettle();
        expect(find.byType(ShareCardPage), findsOneWidget);
        expect(find.text('虎扑全面对标测试贴'), findsOneWidget);
      },
    );

    testWidgets(
      'HupuImageGalleryPage switches grid/byFloor modes and filters onlyOp',
      (tester) async {
        await tester.pumpWidget(
          const ProviderScope(
            child: MaterialApp(
              home: HupuImageGalleryPage(
                title: '图集测试',
                opAuthor: '楼主A',
                images: [
                  HupuImageItem(
                    url: 'https://example.com/1.jpg',
                    author: '楼主A',
                    floorLabel: '主贴',
                  ),
                  HupuImageItem(
                    url: 'https://example.com/2.jpg',
                    author: '路人B',
                    floorLabel: '#2',
                    pid: '200',
                  ),
                ],
              ),
            ),
          ),
        );
        await tester.pump();

        expect(find.text('全贴图集 (2)'), findsOneWidget);
        expect(find.text('平铺'), findsOneWidget);
        expect(find.text('按楼层'), findsOneWidget);
        expect(find.text('只看楼主'), findsOneWidget);

        await tester.tap(find.text('只看楼主'));
        await tester.pump();
        expect(find.text('全贴图集 (1)'), findsOneWidget);

        await tester.tap(find.text('按楼层'));
        await tester.pump();
        expect(find.text('主贴 · 楼主A (1)'), findsOneWidget);
      },
    );

    testWidgets(
      'SearchPage honors initialSource=ForumSource.hupu',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        final prefs = await SharedPreferences.getInstance();
        final db = await databaseFactoryMemory.openDatabase('v2036_search.db');
        final storage = AppStorage.forTesting(database: db, prefs: prefs);
        addTearDown(() => db.close());

        await tester.pumpWidget(
          ProviderScope(
            overrides: [appStorageProvider.overrideWithValue(storage)],
            child: const MaterialApp(
              home: SearchPage(initialSource: ForumSource.hupu),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final chip = tester.widget<ChoiceChip>(
          find.widgetWithText(ChoiceChip, '虎扑'),
        );
        expect(chip.selected, isTrue);
      },
    );
  });
}
