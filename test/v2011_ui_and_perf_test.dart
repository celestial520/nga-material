import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nga_material/core/page_transitions.dart';
import 'package:nga_material/data/models/favorite_folder.dart';
import 'package:nga_material/data/models/topic.dart';
import 'package:nga_material/data/models/topic_history.dart';
import 'package:nga_material/data/models/user.dart';
import 'package:nga_material/data/repositories/topic_repository.dart';
import 'package:nga_material/providers/app_providers.dart';
import 'package:nga_material/ui/pages/favourites_history_page.dart';
import 'package:nga_material/ui/widgets/topic_action_sheet.dart';
import 'package:nga_material/ui/widgets/topic_list_tile.dart';
import 'package:nga_material/data/core/app_database.dart';
import 'package:sembast/sembast_memory.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeTopicRepository extends TopicRepository {
  _FakeTopicRepository(super.db, super.dio);

  List<Topic> favourites = [
    Topic(
      tid: 1001,
      fid: -7,
      subject: '收藏测试主题 A',
      author: '测试作者甲',
      replies: 42,
      lastPost: 1700000000,
    ),
  ];

  List<TopicHistory> histories = [
    TopicHistory(
      id: 1,
      tid: 2001,
      fid: -7,
      subject: '历史测试主题 B',
      author: '历史作者乙',
      time: 1700000000000,
    ),
  ];

  final List<int> deletedFavTids = [];
  final List<int> deletedHistoryIds = [];

  @override
  Future<List<FavoriteFolder>> getFavoriteFolders(String uid) async => const [];

  @override
  Future<TopicListData> getFavouriteTopicList(
    int page, {
    String? folderId,
  }) async {
    return TopicListData(
      forum: const ForumInfo(),
      rows: favourites.length,
      topics: List.of(favourites),
      currentRows: favourites.length,
      topicRows: favourites.length,
      rRows: 0,
    );
  }

  @override
  Future<String?> deleteFavouriteTopic(int tid, int page) async {
    deletedFavTids.add(tid);
    favourites.removeWhere((t) => t.tid == tid);
    return 'ok';
  }

  @override
  Future<List<TopicHistory>> getTopicHistories({int limit = 200}) async {
    return List.of(histories);
  }

  @override
  Future<void> deleteHistoryById(int id) async {
    deletedHistoryIds.add(id);
    histories.removeWhere((h) => h.id == id);
  }
}

void main() {
  testWidgets(
    'TopicActionSheet shows delete action and hides favourite when requested',
    (tester) async {
      TopicAction? result;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () async {
                  result = await showTopicActionSheet(
                    context,
                    Topic(tid: 123, subject: '测试标题'),
                    showFavourite: false,
                    deleteLabel: '移出收藏夹',
                  );
                },
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      expect(find.text('移出收藏夹'), findsOneWidget);
      expect(find.text('收藏'), findsNothing);
      expect(find.text('保存整帖'), findsOneWidget);
      expect(find.text('屏蔽主题'), findsOneWidget);

      await tester.tap(find.text('移出收藏夹'));
      await tester.pumpAndSettle();
      expect(result, TopicAction.delete);
    },
  );

  testWidgets(
    'Favourites tab removes Dismissible, swipes to History tab, and deletes via long-press',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final db = await databaseFactoryMemory.openDatabase('v2011_ui_test.db');
      addTearDown(() => db.close());
      final storage = AppStorage.forTesting(database: db, prefs: prefs);
      final fakeRepo = _FakeTopicRepository(db, Dio());

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appStorageProvider.overrideWithValue(storage),
            topicRepositoryProvider.overrideWithValue(fakeRepo),
            accountProvider.overrideWith(
              () => _FixedAccountNotifier(
                const CacheUser('999', 'abc', 'Tester', true),
              ),
            ),
          ],
          child: const MaterialApp(home: FavouritesHistoryPage()),
        ),
      );
      await tester.pumpAndSettle();

      // 收藏页有卡片，且不再包裹 Dismissible（避免与左右切 Tab 手势冲突）
      expect(find.text('收藏测试主题 A'), findsOneWidget);
      expect(find.byType(TopicListTile), findsOneWidget);
      expect(
        find.ancestor(
          of: find.byType(TopicListTile),
          matching: find.byType(Dismissible),
        ),
        findsNothing,
      );

      // 长按收藏卡片弹出「移出收藏夹」并执行删除
      await tester.longPress(find.text('收藏测试主题 A'));
      await tester.pumpAndSettle();
      expect(find.text('移出收藏夹'), findsOneWidget);
      expect(find.text('收藏'), findsNothing);
      await tester.tap(find.text('移出收藏夹'));
      await tester.pumpAndSettle();
      expect(fakeRepo.deletedFavTids, [1001]);

      // 向左滑动切换到「浏览历史」Tab
      await tester.fling(find.byType(TabBarView), const Offset(-300, 0), 1000);
      await tester.pumpAndSettle();

      // 浏览历史采用圆角 Card 风格（无 ListTile / Divider），展示标题与作者
      expect(find.text('历史测试主题 B'), findsOneWidget);
      expect(find.text('历史作者乙'), findsOneWidget);
      expect(find.byType(Card), findsOneWidget);
      expect(find.byType(Divider), findsNothing);

      // 长按历史卡片弹出「删除历史」并删除单条记录
      await tester.longPress(find.text('历史测试主题 B'));
      await tester.pumpAndSettle();
      expect(find.text('删除历史'), findsOneWidget);
      expect(find.text('收藏'), findsOneWidget);
      await tester.tap(find.text('删除历史'));
      await tester.pumpAndSettle();
      expect(fakeRepo.deletedHistoryIds, [1]);
      expect(find.text('暂无浏览历史'), findsOneWidget);
    },
  );

  testWidgets('ParallaxDepthPageTransitionsBuilder renders smoothly on push and pop', (
    tester,
  ) async {
    const builder = ParallaxDepthPageTransitionsBuilder();
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(
          pageTransitionsTheme: const PageTransitionsTheme(
            builders: {
              TargetPlatform.android: builder,
              TargetPlatform.iOS: builder,
              TargetPlatform.linux: builder,
            },
          ),
        ),
        home: Builder(
          builder: (context) => Scaffold(
            body: ElevatedButton(
              onPressed: () {
                Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const Scaffold(body: Text('Detail Page')),
                  ),
                );
              },
              child: const Text('Push'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Push'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));
    expect(find.text('Detail Page'), findsOneWidget);

    await tester.pumpAndSettle();
    expect(find.text('Detail Page'), findsOneWidget);
  });
}

class _FixedAccountNotifier extends AccountNotifier {
  _FixedAccountNotifier(this._user);
  final CacheUser _user;

  @override
  Future<AccountState> build() async =>
      AccountState(accounts: [_user], activeUser: _user);
}
