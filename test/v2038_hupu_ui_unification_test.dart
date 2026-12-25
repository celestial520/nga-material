import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nga_material/data/core/app_database.dart';
import 'package:nga_material/data/hupu/hupu_models.dart';
import 'package:nga_material/data/hupu/hupu_repository.dart';
import 'package:nga_material/data/hupu/hupu_tree_builder.dart';
import 'package:nga_material/data/models/topic.dart';
import 'package:nga_material/data/repositories/topic_repository.dart';
import 'package:nga_material/providers/app_providers.dart';
import 'package:nga_material/ui/pages/favourites_history_page.dart';
import 'package:nga_material/ui/pages/hupu/hupu_board_page.dart';
import 'package:nga_material/ui/pages/hupu/hupu_topic_detail_page.dart';
import 'package:sembast/sembast_memory.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeTopicRepository extends TopicRepository {
  _FakeTopicRepository(Database db) : super(db, Dio());

  @override
  Future<TopicListData> getFavouriteTopicList(
    int page, {
    String? folderId,
  }) async {
    return TopicListData.fromJson(const {}, 1);
  }
}

class _FakeHupuRepository extends HupuRepository {
  _FakeHupuRepository(this.detail) : super(Dio());

  final HupuTopicDetail detail;
  final List<String> lightedPids = [];

  @override
  Future<HupuTopicDetail> fetchTopicDetail(
    String tid, {
    int page = 1,
    bool forceRefresh = false,
  }) async {
    return detail;
  }

  @override
  Future<HupuActionResult> lightReply({
    required String tid,
    required String pid,
  }) async {
    lightedPids.add(pid);
    return const HupuActionResult(success: true, message: '亮了 +1');
  }
}

void main() {
  group('v2.0.38 Hupu UI Unification with NGA', () {
    test('HupuThreadedNode.isLastInTree matches tree boundaries', () {
      final replies = [
        const HupuReply(
          pid: '100',
          author: 'A',
          contentHtml: '<p>根楼1</p>',
          floor: 1,
        ),
        const HupuReply(
          pid: '101',
          author: 'B',
          contentHtml: '<p>子楼1</p>',
          floor: 2,
          quotePid: '100',
        ),
        const HupuReply(
          pid: '102',
          author: 'C',
          contentHtml: '<p>子楼2</p>',
          floor: 3,
          quotePid: '100',
        ),
        const HupuReply(
          pid: '200',
          author: 'D',
          contentHtml: '<p>独立根楼2</p>',
          floor: 4,
        ),
      ];

      final nodes = buildHupuThreadedTree(replies);
      expect(nodes.length, 4);
      // 根楼1有子节点，不是树尾
      expect(nodes[0].isLastInTree, isFalse);
      // 子楼1后面还有同级兄弟子楼2，不是树尾
      expect(nodes[1].isLastInTree, isFalse);
      // 子楼2是根楼1整棵树的最后一个叶节点
      expect(nodes[2].isLastInTree, isTrue);
      // 独立根楼2无子节点，自身即树尾
      expect(nodes[3].isLastInTree, isTrue);
    });

    testWidgets(
      'HupuTopicDetailPage uses NGA-style flat floors, rounded-square avatars, and bottom thumb_up vote pill',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        final prefs = await SharedPreferences.getInstance();
        final db = await databaseFactoryMemory.openDatabase('v2038_detail.db');
        final storage = AppStorage.forTesting(database: db, prefs: prefs);
        addTearDown(() => db.close());

        const detail = HupuTopicDetail(
          tid: '90001',
          title: '虎扑 UI 统一测试帖',
          boardName: '数码区',
          author: '楼主大大',
          contentHtml: '<p>主贴正文内容</p>',
          lightsCount: 15,
          timeText: '10分钟前',
          ipLocation: '广东',
          maxPage: 1,
          replies: [
            HupuReply(
              pid: 'r1',
              author: '老哥甲',
              contentHtml: '<p>第一条回复正文</p>',
              floor: 1,
              lights: 8,
              timeText: '5分钟前',
              ipLocation: '上海',
            ),
          ],
        );

        final fakeRepo = _FakeHupuRepository(detail);
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              appStorageProvider.overrideWithValue(storage),
              hupuRepositoryProvider.overrideWithValue(fakeRepo),
            ],
            child: const MaterialApp(
              home: HupuTopicDetailPage(
                tid: '90001',
                initialTitle: '虎扑 UI 统一测试帖',
                boardName: '数码区',
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // 不应再使用旧版圆形 CircleAvatar 或灯泡图标
        expect(find.byType(CircleAvatar), findsNothing);
        expect(find.byIcon(Icons.lightbulb_outline), findsNothing);
        expect(find.byIcon(Icons.lightbulb), findsNothing);

        // 主楼与回复均展示与 NGA ReplyCard 一致的底部赞同胶囊（thumb_up_outlined + 票数）
        expect(find.byIcon(Icons.thumb_up_outlined), findsNWidgets(2));
        expect(find.text('15'), findsOneWidget);
        expect(find.text('8'), findsOneWidget);
        expect(find.text('#0'), findsOneWidget);
        expect(find.text('#1'), findsOneWidget);
      },
    );

    testWidgets(
      'HupuTopicCard uses thumb_up_outlined and renders user note badge',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        final prefs = await SharedPreferences.getInstance();
        final db = await databaseFactoryMemory.openDatabase('v2038_card.db');
        final storage = AppStorage.forTesting(database: db, prefs: prefs);
        addTearDown(() => db.close());

        final container = ProviderContainer(
          overrides: [appStorageProvider.overrideWithValue(storage)],
        );
        addTearDown(container.dispose);
        await container
            .read(settingsProvider.notifier)
            .setUserNote('hupu:测试作者', '熟人备注');

        const topic = HupuTopic(
          tid: '88801',
          title: '测试虎扑列表卡片',
          author: '测试作者',
          replies: 42,
          lights: 9,
          boardName: '步行街',
        );

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              home: Scaffold(
                body: HupuTopicCard(
                  topic: topic,
                  isVisited: true,
                  onTap: () {},
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byIcon(Icons.thumb_up_outlined), findsOneWidget);
        expect(find.byIcon(Icons.lightbulb_outline), findsNothing);
        expect(find.text('熟人备注'), findsOneWidget);
        expect(find.text('9'), findsOneWidget);
      },
    );

    testWidgets(
      'FavouritesHistoryPage Hupu saved tab renders Material 3 Card tiles matching NGA',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        final prefs = await SharedPreferences.getInstance();
        final db = await databaseFactoryMemory.openDatabase('v2038_fav.db');
        final storage = AppStorage.forTesting(database: db, prefs: prefs);
        addTearDown(() => db.close());

        final container = ProviderContainer(
          overrides: [
            appStorageProvider.overrideWithValue(storage),
            topicRepositoryProvider.overrideWithValue(_FakeTopicRepository(db)),
          ],
        );
        addTearDown(container.dispose);
        await container.read(hupuFavouriteTopicsProvider.notifier).toggle(
          const HupuSavedTopic(
            tid: '77701',
            title: '虎扑收藏卡片测试',
            author: 'JRs',
            boardName: '数码区',
            savedAtMs: 1700000000000,
          ),
        );

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: const MaterialApp(
              home: FavouritesHistoryPage(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // 切换到虎扑板块
        await tester.tap(find.text('虎扑'));
        await tester.pumpAndSettle();

        expect(find.text('虎扑收藏卡片测试'), findsOneWidget);
        expect(find.byType(Card), findsAtLeastNWidgets(1));
        expect(find.byType(ListTile), findsNothing);
      },
    );
  });
}
