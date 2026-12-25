import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nga_material/core/backup_service.dart';
import 'package:nga_material/data/core/app_database.dart';
import 'package:nga_material/data/hupu/hupu_models.dart';
import 'package:nga_material/data/hupu/hupu_repository.dart';
import 'package:nga_material/data/models/block.dart';
import 'package:nga_material/data/models/forum.dart';
import 'package:nga_material/data/models/topic.dart';
import 'package:nga_material/data/repositories/topic_repository.dart';
import 'package:nga_material/providers/app_providers.dart';
import 'package:nga_material/ui/pages/favourites_history_page.dart';
import 'package:nga_material/ui/pages/hupu/hupu_board_page.dart';
import 'package:nga_material/ui/pages/hupu/hupu_home_view.dart';
import 'package:nga_material/ui/pages/hupu/hupu_topic_detail_page.dart';
import 'package:nga_material/ui/widgets/blocked_topic_tile.dart';
import 'package:sembast/sembast_memory.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeHupuRepo extends HupuRepository {
  _FakeHupuRepo({this.pages = const {}, this.boardTopics = const []})
      : super(Dio());

  final Map<int, HupuTopicDetail> pages;
  final List<HupuTopic> boardTopics;
  final List<int> requestedPages = <int>[];

  @override
  Future<HupuTopicListPage> fetchBoardTopics(
    String slug, {
    int page = 1,
    String? boardName,
    bool sortByHot = false,
  }) async {
    return HupuTopicListPage(topics: boardTopics, page: page, hasMore: false);
  }

  @override
  Future<HupuTopicDetail> fetchTopicDetail(
    String tid, {
    int page = 1,
    bool forceRefresh = false,
  }) async {
    requestedPages.add(page);
    return pages[page] ??
        HupuTopicDetail(
          tid: tid,
          title: '默认测试标题',
          author: '测试楼主',
          contentHtml: '<p>正文第 $page 页</p>',
          page: page,
          maxPage: pages.length.clamp(1, 99),
          replies: const [],
        );
  }
}

class _StubTopicRepo extends TopicRepository {
  _StubTopicRepo(Database db) : super(db, Dio());

  @override
  Future<TopicListData> getFavouriteTopicList(
    int page, {
    String? folderId,
  }) async =>
      const TopicListData(forum: ForumInfo(), rows: 0, topicRows: 0, rRows: 0, currentRows: 0, topics: []);
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('v2.0.37: 虎扑版块彩色语义化图标按主题精准映射', () {
    final nba = resolveHupuBoardVisual(
      const HupuBoard(slug: 'all-nba', name: 'NBA热榜', category: '热门精选'),
    );
    final soccer = resolveHupuBoardVisual(
      const HupuBoard(slug: 'manchester', name: '曼城专区', category: '足球与综合体育'),
    );
    final lol = resolveHupuBoardVisual(
      const HupuBoard(slug: 'lol', name: '英雄联盟', category: '游戏电竞'),
    );
    final phone = resolveHupuBoardVisual(
      const HupuBoard(slug: 'phone', name: '手机区', category: '数码与生活'),
    );
    final car = resolveHupuBoardVisual(
      const HupuBoard(slug: 'cars', name: '汽车区', category: '数码与生活'),
    );
    final bike = resolveHupuBoardVisual(
      const HupuBoard(slug: 'bike', name: '自行车运动', category: '数码与生活'),
    );

    expect(nba.icon, Icons.sports_basketball_rounded);
    expect(soccer.icon, Icons.sports_soccer_rounded);
    expect(lol.icon, Icons.sports_esports_rounded);
    expect(phone.icon, Icons.smartphone_rounded);
    expect(car.icon, Icons.directions_car_rounded);
    expect(bike.icon, Icons.pedal_bike_rounded);
  });

  test('v2.0.37: 配置备份 v2 完整往返序列化虎扑版块/收藏/历史并兼容 v1', () {
    final payload = AppBackupPayload(
      version: AppBackupPayload.currentVersion,
      exportedAt: '2026-12-25T00:00:00Z',
      settings: const {'fontScale': 1.1},
      favouriteForums: const [Forum(7, '艾泽拉斯议事厅')],
      hupuFavouriteBoards: const [
        HupuBoard(slug: 'digital', name: '数码区', category: '数码与生活'),
        HupuBoard(slug: 'lol', name: '英雄联盟', category: '游戏电竞'),
      ],
      hupuFavouriteTopics: const [
        HupuSavedTopic(
          tid: '9001',
          title: '收藏测试贴',
          author: 'JR1',
          boardName: '数码区',
          savedAtMs: 1700000000000,
        ),
      ],
      hupuHistory: const [
        HupuSavedTopic(
          tid: '9002',
          title: '历史进度贴',
          author: 'JR2',
          boardName: '步行街',
          savedAtMs: 1700000001000,
          lastPage: 4,
        ),
      ],
    );

    final encoded = encodeBackup(payload);
    final decoded = decodeBackup(encoded);

    expect(decoded.version, AppBackupPayload.currentVersion);
    expect(decoded.hupuFavouriteBoards.length, 2);
    expect(decoded.hupuFavouriteBoards.first.slug, 'digital');
    expect(decoded.hupuFavouriteTopics.single.tid, '9001');
    expect(decoded.hupuHistory.single.tid, '9002');
    expect(decoded.hupuHistory.single.lastPage, 4);

    // 兼容旧版 v1 备份（不含虎扑字段）
    const v1Json = '''
    {
      "app": "nga_material",
      "version": 1,
      "exportedAt": "2026-01-01T00:00:00Z",
      "settings": {},
      "favouriteForums": [{"fid": 7, "name": "网事杂谈", "type": 0}]
    }
    ''';
    final decodedV1 = decodeBackup(v1Json);
    expect(decodedV1.version, 1);
    expect(decodedV1.favouriteForums.length, 1);
    expect(decodedV1.hupuFavouriteBoards, isEmpty);
  });

  testWidgets('v2.0.37: 虎扑离线副本渲染、阅读进度自动续读与 NGA 同款标题排版', (tester) async {
    final prefs = await SharedPreferences.getInstance();
    final db = await databaseFactoryMemory.openDatabase('v2037_${DateTime.now().microsecondsSinceEpoch}.db');
    final repo = _FakeHupuRepo(
      pages: {
        1: const HupuTopicDetail(
          tid: '7777',
          title: '虎扑对齐标题测试',
          author: '老哥A',
          contentHtml: '<p>第一页正文</p>',
          boardName: '数码区',
          page: 1,
          maxPage: 3,
          replies: [
            HupuReply(
              pid: 'p1',
              floor: 1,
              author: '热心水友',
              contentHtml: '<p>第1页回复</p>',
            ),
          ],
        ),
        2: const HupuTopicDetail(
          tid: '7777',
          title: '虎扑对齐标题测试',
          author: '老哥A',
          contentHtml: '<p>第二页正文</p>',
          boardName: '数码区',
          page: 2,
          maxPage: 3,
          replies: [
            HupuReply(
              pid: 'p2',
              floor: 21,
              author: '续读水友',
              contentHtml: '<p>第2页回复内容</p>',
            ),
          ],
        ),
      },
    );

    final container = ProviderContainer(
      overrides: [
        appStorageProvider.overrideWithValue(AppStorage.forTesting(database: db, prefs: prefs)),
        hupuRepositoryProvider.overrideWithValue(repo),
      ],
    );
    addTearDown(container.dispose);

    // 预先写入阅读进度：上次读到第 2 页，并给作者添加备注与关注
    await container.read(hupuHistoryProvider.notifier).record(
          const HupuSavedTopic(
            tid: '7777',
            title: '虎扑对齐标题测试',
            author: '老哥A',
            savedAtMs: 1700000000000,
            lastPage: 2,
          ),
        );
    await container
        .read(settingsProvider.notifier)
        .setUserNote('hupu:老哥A', '数码大佬');
    await container
        .read(settingsProvider.notifier)
        .toggleFollowUser('hupu:老哥A', '老哥A');

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          home: HupuTopicDetailPage(tid: '7777', boardName: '数码区'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // 自动续读第 2 页
    expect(repo.requestedPages, contains(2));
    // NGA 同款可选中标题、用户备注与已关注标记
    expect(find.byType(SelectableText), findsWidgets);
    expect(find.text('虎扑对齐标题测试'), findsWidgets);
    expect(find.text('数码大佬'), findsOneWidget);
    expect(find.text('已关注'), findsOneWidget);

    // 验证离线副本模式无需网络直接展示「离线副本」标签
    const offlineRecord = HupuOfflineTopic(
      tid: '8888',
      title: '离线帖子标题',
      author: '离线作者',
      boardName: '步行街',
      savedAtMs: 1700000000000,
      replyCount: 1,
      imageCount: 0,
      pages: [
        HupuTopicDetail(
          tid: '8888',
          title: '离线帖子标题',
          author: '离线作者',
          contentHtml: '<p>离线内容正文</p>',
          boardName: '步行街',
          page: 1,
          maxPage: 1,
          replies: [
            HupuReply(
              pid: 'op1',
              floor: 1,
              author: '路人甲',
              contentHtml: '<p>离线楼层</p>',
            ),
          ],
        ),
      ],
    );
    await container.read(hupuOfflineTopicsProvider.notifier).save(offlineRecord);
    expect(container.read(hupuOfflineTopicsProvider.notifier).isSaved('8888'), isTrue);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          home: HupuTopicDetailPage(
            key: ValueKey('offline-8888'),
            tid: '8888',
            boardName: '步行街',
            offlineRecord: offlineRecord,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('离线副本'), findsOneWidget);
    expect(find.text('离线帖子标题'), findsWidgets);
  });

  testWidgets('v2.0.37: 虎扑版块页支持屏蔽占位条与发布新主题按钮，收藏与历史支持离线三栏', (tester) async {
    final prefs = await SharedPreferences.getInstance();
    final db = await databaseFactoryMemory.openDatabase('v2037_${DateTime.now().microsecondsSinceEpoch}.db');
    final repo = _FakeHupuRepo(
      boardTopics: const [
        HupuTopic(tid: '10001', title: '正常讨论贴', author: '作者A'),
        HupuTopic(tid: '10002', title: '被折叠的广告贴', author: '广告号'),
      ],
    );
    final container = ProviderContainer(
      overrides: [
        appStorageProvider.overrideWithValue(AppStorage.forTesting(database: db, prefs: prefs)),
        hupuRepositoryProvider.overrideWithValue(repo),
        topicRepositoryProvider.overrideWithValue(_StubTopicRepo(db)),
      ],
    );
    addTearDown(container.dispose);

    await container.read(settingsProvider.notifier).addBlockedTopic(
          const BlockedTopicRule(
            tid: 10002,
            subject: '被折叠的广告贴',
            mode: BlockedTopicMode.collapse,
            createdAtMs: 1700000000000,
          ),
        );

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          home: HupuBoardPage(slug: 'digital', title: '数码区'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('正常讨论贴'), findsOneWidget);
    expect(find.byType(BlockedTopicTile), findsOneWidget);
    expect(find.byTooltip('发布新主题'), findsOneWidget);

    // 验证「收藏与历史」切换至虎扑后完整提供三栏（收藏帖子 / 浏览历史 / 离线）
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: FavouritesHistoryPage()),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('虎扑'));
    await tester.pumpAndSettle();

    expect(find.text('收藏帖子'), findsOneWidget);
    expect(find.text('浏览历史'), findsOneWidget);
    expect(find.text('离线'), findsOneWidget);
  });
}
