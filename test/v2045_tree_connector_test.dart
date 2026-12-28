import 'package:flutter_test/flutter_test.dart';
import 'package:nga_material/data/hupu/hupu_models.dart';
import 'package:nga_material/data/hupu/hupu_tree_builder.dart';
import 'package:nga_material/data/models/topic_detail.dart';
import 'package:nga_material/parser/thread_tree_builder.dart';

Reply _ngaReply({
  required int pid,
  required int lou,
  required String content,
}) {
  return Reply(
    pid: pid,
    tid: 1000,
    lou: lou,
    authorId: 1000 + pid,
    content: content,
    commentList: const [],
    attachmentList: const [],
  );
}

HupuReply _hupuReply({
  required String pid,
  required int floor,
  required String author,
  required String content,
  String? quotePid,
}) {
  return HupuReply(
    pid: pid,
    floor: floor,
    author: author,
    contentHtml: '<p>$content</p>',
    timeText: '16小时前',
    quotePid: quotePid,
  );
}

void main() {
  group('v2.0.45 NGA 递进树深层扁平化连线连续性', () {
    test('单链超过最大缩进深度(0..6)时，中间压平节点父干线持续向下不断节', () {
      // 模拟截图 #61 -> #65 -> #67 的深层单链对话（depth 0..6，maxDepth = 4）
      final replies = <Reply>[
        _ngaReply(pid: 0, lou: 0, content: '主楼'),
        _ngaReply(pid: 101, lou: 10, content: '根回复'),
        _ngaReply(
          pid: 102,
          lou: 20,
          content: '[quote][pid=101,1000,1]Reply[/pid] root[/quote]第1层',
        ),
        _ngaReply(
          pid: 103,
          lou: 30,
          content: '[quote][pid=102,1000,1]Reply[/pid] d1[/quote]第2层',
        ),
        _ngaReply(
          pid: 104,
          lou: 40,
          content: '[quote][pid=103,1000,1]Reply[/pid] d2[/quote]第3层',
        ),
        _ngaReply(
          pid: 105,
          lou: 61,
          content: '[quote][pid=104,1000,1]Reply[/pid] d3[/quote]#61',
        ),
        _ngaReply(
          pid: 106,
          lou: 65,
          content: '[quote][pid=105,1000,1]Reply[/pid] #61[/quote]#65',
        ),
        _ngaReply(
          pid: 107,
          lou: 67,
          content: '[quote][pid=106,1000,1]Reply[/pid] #65[/quote]#67',
        ),
      ];

      final tree = buildThreadedTree(replies, 1000, maxDepth: 4);
      expect(tree.nodes.length, 7);

      final n61 = tree.nodes.firstWhere((n) => n.reply.lou == 61);
      final n65 = tree.nodes.firstWhere((n) => n.reply.lou == 65);
      final n67 = tree.nodes.firstWhere((n) => n.reply.lou == 67);

      // 均已达到视觉深度上限 4，不再开新子列
      expect(n61.depth, 4);
      expect(n65.depth, 4);
      expect(n67.depth, 4);
      expect(n61.hasChildren, isFalse);
      expect(n65.hasChildren, isFalse);
      expect(n67.hasChildren, isFalse);

      // 关键修复：#61 与 #65 后面还有压平后的子节点，父干线必须向下延续（isLastSibling == false）
      expect(n61.isLastSibling, isFalse);
      expect(n65.isLastSibling, isFalse);
      // 仅最终节点 #67 在拐角处收尾
      expect(n67.isLastSibling, isTrue);
      expect(n67.isLastInTree, isTrue);
    });

    test('最大缩进深度存在同级分支(A->A1, B)时，A1 到 B 之间不断节', () {
      final replies = <Reply>[
        _ngaReply(pid: 0, lou: 0, content: '主楼'),
        _ngaReply(pid: 201, lou: 1, content: 'd0'),
        _ngaReply(
          pid: 202,
          lou: 2,
          content: '[quote][pid=201,1000,1]Reply[/pid] d0[/quote]d1',
        ),
        _ngaReply(
          pid: 203,
          lou: 3,
          content: '[quote][pid=202,1000,1]Reply[/pid] d1[/quote]d2',
        ),
        _ngaReply(
          pid: 204,
          lou: 4,
          content: '[quote][pid=203,1000,1]Reply[/pid] d2[/quote]d3',
        ),
        // d3 的两个子节点 A(205) 和 B(207)，其中 A 下还有子孙 A1(206)
        _ngaReply(
          pid: 205,
          lou: 5,
          content: '[quote][pid=204,1000,1]Reply[/pid] d3[/quote]A',
        ),
        _ngaReply(
          pid: 206,
          lou: 6,
          content: '[quote][pid=205,1000,1]Reply[/pid] A[/quote]A1',
        ),
        _ngaReply(
          pid: 207,
          lou: 7,
          content: '[quote][pid=204,1000,1]Reply[/pid] d3[/quote]B',
        ),
      ];

      final tree = buildThreadedTree(replies, 1000, maxDepth: 4);
      final nodeA = tree.nodes.firstWhere((n) => n.reply.pid == 205);
      final nodeA1 = tree.nodes.firstWhere((n) => n.reply.pid == 206);
      final nodeB = tree.nodes.firstWhere((n) => n.reply.pid == 207);

      expect(nodeA.depth, 4);
      expect(nodeA1.depth, 4);
      expect(nodeB.depth, 4);
      expect(nodeA.isLastSibling, isFalse);
      // 关键修复：A1 虽然是 A 的唯一子节点，但同一视觉列下方紧跟着兄弟 B，不能提前截断竖线
      expect(nodeA1.isLastSibling, isFalse);
      expect(nodeB.isLastSibling, isTrue);
      expect(nodeB.isLastInTree, isTrue);
    });
  });

  group('v2.0.45 虎扑递进树深层扁平化连线连续性', () {
    test('单链超过最大缩进深度时，hasChildren 在上限处收口且父干线不断节', () {
      final replies = <HupuReply>[
        _hupuReply(pid: 'h0', floor: 1, author: 'U0', content: 'd0'),
        _hupuReply(
          pid: 'h1',
          floor: 2,
          author: 'U1',
          content: 'd1',
          quotePid: 'h0',
        ),
        _hupuReply(
          pid: 'h2',
          floor: 3,
          author: 'U2',
          content: 'd2',
          quotePid: 'h1',
        ),
        _hupuReply(
          pid: 'h3',
          floor: 4,
          author: 'U3',
          content: 'd3',
          quotePid: 'h2',
        ),
        _hupuReply(
          pid: 'h4',
          floor: 5,
          author: 'U4',
          content: 'd4',
          quotePid: 'h3',
        ),
        _hupuReply(
          pid: 'h5',
          floor: 6,
          author: 'U5',
          content: 'd5',
          quotePid: 'h4',
        ),
        _hupuReply(
          pid: 'h6',
          floor: 7,
          author: 'U6',
          content: 'd6',
          quotePid: 'h5',
        ),
      ];

      final nodes = buildHupuThreadedTree(replies);
      expect(nodes.length, 7);

      final n4 = nodes.firstWhere((n) => n.reply.pid == 'h4');
      final n5 = nodes.firstWhere((n) => n.reply.pid == 'h5');
      final n6 = nodes.firstWhere((n) => n.reply.pid == 'h6');

      expect(n4.depth, kHupuTreeMaxVisualDepth);
      expect(n5.depth, kHupuTreeMaxVisualDepth);
      expect(n6.depth, kHupuTreeMaxVisualDepth);

      // 到达上限后不得绘制子列悬空圆点与短竖线
      expect(n4.hasChildren, isFalse);
      expect(n5.hasChildren, isFalse);
      expect(n6.hasChildren, isFalse);

      // 父干线贯穿 h4 -> h5 -> h6，仅在 h6 处收尾
      expect(n4.isLastSibling, isFalse);
      expect(n5.isLastSibling, isFalse);
      expect(n6.isLastSibling, isTrue);

      // isLastInTree 仅在最终叶子 h6 为 true
      expect(n4.isLastInTree, isFalse);
      expect(n5.isLastInTree, isFalse);
      expect(n6.isLastInTree, isTrue);
    });

    test('最大缩进深度存在同级分支(A->A1, B)时，A1 到 B 之间不断节', () {
      final replies = <HupuReply>[
        _hupuReply(pid: 'b0', floor: 1, author: 'U0', content: 'd0'),
        _hupuReply(
          pid: 'b1',
          floor: 2,
          author: 'U1',
          content: 'd1',
          quotePid: 'b0',
        ),
        _hupuReply(
          pid: 'b2',
          floor: 3,
          author: 'U2',
          content: 'd2',
          quotePid: 'b1',
        ),
        _hupuReply(
          pid: 'b3',
          floor: 4,
          author: 'U3',
          content: 'd3',
          quotePid: 'b2',
        ),
        _hupuReply(
          pid: 'bA',
          floor: 5,
          author: 'UA',
          content: 'A',
          quotePid: 'b3',
        ),
        _hupuReply(
          pid: 'bA1',
          floor: 6,
          author: 'UA1',
          content: 'A1',
          quotePid: 'bA',
        ),
        _hupuReply(
          pid: 'bB',
          floor: 7,
          author: 'UB',
          content: 'B',
          quotePid: 'b3',
        ),
      ];

      final nodes = buildHupuThreadedTree(replies);
      final nodeA = nodes.firstWhere((n) => n.reply.pid == 'bA');
      final nodeA1 = nodes.firstWhere((n) => n.reply.pid == 'bA1');
      final nodeB = nodes.firstWhere((n) => n.reply.pid == 'bB');

      expect(nodeA.hasChildren, isFalse);
      expect(nodeA.isLastSibling, isFalse);
      expect(nodeA1.isLastSibling, isFalse);
      expect(nodeA1.isLastInTree, isFalse);
      expect(nodeB.isLastSibling, isTrue);
      expect(nodeB.isLastInTree, isTrue);
    });
  });
}
