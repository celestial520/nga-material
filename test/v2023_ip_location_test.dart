import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nga_material/core/theme.dart';
import 'package:nga_material/data/core/app_database.dart';
import 'package:nga_material/data/core/nga_html_topic_parser.dart';
import 'package:nga_material/data/models/forum.dart';
import 'package:nga_material/data/models/topic.dart';
import 'package:nga_material/data/models/topic_detail.dart';
import 'package:nga_material/data/models/user.dart';
import 'package:nga_material/data/repositories/forum_repository.dart';
import 'package:nga_material/data/repositories/topic_repository.dart';
import 'package:nga_material/data/repositories/user_repository.dart';
import 'package:nga_material/providers/app_providers.dart';
import 'package:nga_material/ui/pages/forum_detail_page.dart';
import 'package:nga_material/ui/pages/forums_page.dart';
import 'package:nga_material/ui/widgets/reply_card.dart';
import 'package:sembast/sembast_memory.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeUserRepository extends UserRepository {
  _FakeUserRepository(super.database, super.dio, this.ipByUid);

  final Map<String, String?> ipByUid;
  int lookupCount = 0;

  @override
  Future<UserInfo> getUserInfoByUid(String uid) async {
    lookupCount++;
    return UserInfo(
      uid: int.tryParse(uid),
      username: 'Tester',
      ipLoc: ipByUid[uid],
    );
  }
}

class _FakeFavouriteForumsNotifier extends FavouriteForumsNotifier {
  _FakeFavouriteForumsNotifier(this._initial);

  final List<Forum> _initial;

  @override
  Future<List<Forum>> build() async => _initial;

  @override
  Future<void> reorder(List<Forum> ordered) async {
    state = AsyncValue.data(List<Forum>.unmodifiable(ordered));
  }
}

class _EmptyAccountNotifier extends AccountNotifier {
  @override
  Future<AccountState> build() async => const AccountState();
}

class _FakeForumRepository extends ForumRepository {
  _FakeForumRepository(super.database, super.dio, super.loadDefaultUser);

  final List<({int parentFid, int subTid, bool visible})> toggleCalls = [];

  @override
  Future<void> setSubForumVisible({
    required int parentFid,
    required int subTid,
    required bool visible,
  }) async {
    toggleCalls.add((parentFid: parentFid, subTid: subTid, visible: visible));
  }
}

class _FakeTopicRepository extends TopicRepository {
  _FakeTopicRepository(super.database, super.dio, this.subForums);

  final List<ChildForum> subForums;
  int loadCount = 0;

  @override
  Future<TopicListData> getTopicList({
    int? fid,
    int? page,
    bool recommend = false,
    int? authorId,
    int type = 0,
  }) async {
    loadCount++;
    return TopicListData(
      forum: ForumInfo(fid: fid, subForums: subForums),
      rows: 1,
      topics: const [
        Topic(tid: 9001, fid: 7, subject: '测试主题', author: 'Tester', replies: 3),
      ],
      currentRows: 1,
      topicRows: 35,
      rRows: 20,
    );
  }

  @override
  Future<Set<int>> getHistoryTopicIds() async => const {};
}

void main() {
  test('User and UserInfo parse ipLoc / ip_loc and round-trip toJson', () {
    final user = User.fromJson({
      'uid': 100,
      'username': 'Alice',
      'ipLoc': '  广东  ',
    });
    expect(user.ipLoc, '广东');
    expect(user.toJson()['ipLoc'], '广东');

    final userAlt = User.fromJson({
      'uid': 101,
      'username': 'Bob',
      'ip_loc': '&#x4E0A;&#x6D77;',
    });
    expect(userAlt.ipLoc, '上海');

    final info = UserInfo.fromJson({
      'uid': 102,
      'username': 'Carol',
      'ipLoc': '北京',
    });
    expect(info.ipLoc, '北京');
  });

  test('NgaHtmlTopicParser extracts user ipLoc from userInfo.setAll', () {
    const html = '''
<div id='postsubject0'>测试标题</div>
<div id='postcontent0'>测试正文</div>
<script>
commonui.userInfo.setAll({"100":{"uid":100,"username":"Tester","regdate":1600000000,"postnum":50,"ipLoc":"浙江"}});
commonui.postArg.proc(0,\$('postcontainer0'),\$('postsubject0'),\$('postcontent0'),null,null,null,null,null,null,0,0,null,'100',1797086600,'5,1,0','10','','','0 /','',null,0);
</script>
''';
    final detail = NgaHtmlTopicParser.parseTopicHtml(html, tid: 123);
    expect(detail, isNotNull);
    expect(detail!.userList['100']?.ipLoc, '浙江');
  });

  test('AppSettingsNotifier persists and backs up showFloorIpLocation', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final db = await databaseFactoryMemory.openDatabase('ip_settings_test.db');
    addTearDown(() async => db.close());
    final storage = AppStorage.forTesting(database: db, prefs: prefs);

    final container = ProviderContainer(
      overrides: [appStorageProvider.overrideWithValue(storage)],
    );
    addTearDown(container.dispose);

    expect(container.read(settingsProvider).showFloorIpLocation, isTrue);

    await container
        .read(settingsProvider.notifier)
        .setShowFloorIpLocation(false);
    expect(container.read(settingsProvider).showFloorIpLocation, isFalse);

    final exported = container
        .read(settingsProvider.notifier)
        .exportSettingsMap();
    expect(exported['showFloorIpLocation'], isFalse);

    await container
        .read(settingsProvider.notifier)
        .importSettingsMap({'showFloorIpLocation': true});
    expect(container.read(settingsProvider).showFloorIpLocation, isTrue);
  });

  testWidgets('ReplyCard respects showFloorIpLocation toggle and omits menu IP items', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final db = await databaseFactoryMemory.openDatabase('ip_card_test.db');
    addTearDown(() async => db.close());
    final storage = AppStorage.forTesting(database: db, prefs: prefs);
    final fakeUserRepo = _FakeUserRepository(db, Dio(), {'200': '上海'});

    final replyWithIp = Reply(
      content: '自带属地的回复',
      authorId: 100,
      lou: 1,
      pid: 1001,
      commentList: const [],
      attachmentList: const [],
    );
    final userWithIp = User(
      uid: 100,
      username: 'Alice',
      postNum: 20,
      ipLoc: '广东',
    );

    final container = ProviderContainer(
      overrides: [
        appStorageProvider.overrideWithValue(storage),
        userRepositoryProvider.overrideWithValue(fakeUserRepo),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: Scaffold(
            body: ReplyCard(
              reply: replyWithIp,
              user: userWithIp,
              onReply: () {},
              onLike: () {},
              onDislike: () {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('IP 广东'), findsOneWidget);

    await container
        .read(settingsProvider.notifier)
        .setShowFloorIpLocation(false);
    await tester.pumpAndSettle();
    expect(find.textContaining('IP 广东'), findsNothing);

    await tester.tap(find.byTooltip('更多操作'));
    await tester.pumpAndSettle();
    expect(find.textContaining('IP 属地'), findsNothing);
    expect(find.text('查 IP 属地'), findsNothing);

    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();

    await container
        .read(settingsProvider.notifier)
        .setShowFloorIpLocation(true);
    final replyNoIp = Reply(
      content: '没带属地的回复',
      authorId: 200,
      lou: 2,
      pid: 1002,
      commentList: const [],
      attachmentList: const [],
    );
    final userNoIp = User(uid: 200, username: 'Bob', postNum: 10);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: Scaffold(
            body: ReplyCard(
              reply: replyNoIp,
              user: userNoIp,
              onReply: () {},
              onLike: () {},
              onDislike: () {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('IP 上海'), findsNothing);

    await tester.tap(find.byTooltip('更多操作'));
    await tester.pumpAndSettle();
    expect(find.text('查 IP 属地'), findsNothing);

    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();

    // Visiting profile caches IP location and reflects in floor automatically.
    container.read(userIpLocationCacheProvider.notifier).remember('200', '上海');
    await tester.pumpAndSettle();
    expect(find.textContaining('IP 上海'), findsOneWidget);
  });

  testWidgets('ForumsPage allows vertical scrolling while in reorder edit mode', (
    tester,
  ) async {
    final manyForums = [
      for (var i = 1; i <= 24; i++) Forum(i, '测试版块 $i'),
    ];
    final notifier = _FakeFavouriteForumsNotifier(manyForums);

    await tester.binding.setSurfaceSize(const Size(390, 600));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          favouriteForumsProvider.overrideWith(() => notifier),
          forumCategoriesProvider.overrideWith((ref) async => const []),
          accountProvider.overrideWith(_EmptyAccountNotifier.new),
        ],
        child: MaterialApp(
          theme: AppThemeBuilder.buildLight(AppColorPreset.ngaClassic),
          home: const ForumsPage(enableNetworkIcons: false),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Enter edit mode via long press on first board.
    await tester.longPress(find.text('测试版块 1'));
    await tester.pumpAndSettle();
    expect(find.text('完成'), findsOneWidget);

    // Swipe up starting directly on a card in edit mode -> GridView must scroll!
    final beforeDy = tester.getTopLeft(find.text('测试版块 1')).dy;
    await tester.drag(find.text('测试版块 3'), const Offset(0, -320));
    await tester.pumpAndSettle();

    final scrollable = tester.state<ScrollableState>(
      find.descendant(
        of: find.byType(GridView),
        matching: find.byType(Scrollable),
      ),
    );
    expect(
      scrollable.position.pixels,
      greaterThan(50),
      reason: '编辑排序态下在卡片上竖向滑动应能正常滚动页面',
    );
    expect(find.text('测试版块 1').evaluate().isEmpty ||
        tester.getTopLeft(find.text('测试版块 1')).dy < beforeDy, isTrue);
  });

  test('TopicListData forwards top-level __SELECTED_FORUM to ForumInfo', () {
    final data = TopicListData.fromJson({
      '__SELECTED_FORUM': '101,103',
      '__F': {
        'fid': 7,
        'sub_forums': {
          '101': [101, '子版 A', '描述 A', 5001],
          't102': [102, '合集 B', '描述 B', 5002],
        },
      },
      '__T': {},
    }, 1);

    expect(data.forum.subForums.length, 2);
    expect(data.forum.subForums[0].selected, isTrue);
    expect(data.forum.subForums[0].tid, 5001);
    expect(data.forum.subForums[1].selected, isFalse);
    expect(data.forum.subForums[1].type, 1);
  });

  testWidgets('ForumDetailPage sub-forum manager toggles visibility and reloads', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final db = await databaseFactoryMemory.openDatabase('sub_forum_test.db');
    addTearDown(() async => db.close());
    final storage = AppStorage.forTesting(database: db, prefs: prefs);

    final fakeForumRepo = _FakeForumRepository(db, Dio(), () async => null);
    final fakeTopicRepo = _FakeTopicRepository(db, Dio(), const [
      ChildForum(101, '晴风村', 5001, parentId: 7, desc: '情感树洞', selected: true),
      ChildForum(102, '手机合集', 5002, parentId: 7, type: 1, selected: false),
    ]);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appStorageProvider.overrideWithValue(storage),
          forumRepositoryProvider.overrideWithValue(fakeForumRepo),
          topicRepositoryProvider.overrideWithValue(fakeTopicRepo),
          favouriteForumsProvider.overrideWith(
            () => _FakeFavouriteForumsNotifier(const []),
          ),
        ],
        child: MaterialApp(
          theme: AppThemeBuilder.buildLight(AppColorPreset.ngaClassic),
          home: const ForumDetailPage(fid: 7, title: '议事厅'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // No persistent sub-forum chip bar; manager entry is in AppBar actions.
    expect(find.text('展示设置'), findsNothing);
    expect(find.text('晴风村'), findsNothing);
    expect(find.byTooltip('子版块与展示设置'), findsOneWidget);
    expect(fakeTopicRepo.loadCount, 1);

    await tester.tap(find.byTooltip('子版块与展示设置'));
    await tester.pumpAndSettle();

    expect(find.textContaining('子版块展示设置（已选 1/2）'), findsOneWidget);
    await tester.tap(find.descendant(of: find.byType(ListTile), matching: find.text('手机合集')));
    await tester.pumpAndSettle();

    expect(fakeForumRepo.toggleCalls.length, 1);
    expect(fakeForumRepo.toggleCalls.first.parentFid, 7);
    expect(fakeForumRepo.toggleCalls.first.subTid, 5002);
    expect(fakeForumRepo.toggleCalls.first.visible, isTrue);
    expect(find.textContaining('子版块展示设置（已选 2/2）'), findsOneWidget);

    await tester.tap(find.text('完成'));
    await tester.pumpAndSettle();

    expect(fakeTopicRepo.loadCount, 2);

    // Re-open manager and tap trailing arrow to jump directly into sub-forum.
    await tester.tap(find.byTooltip('子版块与展示设置'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('进入手机合集'));
    await tester.pumpAndSettle();

    expect(find.text('手机合集'), findsOneWidget);
  });
}
