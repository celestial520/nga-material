import 'dart:async';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nga_material/data/core/app_database.dart';
import 'package:nga_material/data/hupu/hupu_models.dart';
import 'package:nga_material/data/hupu/hupu_repository.dart';
import 'package:nga_material/data/hupu/hupu_tree_builder.dart';
import 'package:nga_material/providers/app_providers.dart';
import 'package:nga_material/ui/pages/hupu/hupu_topic_detail_page.dart';
import 'package:sembast/sembast_memory.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _MultiPageHupuRepo extends HupuRepository {
  _MultiPageHupuRepo(this.pages) : super(Dio());

  final Map<int, HupuTopicDetail> pages;
  final List<int> requestedPages = [];
  Completer<void>? page2Gate;

  @override
  HupuTopicDetail? getCachedTopicDetail(String tid, {int page = 1}) => null;

  @override
  Future<HupuTopicDetail> fetchTopicDetail(
    String tid, {
    int page = 1,
    bool forceRefresh = false,
  }) async {
    requestedPages.add(page);
    if (page == 2 && page2Gate != null) {
      await page2Gate!.future;
    }
    return pages[page] ?? pages[1]!;
  }
}

HupuReply _reply({
  required String pid,
  int? floor,
  String author = 'JR',
  required String content,
  String? quotePid,
  String? timeText,
}) {
  return HupuReply(
    pid: pid,
    floor: floor,
    author: author,
    contentHtml: '<p>$content</p>',
    plainText: content,
    quotePid: quotePid,
    timeText: timeText ?? '1分钟前',
  );
}

void main() {
  group('v2.0.47 虎扑递进树去重与翻页防重复', () {
    test('mergeHupuReplies 按真实 pid、正数楼层号与合成节点指纹三重去重', () {
      final page1 = [
        _reply(pid: '1001', floor: 1, author: 'A', content: '一楼'),
        _reply(pid: 'r_1_1', floor: 2, author: 'B', content: '二楼合成ID'),
        _reply(pid: 'r_1_2', floor: null, author: 'C', content: '无楼层合成ID'),
      ];
      final page2 = [
        // 真实 pid 重复
        _reply(pid: '1001', floor: 1, author: 'A', content: '一楼'),
        // 合成 pid 随页码变了，但 floor=2 相同 -> 必须去重
        _reply(pid: 'r_2_0', floor: 2, author: 'B', content: '二楼合成ID'),
        // 合成 pid 随页码变了且无 floor，但作者+时间+正文一致 -> 必须去重
        _reply(pid: 'r_2_1', floor: null, author: 'C', content: '无楼层合成ID'),
        // 真正的新楼层
        _reply(pid: '1004', floor: 4, author: 'D', content: '四楼新回复'),
      ];

      final res = mergeHupuReplies(page1, page2);
      expect(res.addedCount, 1);
      expect(res.replies.length, 4);
      expect(res.replies.last.pid, '1004');
    });

    test('buildHupuThreadedTree 对重复楼层做防御性去重，不会产出重复节点', () {
      final dirty = [
        _reply(pid: 'r_1_0', floor: 1, author: 'A', content: '一楼'),
        _reply(pid: 'r_2_0', floor: 1, author: 'A', content: '一楼'),
        _reply(pid: '2002', floor: 2, author: 'B', content: '二楼', quotePid: 'r_1_0'),
      ];
      final nodes = buildHupuThreadedTree(dirty);
      expect(nodes.length, 2);
      expect(nodes.map((n) => n.reply.floor).toList(), [1, 2]);
    });

    testWidgets(
      'HupuTopicDetailPage 递进树翻页遇到重复页自动截停，且跨页引用插到上方时锚点补偿避免回顶重复',
      (tester) async {
        SharedPreferences.setMockInitialValues({'hupu_tree_mode': true});
        final prefs = await SharedPreferences.getInstance();
        final db = await databaseFactoryMemory.openDatabase(
          'v2047_hupu_tree_${DateTime.now().microsecondsSinceEpoch}.db',
        );
        addTearDown(() => db.close());
        final storage = AppStorage.forTesting(database: db, prefs: prefs);

        final p1Replies = List<HupuReply>.generate(
          10,
          (i) => _reply(
            pid: 'p1_${i + 1}',
            floor: i + 1,
            author: 'User${i + 1}',
            content: '第1页第${i + 1}楼正文内容，占一定高度便于滚动测试。' * 3,
          ),
        );
        // 第 2 页前 5 条全部引用第 1 页第 1 楼（递进树会把它们插到列表最前面！）
        final p2Replies = [
          for (var i = 0; i < 5; i++)
            _reply(
              pid: 'p2_q_$i',
              floor: 11 + i,
              author: 'Quoter$i',
              content: '引用1楼的新回复 $i，应该被插到列表上方且通过锚点补偿不顶回旧楼层。' * 3,
              quotePid: 'p1_1',
            ),
          _reply(
            pid: 'p2_tail',
            floor: 16,
            author: 'TailUser',
            content: '第2页末尾独立楼层',
          ),
        ];

        final repo = _MultiPageHupuRepo({
          1: HupuTopicDetail(
            tid: '99999',
            title: '虎扑递进树翻页测试',
            author: '楼主',
            contentHtml: '<p>主楼内容</p>',
            page: 1,
            maxPage: 3,
            replies: p1Replies,
          ),
          2: HupuTopicDetail(
            tid: '99999',
            title: '虎扑递进树翻页测试',
            author: '楼主',
            contentHtml: '<p>主楼内容</p>',
            page: 2,
            maxPage: 3,
            replies: p2Replies,
          ),
          // 第 3 页故意返回与第 1 页完全重复的内容，验证自动截停
          3: HupuTopicDetail(
            tid: '99999',
            title: '虎扑递进树翻页测试',
            author: '楼主',
            contentHtml: '<p>主楼内容</p>',
            page: 3,
            maxPage: 5,
            replies: p1Replies,
          ),
        });

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              appStorageProvider.overrideWithValue(storage),
              hupuRepositoryProvider.overrideWithValue(repo),
            ],
            child: const MaterialApp(
              home: HupuTopicDetailPage(tid: '99999', initialTreeMode: true),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(repo.requestedPages, [1]);

        // 滚到第 1 页底部，先完成滚动帧布局，再让第 2 页网络响应到达
        repo.page2Gate = Completer<void>();
        final scrollView = find.byType(CustomScrollView);
        final scrollState = tester.widget<CustomScrollView>(scrollView);
        final ctrl = scrollState.controller!;
        final beforeOffset = ctrl.position.maxScrollExtent;
        ctrl.jumpTo(beforeOffset);
        await tester.pump();
        repo.page2Gate!.complete();
        await tester.pumpAndSettle();

        expect(repo.requestedPages, contains(2));
        // 第 2 页有 5 条回复插在了 1 楼下面（当前视口上方），锚点补偿应使 offset 显著增大（向下同步偏移），不会回顶重看旧楼层
        expect(ctrl.offset, greaterThan(beforeOffset));

        // 继续滚到底部触发第 3 页（返回全重复数据）
        ctrl.jumpTo(ctrl.position.maxScrollExtent);
        await tester.pumpAndSettle();
        expect(repo.requestedPages, contains(3));
        // 截停后再次滚到底部不应继续请求第 4 页，回顶可见脉络回复总数仍为 10 + 6 = 16
        ctrl.jumpTo(ctrl.position.maxScrollExtent);
        await tester.pumpAndSettle();
        expect(repo.requestedPages.contains(4), isFalse);
        ctrl.jumpTo(0);
        await tester.pumpAndSettle();
        expect(find.text('脉络回复 (16)'), findsOneWidget);
      },
    );
  });
}
