import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nga_material/data/core/app_database.dart';
import 'package:nga_material/data/hupu/hupu_models.dart';
import 'package:nga_material/data/models/topic.dart';
import 'package:nga_material/data/models/topic_detail.dart';
import 'package:nga_material/data/hupu/hupu_repository.dart';
import 'package:nga_material/data/repositories/topic_repository.dart';
import 'package:nga_material/providers/app_providers.dart';
import 'package:nga_material/ui/pages/hupu/hupu_topic_detail_page.dart';
import 'package:nga_material/ui/pages/topic_detail_page.dart';
import 'package:sembast/sembast_memory.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeNgaTopicRepo extends TopicRepository {
  _FakeNgaTopicRepo(super.db, super.dio, super.cookieProvider, this.detail);

  final TopicDetailData detail;

  @override
  Future<TopicDetailData> getTopicDetail(
    int tid,
    int page, {
    int? authorId,
    int? pid,
    bool forceRefresh = false,
  }) async {
    return detail;
  }
}

class _FakeHupuTopicRepo extends HupuRepository {
  _FakeHupuTopicRepo(this.detail) : super(Dio());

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

TopicDetailData _longNgaDetail() {
  final replies = <String, Reply>{};
  for (var i = 0; i < 20; i++) {
    replies['$i'] = Reply(
      pid: i == 0 ? 0 : 1000 + i,
      tid: 880050,
      lou: i,
      authorId: i + 1,
      content: '第 $i 楼测试内容\n' * 6,
      commentList: const [],
      attachmentList: const [],
    );
  }
  return TopicDetailData(
    topic: Topic(tid: 880050, fid: -7, subject: '底部悬浮栏回到顶部测试帖'),
    replyList: replies,
    userList: const {},
    groupList: const {},
    medalList: const {},
    rows: 20,
    currentRows: 20,
    replyPageRows: 20,
    hotReplies: const [],
  );
}

HupuTopicDetail _longHupuDetail() {
  final replies = List<HupuReply>.generate(
    20,
    (i) => HupuReply(
      pid: '${i + 1}',
      floor: i + 1,
      author: '虎扑jr_$i',
      lights: i,
      contentHtml: '<p>第 ${i + 1} 楼长文内容</p><p>用于触发页面滚动</p><p>第三行正文</p>',
    ),
  );
  return HupuTopicDetail(
    tid: '990050',
    title: '虎扑底部悬浮栏回到顶部测试帖',
    author: '楼主大大',
    contentHtml: '<p>主贴正文第一段</p><p>主贴正文第二段</p>',
    boardName: '步行街主干道',
    lightsCount: 10,
    page: 1,
    maxPage: 1,
    lights: const [],
    replies: replies,
  );
}

void main() {
  group('v2.0.50 帖子详情页底部悬浮栏刷新按钮改为回到顶部', () {
    testWidgets('NGA 帖子底部悬浮栏显示回到顶部按钮，点击回顶并展示跳回原位 FAB', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final db = await databaseFactoryMemory.openDatabase(
        'v2050_nga_${DateTime.now().microsecondsSinceEpoch}.db',
      );
      addTearDown(() => db.close());
      final storage = AppStorage.forTesting(database: db, prefs: prefs);
      final repo = _FakeNgaTopicRepo(db, Dio(), () async => null, _longNgaDetail());

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appStorageProvider.overrideWithValue(storage),
            topicRepositoryProvider.overrideWithValue(repo),
            historyTopicIdsProvider.overrideWith((ref) async => <int>{}),
          ],
          child: const MaterialApp(
            home: TopicDetailPage(tid: 880050, subject: '底部悬浮栏回到顶部测试帖'),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 底部悬浮栏不再显示刷新按钮，改为回到顶部按钮
      expect(find.byTooltip('刷新当前页'), findsNothing);
      expect(find.byTooltip('回到顶部'), findsOneWidget);

      // 向下滚动一段距离后稍微上滑呼出悬浮栏
      final listFinder = find.byType(ListView);
      await tester.drag(listFinder, const Offset(0, -600));
      await tester.pumpAndSettle();
      await tester.drag(listFinder, const Offset(0, 120));
      await tester.pumpAndSettle();

      final scrollableState = tester.state<ScrollableState>(
        find.descendant(of: listFinder, matching: find.byType(Scrollable)),
      );
      expect(scrollableState.position.pixels, greaterThan(100));

      // 点击底部回到顶部按钮
      await tester.tap(find.byTooltip('回到顶部'));
      await tester.pumpAndSettle();

      expect(scrollableState.position.pixels, 0);
      expect(find.byIcon(Icons.undo), findsOneWidget);

      // 点击跳回原位恢复阅读位置
      await tester.tap(find.byIcon(Icons.undo));
      await tester.pumpAndSettle();
      expect(scrollableState.position.pixels, greaterThan(100));
    });

    testWidgets('虎扑帖子底部悬浮栏显示回到顶部按钮，点击回顶并展示跳回原位 FAB', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final db = await databaseFactoryMemory.openDatabase(
        'v2050_hupu_${DateTime.now().microsecondsSinceEpoch}.db',
      );
      addTearDown(() => db.close());
      final storage = AppStorage.forTesting(database: db, prefs: prefs);
      final repo = _FakeHupuTopicRepo(_longHupuDetail());

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appStorageProvider.overrideWithValue(storage),
            hupuRepositoryProvider.overrideWithValue(repo),
          ],
          child: const MaterialApp(
            home: HupuTopicDetailPage(tid: '990050'),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 底部悬浮栏不再显示刷新按钮，改为回到顶部按钮
      expect(find.byTooltip('刷新当前页'), findsNothing);
      expect(find.byTooltip('回到顶部'), findsOneWidget);

      // 向下滚动一段距离后稍微上滑呼出悬浮栏
      final scrollableFinder = find.byType(Scrollable).first;
      await tester.drag(scrollableFinder, const Offset(0, -600));
      await tester.pumpAndSettle();
      await tester.drag(scrollableFinder, const Offset(0, 120));
      await tester.pumpAndSettle();

      final scrollableState = tester.state<ScrollableState>(scrollableFinder);
      expect(scrollableState.position.pixels, greaterThan(100));

      // 点击底部回到顶部按钮
      await tester.tap(find.byTooltip('回到顶部'));
      await tester.pumpAndSettle();

      expect(scrollableState.position.pixels, 0);
      expect(find.byTooltip('跳回原位'), findsOneWidget);

      // 点击跳回原位恢复阅读位置
      await tester.tap(find.byTooltip('跳回原位'));
      await tester.pumpAndSettle();
      expect(scrollableState.position.pixels, greaterThan(100));
    });
  });
}
