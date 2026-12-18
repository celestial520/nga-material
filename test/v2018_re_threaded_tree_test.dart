import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nga_material/core/thread_read_mode.dart';
import 'package:nga_material/data/core/app_database.dart';
import 'package:nga_material/data/models/topic.dart';
import 'package:nga_material/data/models/topic_detail.dart';
import 'package:nga_material/data/models/user.dart';
import 'package:nga_material/parser/thread_tree_builder.dart';
import 'package:nga_material/providers/app_providers.dart';
import 'package:nga_material/ui/pages/topic_detail_page.dart';
import 'package:nga_material/ui/widgets/threaded_tree_tile.dart';
import 'package:nga_material/ui/widgets/topic_list_tile.dart';
import 'package:sembast/sembast_memory.dart';
import 'package:shared_preferences/shared_preferences.dart';

Reply _makeReply({
  required int pid,
  required int lou,
  required String content,
  int authorId = 1,
}) => Reply(
  pid: pid,
  tid: 200,
  lou: lou,
  authorId: authorId,
  content: content,
  commentList: const [],
  attachmentList: const [],
);

void main() {
  test('buildThreadedTree builds multi-level DFS order and caps visual depth at 4', () {
    final replies = [
      _makeReply(pid: 0, lou: 0, content: '主楼'),
      _makeReply(pid: 1, lou: 1, content: '一楼'),
      _makeReply(
        pid: 6,
        lou: 6,
        content: '[quote][pid=1,200,1]Reply[/pid]一楼[/quote]六楼回一楼',
      ),
      _makeReply(
        pid: 9,
        lou: 9,
        content: '[quote][pid=1,200,1]Reply[/pid]一楼[/quote]九楼回一楼',
      ),
      _makeReply(
        pid: 10,
        lou: 10,
        content: '[quote][pid=6,200,1]Reply[/pid]六楼[/quote]十楼回六楼',
      ),
      _makeReply(
        pid: 11,
        lou: 11,
        content: '[quote][pid=10,200,1]Reply[/pid]十楼[/quote]十一楼',
      ),
      _makeReply(
        pid: 12,
        lou: 12,
        content: '[quote][pid=11,200,1]Reply[/pid]十一楼[/quote]十二楼',
      ),
      _makeReply(
        pid: 13,
        lou: 13,
        content: '[quote][pid=12,200,1]Reply[/pid]十二楼[/quote]十三楼超四级',
      ),
    ];

    final tree = buildThreadedTree(replies, 200);
    expect(tree.mainFloor?.lou, 0);
    // DFS 顺序：#1 -> #6 -> #10 -> #11 -> #12 -> #13 -> #9
    expect(tree.nodes.map((n) => n.reply.lou).toList(), [1, 6, 10, 11, 12, 13, 9]);
    // 视觉深度上限为 4
    expect(tree.nodes.map((n) => n.depth).toList(), [0, 1, 2, 3, 4, 4, 1]);
    expect(tree.nodes[0].hasChildren, isTrue); // #1
    expect(tree.nodes[1].isLastSibling, isFalse); // #6（后面还有 #9）
    expect(tree.nodes[2].ancestorHasMore, [true, false]); // #10（#1 的干线继续贯穿）
    expect(tree.nodes.last.reply.lou, 9);
    expect(tree.nodes.last.isLastSibling, isTrue);
    expect(tree.nodes.last.isLastInTree, isTrue);
  });

  test('stripLeadingParentQuote removes matching parent quote and preserves others', () {
    // 1. 匹配父 pid 的 [quote]
    expect(
      stripLeadingParentQuote(
        '[quote][pid=10,200,1]Reply[/pid] [b]Post by 甲[/b]原文[/quote]<br/>这是新回复',
        10,
      ),
      '这是新回复',
    );
    // 2. 嵌套 [quote]
    expect(
      stripLeadingParentQuote(
        '[quote][pid=10,200,1]Reply[/pid][quote]更早引用[/quote]原文[/quote]\n新内容',
        10,
      ),
      '新内容',
    );
    // 3. [b]Reply to [pid=...]...[/b]
    expect(
      stripLeadingParentQuote(
        '[b]Reply to [pid=10,200,1]Reply[/pid] Post by [uid=2]甲[/uid][/b]\n赞同',
        10,
      ),
      '赞同',
    );
    // 4. 引用不同 pid 时保留
    const otherQuote = '[quote][pid=99,200,1]Reply[/pid]别人[/quote]回复';
    expect(stripLeadingParentQuote(otherQuote, 10), otherQuote);
    // 5. 剥离后为空时保留原文
    const onlyQuote = '[quote][pid=10,200,1]Reply[/pid]原文[/quote]';
    expect(stripLeadingParentQuote(onlyQuote, 10), onlyQuote);
    // 6. 顶层回复主楼（#0）时，stripMainFloor=true 自动剥离主楼引用
    expect(
      stripLeadingParentQuote(
        '[quote][tid=200]Topic[/tid] [b]Post by 楼主[/b]主楼原文[/quote]<br/>回复主楼的新内容',
        null,
        stripMainFloor: true,
        currentTid: 200,
      ),
      '回复主楼的新内容',
    );
    expect(
      stripLeadingParentQuote(
        '[quote][pid=0,200,1]Topic[/pid] [b]Post by 楼主[/b]主楼原文[/quote]回复主楼2',
        null,
        stripMainFloor: true,
        currentTid: 200,
      ),
      '回复主楼2',
    );
    // 7. 引用已删除/找不到楼层（非主楼、无 parentPid）时保留引用
    const deletedQuote = '[quote][pid=888,200,1]Reply[/pid]已删楼层[/quote]评论';
    expect(
      stripLeadingParentQuote(
        deletedQuote,
        null,
        stripMainFloor: true,
        currentTid: 200,
      ),
      deletedQuote,
    );
  });

  testWidgets(
    'TopicDetailPage persists tree mode toggle, removes menu item, and exits via banner',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final db = await databaseFactoryMemory.openDatabase(
        'v2018_re_threaded_tree.db',
      );
      addTearDown(() => db.close());
      final storage = AppStorage.forTesting(database: db, prefs: prefs);

      final offlinePage = TopicDetailData(
        topic: Topic(tid: 200, fid: 7, subject: 'RE脉络测试', authorId: 1),
        rows: 3,
        replyPageRows: 20,
        currentRows: 3,
        hotReplies: const [],
        groupList: const {},
        medalList: const {},
        userList: {
          '1': User(uid: 1, username: '楼主'),
          '2': User(uid: 2, username: '甲'),
          '3': User(uid: 3, username: '乙'),
        },
        replyList: {
          '0': _makeReply(pid: 0, lou: 0, content: '主楼正文', authorId: 1),
          '1': _makeReply(pid: 10, lou: 1, content: '父楼层唯一文本XYZ', authorId: 2),
          '2': _makeReply(
            pid: 11,
            lou: 2,
            content:
                '[quote][pid=10,200,1]Reply[/pid] [b]Post by 甲[/b]父楼层唯一文本XYZ[/quote]子回复新内容',
            authorId: 3,
          ),
        },
      );

      final container = ProviderContainer(
        overrides: [appStorageProvider.overrideWithValue(storage)],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            home: TopicDetailPage(
              tid: 200,
              fid: 7,
              subject: 'RE脉络测试',
              offlinePages: [offlinePage],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 右上角菜单中不再包含「切换为递进树阅读」
      await tester.tap(find.byTooltip('帖子选项'));
      await tester.pumpAndSettle();
      expect(find.text('切换为递进树阅读'), findsNothing);
      expect(find.text('切换为常规列表阅读'), findsNothing);
      // 关闭弹窗
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();

      // 点击右上角图标切换到脉络视图，应永久持久化到 settingsProvider
      await tester.tap(find.byTooltip('切换为递进树阅读'));
      await tester.pumpAndSettle();

      expect(container.read(settingsProvider).threadReadMode, ThreadReadMode.tree);
      // 顶部不再显示多余的「脉络视图 / 退出」横条
      expect(find.byType(ThreadedTreeBanner), findsNothing);
      expect(find.text('脉络视图'), findsNothing);
      expect(
        find.textContaining('子回复新内容', findRichText: true),
        findsOneWidget,
      );
      // 父楼层正文只在 #1 出现一次，子回复 #2 中指向父楼层的重复引用已被剥离
      expect(
        find.textContaining('父楼层唯一文本XYZ', findRichText: true),
        findsOneWidget,
      );

      // 再次点击右上角按钮退出脉络视图，同步持久化回 list
      await tester.tap(find.byTooltip('切换为常规列表阅读'));
      await tester.pumpAndSettle();

      expect(container.read(settingsProvider).threadReadMode, ThreadReadMode.list);
    },
  );

  testWidgets('TopicListTile dims visited topic title clearly', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final db = await databaseFactoryMemory.openDatabase(
      'v2018_visited_title.db',
    );
    addTearDown(() => db.close());
    final storage = AppStorage.forTesting(database: db, prefs: prefs);

    final topic = Topic(tid: 300, fid: 7, subject: '已读置灰测试标题', author: '甲');

    await tester.pumpWidget(
      ProviderScope(
        overrides: [appStorageProvider.overrideWithValue(storage)],
        child: MaterialApp(
          home: Scaffold(
            body: Column(
              children: [
                TopicListTile(
                  topic: topic,
                  isVisited: false,
                  onTap: () {},
                ),
                TopicListTile(
                  topic: topic,
                  isVisited: true,
                  onTap: () {},
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final texts = tester.widgetList<Text>(find.text('已读置灰测试标题')).toList();
    expect(texts, hasLength(2));
    final unreadStyle = texts[0].style!;
    final visitedStyle = texts[1].style!;
    expect(unreadStyle.color!.a, greaterThan(0.9));
    expect(visitedStyle.color!.a, closeTo(0.42, 0.02));
    expect(visitedStyle.fontWeight, FontWeight.w400);
  });

  testWidgets('TopicDetailPage renders full untruncated subject below forum chip', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final db = await databaseFactoryMemory.openDatabase(
      'v2020_full_title.db',
    );
    addTearDown(() => db.close());
    final storage = AppStorage.forTesting(database: db, prefs: prefs);

    const longTitle = 'ai基本就中美两国在玩，如何妄想跟人家争第一？靠电力和堆低端芯片能打赢也不是好赢吧，不如做空老美算力泡沫';
    final offlinePage = TopicDetailData(
      topic: Topic(tid: 301, fid: 7, subject: longTitle, authorId: 1),
      rows: 1,
      replyPageRows: 20,
      currentRows: 1,
      hotReplies: const [],
      groupList: const {},
      medalList: const {},
      userList: {'1': User(uid: 1, username: '楼主')},
      replyList: {
        '0': _makeReply(pid: 0, lou: 0, content: '主楼内容', authorId: 1),
      },
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [appStorageProvider.overrideWithValue(storage)],
        child: MaterialApp(
          home: TopicDetailPage(
            tid: 301,
            fid: 7,
            subject: longTitle,
            offlinePages: [offlinePage],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final fullTitleWidget = tester.widget<SelectableText>(
      find.byType(SelectableText),
    );
    expect(fullTitleWidget.data, longTitle);
    expect(fullTitleWidget.maxLines, isNull);
    expect(
      find.descendant(
        of: find.byType(AppBar),
        matching: find.text(longTitle),
      ),
      findsNothing,
    );
  });
}
