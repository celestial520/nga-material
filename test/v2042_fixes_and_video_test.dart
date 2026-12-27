import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nga_material/data/core/app_database.dart';
import 'package:nga_material/data/hupu/hupu_models.dart';
import 'package:nga_material/data/hupu/hupu_parser.dart';
import 'package:nga_material/data/hupu/hupu_repository.dart';
import 'package:nga_material/data/models/block.dart';
import 'package:nga_material/data/sources/forum_source.dart';
import 'package:nga_material/parser/nga_html_cache.dart';
import 'package:nga_material/providers/app_providers.dart';
import 'package:nga_material/ui/pages/about_page.dart';
import 'package:nga_material/ui/pages/hupu/hupu_topic_detail_page.dart';
import 'package:nga_material/ui/widgets/nga_html_view.dart';
import 'package:sembast/sembast_memory.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _StubHupuRepo extends HupuRepository {
  _StubHupuRepo(this.detail) : super(Dio());

  final HupuTopicDetail detail;

  @override
  Future<HupuTopicDetail> fetchTopicDetail(
    String tid, {
    int page = 1,
    bool forceRefresh = false,
  }) async {
    return detail;
  }
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('v2.0.42 fixes, polish, and Hupu video support', () {
    test('split-on-write preserves legacy block rule for the other platform', () async {
      final prefs = await SharedPreferences.getInstance();
      final db = await databaseFactoryMemory.openDatabase(
        'v2042_block_${DateTime.now().microsecondsSinceEpoch}.db',
      );
      final storage = AppStorage.forTesting(database: db, prefs: prefs);
      addTearDown(() => db.close());

      final container = ProviderContainer(
        overrides: [appStorageProvider.overrideWithValue(storage)],
      );
      addTearDown(container.dispose);

      final notifier = container.read(settingsProvider.notifier);
      // 模拟旧版无 source 的通用屏蔽规则
      await notifier.addBlockedTopic(
        const BlockedTopicRule(
          tid: 555,
          subject: '旧版通用规则',
          mode: BlockedTopicMode.hide,
          createdAtMs: 1700000000000,
        ),
      );
      // 在虎扑添加同 tid 规则不应抹掉 NGA 侧的屏蔽
      await notifier.addBlockedTopic(
        const BlockedTopicRule(
          tid: 555,
          subject: '虎扑同号帖',
          mode: BlockedTopicMode.collapse,
          createdAtMs: 1700000000001,
          source: ForumSource.hupu,
        ),
      );
      expect(container.read(blockedTopicRulesProvider).containsKey(555), isTrue);
      expect(
        container.read(hupuBlockedTopicRulesProvider)[555]?.mode,
        BlockedTopicMode.collapse,
      );

      // 解除虎扑侧规则后，NGA 侧仍保留
      await notifier.removeBlockedTopic(555, source: ForumSource.hupu);
      expect(container.read(blockedTopicRulesProvider).containsKey(555), isTrue);
      expect(
        container.read(hupuBlockedTopicRulesProvider).containsKey(555),
        isFalse,
      );
    });

    test('NgaHtmlCache distinguishes equal-length quote edits while keeping quoteKey format', () {
      expect(NgaHtmlCache.quoteKey({5: 'abcdef'}), '5:6');
      final k1 = NgaHtmlCache.buildKey(
        isComment: false,
        baseUrl: 'https://bbs.nga.cn/',
        quoteBodyByPid: const {10: 'aaa'},
        content: '回复',
      );
      final k2 = NgaHtmlCache.buildKey(
        isComment: false,
        baseUrl: 'https://bbs.nga.cn/',
        quoteBodyByPid: const {10: 'bbb'},
        content: '回复',
      );
      final k3 = NgaHtmlCache.buildKey(
        isComment: false,
        baseUrl: 'https://bbs.nga.cn/',
        quoteBodyByPid: const {10: 'aaa', 11: 'bb'},
        content: '回复',
      );
      final k4 = NgaHtmlCache.buildKey(
        isComment: false,
        baseUrl: 'https://bbs.nga.cn/',
        quoteBodyByPid: const {11: 'bb', 10: 'aaa'},
        content: '回复',
      );
      expect(k1, isNot(k2));
      expect(k3, k4);
    });

    test('HupuParser escapes double quotes in lazy src URLs', () {
      const html =
          '<img data-origin=\'https://img.hupu.com/a"onerror=1.jpg\' alt="x">';
      final out = HupuParser.normalizeHupuHtml(html);
      expect(out, contains('src="https://img.hupu.com/a%22onerror=1.jpg"'));
    });

    test('HupuParser extracts videos from JSON fields and <video> HTML tags', () {
      final detail = HupuParser.parseThreadApiJson({
        'data': {
          'thread': {
            'tid': '64000123',
            'title': '影视区预告视频帖',
            'username': '影评人',
            'content':
                '<p>看看这段</p><video poster="//img.hupu.com/p2.jpg"><source src="https://video.hupu.com/clip2.mp4" /></video>',
            'videoInfo': {
              'playUrl': '//video.hupu.com/main.mp4',
              'coverUrl': '//img.hupu.com/cover.jpg',
              'title': '正式预告片',
              'duration': 125,
            },
          },
        },
      }, tid: '64000123');

      expect(detail, isNotNull);
      expect(detail!.videos, hasLength(2));
      expect(detail.videos[0].url, 'https://video.hupu.com/main.mp4');
      expect(detail.videos[0].coverUrl, 'https://img.hupu.com/cover.jpg');
      expect(detail.videos[0].formattedDuration, '02:05');
      expect(detail.videos[1].url, 'https://video.hupu.com/clip2.mp4');
      expect(detail.videos[1].coverUrl, 'https://img.hupu.com/p2.jpg');

      // 验证离线模型往返保留 videos
      final roundTrip = HupuTopicDetail.fromJson(detail.toJson());
      expect(roundTrip.videos, hasLength(2));
      expect(roundTrip.videos.first.url, 'https://video.hupu.com/main.mp4');
    });

    testWidgets('NgaHtml plain-text fast path falls back when text contains newline', (
      tester,
    ) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: NgaHtml(
              '第一行\n第二行',
              wrapSelectionArea: false,
            ),
          ),
        ),
      );
      await tester.pump();
      // 若误走 Text 快路径，Text.data 会严格等于 '第一行\n第二行'
      final rawTextWidgets = tester.widgetList<Text>(find.byType(Text));
      expect(rawTextWidgets.any((t) => t.data == '第一行\n第二行'), isFalse);
    });

    testWidgets('HupuTopicDetailPage dark mode avatar uses light text and disables offline pull-refresh', (
      tester,
    ) async {
      final prefs = await SharedPreferences.getInstance();
      final db = await databaseFactoryMemory.openDatabase(
        'v2042_dark_${DateTime.now().microsecondsSinceEpoch}.db',
      );
      final storage = AppStorage.forTesting(database: db, prefs: prefs);
      addTearDown(() => db.close());

      const offlineRecord = HupuOfflineTopic(
        tid: '96001',
        title: '暗色与离线测试帖',
        author: '老哥',
        boardName: '影视区',
        savedAtMs: 1700000000000,
        replyCount: 0,
        imageCount: 0,
        pages: [
          HupuTopicDetail(
            tid: '96001',
            title: '暗色与离线测试帖',
            author: '老哥',
            contentHtml: '<p>正文</p>',
            videos: [
              HupuVideoInfo(
                url: 'https://video.hupu.com/test.mp4',
                title: '测试视频',
                durationSeconds: 75,
              ),
            ],
            maxPage: 1,
          ),
        ],
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appStorageProvider.overrideWithValue(storage),
            hupuRepositoryProvider.overrideWithValue(
              _StubHupuRepo(offlineRecord.pages.first),
            ),
          ],
          child: MaterialApp(
            theme: ThemeData.dark(useMaterial3: true),
            home: const HupuTopicDetailPage(
              tid: '96001',
              offlineRecord: offlineRecord,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 暗色模式下默认头像首字不再写死 Colors.black87
      final avatarText = tester.widget<Text>(find.text('老'));
      expect(avatarText.style?.color, isNot(Colors.black87));

      // 视频卡片正确渲染
      expect(find.text('测试视频'), findsOneWidget);
      expect(find.text('01:15'), findsOneWidget);
      expect(find.text('应用内播放'), findsOneWidget);

      // 离线模式禁用 RefreshIndicator 下拉手势
      final refresh = tester.widget<RefreshIndicator>(
        find.byType(RefreshIndicator),
      );
      final scroll = tester.state<ScrollableState>(
        find.byType(Scrollable).first,
      );
      expect(
        refresh.notificationPredicate(
          ScrollStartNotification(
            metrics: scroll.position,
            context: scroll.context,
          ),
        ),
        isFalse,
      );
    });

    testWidgets('AboutPage displays real app icon asset and vertical mirror dropdown', (
      tester,
    ) async {
      final prefs = await SharedPreferences.getInstance();
      final db = await databaseFactoryMemory.openDatabase(
        'v2042_about_${DateTime.now().microsecondsSinceEpoch}.db',
      );
      final storage = AppStorage.forTesting(database: db, prefs: prefs);
      addTearDown(() => db.close());

      await tester.pumpWidget(
        ProviderScope(
          overrides: [appStorageProvider.overrideWithValue(storage)],
          child: const MaterialApp(home: AboutPage()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.forum_rounded), findsNothing);
      expect(find.byType(Image), findsOneWidget);
      expect(find.text('更新下载线路'), findsOneWidget);
      expect(find.byType(InputDecorator), findsOneWidget);
    });
  });
}
