import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nga_material/core/ui_motion.dart';
import 'package:nga_material/data/core/app_database.dart';
import 'package:nga_material/data/hupu/hupu_models.dart';
import 'package:nga_material/data/hupu/hupu_repository.dart';
import 'package:nga_material/data/hupu/hupu_tree_builder.dart';
import 'package:nga_material/providers/app_providers.dart';
import 'package:nga_material/ui/pages/hupu/hupu_board_page.dart';
import 'package:nga_material/ui/pages/hupu/hupu_login_page.dart';
import 'package:nga_material/ui/pages/hupu/hupu_topic_detail_page.dart';
import 'package:nga_material/ui/pages/hupu/hupu_tree_tile.dart';
import 'package:nga_material/ui/widgets/threaded_tree_tile.dart';
import 'package:sembast/sembast_memory.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _StubHupuRepo extends HupuRepository {
  _StubHupuRepo({this.detail, this.topics = const []}) : super(Dio());

  final HupuTopicDetail? detail;
  final List<HupuTopic> topics;

  @override
  Future<HupuTopicListPage> fetchBoardTopics(
    String slug, {
    int page = 1,
    String? boardName,
    bool sortByHot = false,
  }) async {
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
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('v2.0.41 Batch 3 Hupu UI parity with NGA', () {
    testWidgets('HupuThreadedTreeTile shares ThreadedTreeGutterPainter with NGA', (
      tester,
    ) async {
      const node = HupuThreadedNode(
        reply: HupuReply(
          pid: '1',
          floor: 1,
          author: 'JR',
          contentHtml: '<p>内容</p>',
        ),
        depth: 1,
        hasChildren: false,
        isLastSibling: true,
        ancestorHasMore: [true],
      );

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: HupuThreadedTreeTile(
              node: node,
              child: Text('回复'),
            ),
          ),
        ),
      );

      final customPaints = tester.widgetList<CustomPaint>(
        find.descendant(
          of: find.byType(HupuThreadedTreeTile),
          matching: find.byType(CustomPaint),
        ),
      );
      expect(
        customPaints.any((cp) => cp.painter is ThreadedTreeGutterPainter),
        isTrue,
      );
    });

    testWidgets('HupuTopicDetailPage safely renders emoji nickname avatars', (
      tester,
    ) async {
      final prefs = await SharedPreferences.getInstance();
      final db = await databaseFactoryMemory.openDatabase(
        'v2041_emoji_${DateTime.now().microsecondsSinceEpoch}.db',
      );
      final storage = AppStorage.forTesting(database: db, prefs: prefs);
      addTearDown(() => db.close());

      const detail = HupuTopicDetail(
        tid: '95001',
        title: 'Emoji 头像防崩测试',
        author: '🏀老哥',
        boardName: '数码区',
        boardSlug: 'digital',
        contentHtml: '<p>正文</p>',
        maxPage: 1,
        replies: [
          HupuReply(
            pid: 'r1',
            floor: 1,
            author: '🔥路人',
            contentHtml: '<p>回复</p>',
          ),
        ],
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appStorageProvider.overrideWithValue(storage),
            hupuRepositoryProvider.overrideWithValue(
              _StubHupuRepo(detail: detail),
            ),
          ],
          child: const MaterialApp(
            home: HupuTopicDetailPage(tid: '95001'),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('🏀'), findsOneWidget);
      expect(find.text('🔥'), findsOneWidget);
      expect(find.byType(ActionChip), findsOneWidget);
    });

    testWidgets('HupuBoardPage aligns AppBar title, favorite icon, and PressScale FAB', (
      tester,
    ) async {
      final prefs = await SharedPreferences.getInstance();
      final db = await databaseFactoryMemory.openDatabase(
        'v2041_board_${DateTime.now().microsecondsSinceEpoch}.db',
      );
      final storage = AppStorage.forTesting(database: db, prefs: prefs);
      addTearDown(() => db.close());

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appStorageProvider.overrideWithValue(storage),
            hupuRepositoryProvider.overrideWithValue(
              _StubHupuRepo(
                topics: const [
                  HupuTopic(tid: '1', title: '测试帖', author: 'A'),
                ],
              ),
            ),
          ],
          child: const MaterialApp(
            home: HupuBoardPage(slug: 'digital', title: '数码区'),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('数码区'), findsOneWidget);
      expect(find.text('虎扑 · 数码区'), findsNothing);
      expect(find.byTooltip('刷新'), findsNothing);
      // 'digital' 默认已收藏，渲染实心心形图标，点击可取消收藏切换为空心心形
      expect(find.byIcon(Icons.favorite), findsOneWidget);
      await tester.tap(find.byIcon(Icons.favorite));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.favorite_border), findsOneWidget);
      expect(
        find.ancestor(
          of: find.byType(FloatingActionButton),
          matching: find.byType(PressScale),
        ),
        findsOneWidget,
      );
    });

    testWidgets('showImportHupuCookiesDialog renders themed dialog with 导入并登录', (
      tester,
    ) async {
      final prefs = await SharedPreferences.getInstance();
      final db = await databaseFactoryMemory.openDatabase(
        'v2041_login_${DateTime.now().microsecondsSinceEpoch}.db',
      );
      final storage = AppStorage.forTesting(database: db, prefs: prefs);
      addTearDown(() => db.close());

      await tester.pumpWidget(
        ProviderScope(
          overrides: [appStorageProvider.overrideWithValue(storage)],
          child: MaterialApp(
            home: Consumer(
              builder: (context, ref, _) => Scaffold(
                body: Center(
                  child: ElevatedButton(
                    onPressed: () => showImportHupuCookiesDialog(context, ref),
                    child: const Text('打开导入'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('打开导入'));
      await tester.pumpAndSettle();

      expect(find.text('导入并登录'), findsOneWidget);
      expect(find.text('导入虎扑 Cookies'), findsOneWidget);
    });
  });
}
