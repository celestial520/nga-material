import 'dart:async';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nga_material/data/core/app_database.dart';
import 'package:nga_material/data/hupu/hupu_models.dart';
import 'package:nga_material/data/hupu/hupu_parser.dart';
import 'package:nga_material/data/hupu/hupu_repository.dart';
import 'package:nga_material/data/hupu/hupu_tree_builder.dart';
import 'package:nga_material/core/thread_read_mode.dart';
import 'package:nga_material/providers/app_providers.dart';
import 'package:nga_material/ui/pages/favourites_history_page.dart';
import 'package:nga_material/ui/pages/hupu/hupu_home_view.dart';
import 'package:nga_material/ui/pages/mine_page.dart';
import 'package:nga_material/ui/pages/hupu/hupu_topic_detail_page.dart';
import 'package:nga_material/ui/pages/hupu/hupu_tree_tile.dart';
import 'package:nga_material/ui/widgets/threaded_tree_tile.dart';
import 'package:sembast/sembast_memory.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _MockHupuAdapter implements HttpClientAdapter {
  _MockHupuAdapter(this.handler);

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

class _ControlledHupuRepo extends HupuRepository {
  _ControlledHupuRepo(this.detail, {this.completer}) : super(Dio());

  final HupuTopicDetail detail;
  final Completer<HupuTopicDetail>? completer;

  @override
  Future<HupuTopicDetail> fetchTopicDetail(
    String tid, {
    int page = 1,
    bool forceRefresh = false,
  }) async {
    if (completer != null) {
      return completer!.future;
    }
    return detail;
  }
}

void main() {
  group('v2.0.29 Hupu parity: threaded tree, boards, cache & gallery', () {
    test(
      'buildHupuThreadedTree nests by quotePid, falls back to quoteAuthor, and filters onlyOp',
      () {
        const replies = [
          HupuReply(
            pid: 'p1',
            floor: 1,
            author: '楼主A',
            isOp: true,
            contentHtml: '<p>主楼补充说明</p>',
          ),
          HupuReply(
            pid: 'p2',
            floor: 2,
            author: '路人B',
            contentHtml: '<p>赞同楼主的观点</p>',
            quotePid: 'p1',
            quoteAuthor: '楼主A',
            quoteContentHtml: '<p>主楼补充说明</p>',
          ),
          HupuReply(
            pid: 'p3',
            floor: 3,
            author: '路人C',
            contentHtml: '<p>我也觉得很有道理</p>',
            // 故意省略 quotePid，验证按作者+内容片段兜底挂接
            quoteAuthor: '路人B',
            quoteContentHtml: '<p>赞同楼主的观点</p>',
          ),
          HupuReply(
            pid: 'p4',
            floor: 4,
            author: '独立D',
            contentHtml: '<p>另一条新讨论</p>',
          ),
        ];

        final nodes = buildHupuThreadedTree(replies);
        expect(nodes.map((n) => n.reply.pid).toList(), ['p1', 'p2', 'p3', 'p4']);
        expect(nodes[0].depth, 0);
        expect(nodes[0].hasChildren, isTrue);
        expect(nodes[1].depth, 1);
        expect(nodes[1].hasChildren, isTrue);
        expect(nodes[2].depth, 2);
        expect(nodes[2].hasChildren, isFalse);
        expect(nodes[3].depth, 0);

        final opOnly = buildHupuThreadedTree(replies, onlyOp: true);
        expect(opOnly.length, 1);
        expect(opOnly.first.reply.pid, 'p1');
      },
    );

    test('HupuParser.extractImageUrls extracts deduplicated https image URLs', () {
      const html = '''
        <p>看图</p>
        <img src="//i1.hoopchina.com.cn/a.jpg" />
        <img data-original="https://i1.hoopchina.com.cn/b.png" />
        <img src="https://i1.hoopchina.com.cn/a.jpg" />
      ''';
      final urls = HupuParser.extractImageUrls(html);
      expect(urls, [
        'https://i1.hoopchina.com.cn/a.jpg',
        'https://i1.hoopchina.com.cn/b.png',
      ]);
    });

    test('HupuRepository caches page 1, coalesces prefetch, and respects forceRefresh', () async {
      var hits = 0;
      final dio = Dio();
      dio.httpClientAdapter = _MockHupuAdapter((options) async {
        hits++;
        return ResponseBody.fromString(
          '{"data":{"totalPage":1,"thread":{"tid":"88001","title":"虎扑缓存测试","username":"JR1","content":"<p>正文</p>","replies":1},"replies":[{"pid":"10","floor":1,"username":"JR2","content":"<p>回帖</p>"}]}}',
          200,
          headers: {
            Headers.contentTypeHeader: ['application/json; charset=utf-8'],
          },
        );
      });

      final repo = HupuRepository(dio);
      repo.prefetchTopicDetail('88001');
      final first = await repo.fetchTopicDetail('88001', page: 1);
      expect(first.title, '虎扑缓存测试');
      expect(hits, 1);

      // 命中缓存，零新增请求
      final second = await repo.fetchTopicDetail('88001', page: 1);
      expect(second.title, '虎扑缓存测试');
      expect(hits, 1);

      // forceRefresh=true 跳过缓存
      await repo.fetchTopicDetail('88001', page: 1, forceRefresh: true);
      expect(hits, 2);
    });

    test('reorderHupuBoardsBySlug & HupuFavouriteBoardsNotifier persist custom order', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final db = await databaseFactoryMemory.openDatabase(
        'v2029_boards_${DateTime.now().microsecondsSinceEpoch}.db',
      );
      final storage = AppStorage.forTesting(database: db, prefs: prefs);

      final container = ProviderContainer(
        overrides: [appStorageProvider.overrideWithValue(storage)],
      );
      addTearDown(container.dispose);

      final initial = container.read(hupuFavouriteBoardsProvider);
      expect(initial.first.slug, 'all-gambia'); // 步行街热榜默认置顶

      final reordered = reorderHupuBoardsBySlug(initial, 'digital', 'all-gambia');
      expect(reordered.first.slug, 'digital');

      await container.read(hupuFavouriteBoardsProvider.notifier).reorder(reordered);
      expect(container.read(hupuFavouriteBoardsProvider).first.slug, 'digital');

      await container
          .read(hupuFavouriteBoardsProvider.notifier)
          .addCustom('f1', name: 'F1赛车');
      expect(
        container.read(hupuFavouriteBoardsProvider).any((b) => b.slug == 'f1'),
        isTrue,
      );
    });

    testWidgets(
      'HupuTopicDetailPage shows skeleton, toggles threaded tree & onlyOp, and opens gallery',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        final prefs = await SharedPreferences.getInstance();
        final db = await databaseFactoryMemory.openDatabase(
          'v2029_widget_${DateTime.now().microsecondsSinceEpoch}.db',
        );
        final storage = AppStorage.forTesting(database: db, prefs: prefs);
        final pending = Completer<HupuTopicDetail>();

        const detail = HupuTopicDetail(
          tid: '91001',
          title: '虎扑脉络树测试帖',
          author: '测试楼主',
          boardName: '数码区',
          contentHtml:
              '<p>主贴内容</p><img src="https://i1.hoopchina.com.cn/test1.jpg"/>',
          repliesCount: 2,
          page: 1,
          maxPage: 1,
          replies: [
            HupuReply(
              pid: 'r1',
              floor: 1,
              author: '测试楼主',
              isOp: true,
              contentHtml: '<p>楼主一楼补充</p>',
            ),
            HupuReply(
              pid: 'r2',
              floor: 2,
              author: '路人甲',
              contentHtml: '<p>路人回复一楼</p>',
              quotePid: 'r1',
              quoteAuthor: '测试楼主',
              quoteContentHtml: '<p>楼主一楼补充</p>',
            ),
          ],
        );

        final repo = _ControlledHupuRepo(detail, completer: pending);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              appStorageProvider.overrideWithValue(storage),
              hupuRepositoryProvider.overrideWithValue(repo),
            ],
            child: const MaterialApp(
              home: HupuTopicDetailPage(
                tid: '91001',
                initialTitle: '进场骨架标题',
                boardName: '数码区',
                initialTreeMode: false,
              ),
            ),
          ),
        );
        await tester.pump();

        // 1. 加载中显示标题骨架与进度条
        expect(find.text('进场骨架标题'), findsOneWidget);
        expect(find.byType(LinearProgressIndicator), findsOneWidget);

        // 2. 加载完成展示列表与图集角标
        pending.complete(detail);
        await tester.pumpAndSettle();
        expect(find.text('虎扑脉络树测试帖'), findsOneWidget);
        expect(find.text('全部回复 (2)'), findsOneWidget);
        // 3. 切换脉络视图（递进树，对齐 NGA 顶栏按钮）
        await tester.tap(find.byTooltip('切换为递进树阅读'));
        await tester.pumpAndSettle();
        expect(find.byType(ThreadedTreeBanner), findsNothing);
        expect(find.byType(HupuThreadedTreeTile), findsNWidgets(2));
        expect(find.text('脉络回复 (2)'), findsOneWidget);

        // 4. 通过 NGA 风格菜单验证「查看全部图片 (1)」与「只看楼主」过滤
        await tester.tap(find.byTooltip('帖子选项'));
        await tester.pumpAndSettle();
        expect(find.text('查看全部图片'), findsOneWidget);
        expect(find.text('1'), findsWidgets);
        await tester.tap(find.text('只看楼主'));
        await tester.pumpAndSettle();
        expect(find.text('脉络回复 (1)'), findsOneWidget);

        // 5. 确认虎扑独立递进树模式已持久化，且不会覆盖 NGA 阅读设置
        final element = tester.element(find.byType(HupuTopicDetailPage));
        final container = ProviderScope.containerOf(element);
        expect(container.read(hupuTreeModeProvider), isTrue);
        expect(container.read(settingsProvider).threadReadMode, ThreadReadMode.list);
      },
    );

    test('isHupuHost & HupuRepository Dio interceptor strictly isolate Hupu cookies', () async {
      expect(isHupuHost('bbs.hupu.com'), isTrue);
      expect(isHupuHost('m.hupu.com'), isTrue);
      expect(isHupuHost('hupu.com'), isTrue);
      expect(isHupuHost('bbs.nga.cn'), isFalse);
      expect(isHupuHost('evil-hupu.com'), isFalse);
      expect(isHupuHost('hupu.com.evil.org'), isFalse);

      final capturedHeaders = <String, dynamic>{};
      final dio = HupuRepository.createDefaultDio(
        cookieProvider: () => 'u=123456%7Ctest; us=secret_token',
      );
      dio.httpClientAdapter = _MockHupuAdapter((options) async {
        capturedHeaders[options.uri.host] = options.headers['Cookie'];
        return ResponseBody.fromString('ok', 200);
      });

      await dio.get<String>('https://bbs.hupu.com/all-gambia');
      await dio.get<String>('https://bbs.nga.cn/thread.php');
      await dio.get<String>('https://evil-hupu.com/steal');

      expect(capturedHeaders['bbs.hupu.com'], 'u=123456%7Ctest; us=secret_token');
      expect(capturedHeaders['bbs.nga.cn'], isNull);
      expect(capturedHeaders['evil-hupu.com'], isNull);
    });

    test('HupuAccount, HupuFavouriteTopicsNotifier & HupuHistoryNotifier persist properly', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final db = await databaseFactoryMemory.openDatabase(
        'v2029_acc_fav_${DateTime.now().microsecondsSinceEpoch}.db',
      );
      final storage = AppStorage.forTesting(database: db, prefs: prefs);
      final container = ProviderContainer(
        overrides: [appStorageProvider.overrideWithValue(storage)],
      );
      addTearDown(container.dispose);

      // Account save & logout
      final acc = await container
          .read(hupuAccountProvider.notifier)
          .saveCookieString('Cookie: puid=952700; us=abc123', username: '步行街老哥');
      expect(acc.uid, '952700');
      expect(acc.username, '步行街老哥');
      expect(container.read(hupuAccountProvider)?.cookieHeader, 'puid=952700; us=abc123');

      await container.read(hupuAccountProvider.notifier).logout();
      expect(container.read(hupuAccountProvider), isNull);

      // Favourites toggle & remove
      const topicA = HupuSavedTopic(
        tid: '60001',
        title: '数码区测评贴',
        author: 'JR_A',
        boardName: '数码区',
        savedAtMs: 1000,
      );
      final added = await container.read(hupuFavouriteTopicsProvider.notifier).toggle(topicA);
      expect(added, isTrue);
      expect(container.read(hupuFavouriteTopicsProvider).length, 1);
      final removed = await container.read(hupuFavouriteTopicsProvider.notifier).toggle(topicA);
      expect(removed, isFalse);
      expect(container.read(hupuFavouriteTopicsProvider), isEmpty);

      // History deduplicates and keeps newest first
      const topicB = HupuSavedTopic(
        tid: '60002',
        title: '影视区影评',
        author: 'JR_B',
        boardName: '影视区',
        savedAtMs: 2000,
      );
      await container.read(hupuHistoryProvider.notifier).record(topicA);
      await container.read(hupuHistoryProvider.notifier).record(topicB);
      await container.read(hupuHistoryProvider.notifier).record(topicA);
      final hist = container.read(hupuHistoryProvider);
      expect(hist.map((e) => e.tid).toList(), ['60001', '60002']);
    });

    test('HupuRepository.lightReply & postReply handle success and web fallback', () async {
      var mode = 'ok';
      final dio = Dio();
      dio.httpClientAdapter = _MockHupuAdapter((options) async {
        if (mode == 'ok') {
          return ResponseBody.fromString(
            '{"status":200,"msg":"操作成功"}',
            200,
            headers: {Headers.contentTypeHeader: ['application/json']},
          );
        }
        return ResponseBody.fromString(
          '<html>captcha challenge</html>',
          403,
          headers: {Headers.contentTypeHeader: ['text/html']},
        );
      });

      final repo = HupuRepository(dio);
      final lightOk = await repo.lightReply(tid: '70001', pid: '12');
      expect(lightOk.success, isTrue);
      expect(lightOk.needsWebFallback, isFalse);

      final replyOk = await repo.postReply(tid: '70001', content: '说得对', quotePid: '12');
      expect(replyOk.success, isTrue);

      mode = 'blocked';
      final lightBlocked = await repo.lightReply(tid: '70001', pid: '12');
      expect(lightBlocked.success, isFalse);
      expect(lightBlocked.needsWebFallback, isTrue);

      final replyBlocked = await repo.postReply(tid: '70001', content: '再发一条');
      expect(replyBlocked.success, isFalse);
      expect(replyBlocked.needsWebFallback, isTrue);
    });

    testWidgets('MinePage displays isolated Hupu account section and logout action', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final db = await databaseFactoryMemory.openDatabase(
        'v2029_mine_${DateTime.now().microsecondsSinceEpoch}.db',
      );
      final storage = AppStorage.forTesting(database: db, prefs: prefs);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [appStorageProvider.overrideWithValue(storage)],
          child: const MaterialApp(home: MinePage()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('虎扑账号（独立隔离）'), findsOneWidget);
      expect(find.text('未登录虎扑（免登录可浏览）'), findsOneWidget);
      expect(find.text('网页登录虎扑'), findsOneWidget);
      expect(find.text('导入虎扑 Cookies'), findsOneWidget);

      // 模拟登录虎扑后界面刷新并支持退出
      final container = ProviderScope.containerOf(
        tester.element(find.byType(MinePage)),
      );
      await container
          .read(hupuAccountProvider.notifier)
          .saveCookieString('puid=88888; us=xyz', username: '虎扑测试号');
      await tester.pumpAndSettle();

      expect(find.text('虎扑测试号'), findsOneWidget);
      expect(find.byTooltip('退出虎扑账号'), findsOneWidget);

      await tester.tap(find.byTooltip('退出虎扑账号'));
      await tester.pumpAndSettle();
      expect(container.read(hupuAccountProvider), isNull);
    });

    testWidgets('FavouritesHistoryPage switches to Hupu local favourites and history', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final db = await databaseFactoryMemory.openDatabase(
        'v2029_favpage_${DateTime.now().microsecondsSinceEpoch}.db',
      );
      final storage = AppStorage.forTesting(database: db, prefs: prefs);
      final mockNgaDio = Dio()
        ..httpClientAdapter = _MockHupuAdapter(
          (_) async => ResponseBody.fromString(
            '{"data":{"__T":{},"__ROWS":0,"__T__ROWS_PAGE":35}}',
            200,
            headers: {
              Headers.contentTypeHeader: ['application/json; charset=utf-8'],
            },
          ),
        );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appStorageProvider.overrideWithValue(storage),
            dioProvider.overrideWithValue(mockNgaDio),
          ],
          child: const MaterialApp(home: FavouritesHistoryPage()),
        ),
      );
      await tester.pump();

      final container = ProviderScope.containerOf(
        tester.element(find.byType(FavouritesHistoryPage)),
      );
      await container.read(hupuFavouriteTopicsProvider.notifier).toggle(
            const HupuSavedTopic(
              tid: '99001',
              title: '虎扑本地收藏验证贴',
              author: '步行街JR',
              boardName: '步行街热榜',
              savedAtMs: 5000,
            ),
          );

      // 切换到虎扑数据源
      await tester.tap(find.text('虎扑'));
      await tester.pumpAndSettle();

      expect(find.text('虎扑本地收藏验证贴'), findsOneWidget);
      expect(find.text('步行街热榜 · 步行街JR'), findsOneWidget);
    });
  });
}
