import 'package:flutter_test/flutter_test.dart';
import 'package:nga_material/core/thread_read_mode.dart';
import 'package:nga_material/data/models/favorite_folder.dart';
import 'package:nga_material/data/models/topic_detail.dart';
import 'package:nga_material/data/models/vote.dart';
import 'package:nga_material/parser/thread_tree_builder.dart';

Reply _reply({
  required int lou,
  int? pid,
  int? authorId,
  String content = '',
}) {
  return Reply(
    content: content,
    lou: lou,
    pid: pid ?? lou,
    authorId: authorId ?? 100 + lou,
    tid: 999,
    commentList: const [],
    attachmentList: const [],
  );
}

void main() {
  group('ThreadTreeBuilder extractPrimaryQuoteRef', () {
    test('parses [quote][pid=A,B,C]Reply header', () {
      final ref = ThreadTreeBuilder.extractPrimaryQuoteRef(
        '[quote][pid=100,999,0]Reply[/pid] [b]Post by x:[/b] hi[/quote]',
        999,
      );
      expect(ref, isNotNull);
      expect(ref!.targetPid, 100);
      expect(ref.targetTid, 999);
      expect(ref.crossTopic, isFalse);
      expect(ref.isMainFloor, isFalse);
    });

    test('parses Reply-to header with glued content before [/b]', () {
      final ref = ThreadTreeBuilder.extractPrimaryQuoteRef(
        '[b]Reply to [pid=200,999,3]Reply[/pid] Post by [uid=1]a[/uid] (x) glued text[/b]body',
        999,
      );
      expect(ref, isNotNull);
      expect(ref!.targetPid, 200);
      expect(ref.crossTopic, isFalse);
    });

    test('parses [tid=T]Topic and [pid=0,T,1] as main floor', () {
      final a = ThreadTreeBuilder.extractPrimaryQuoteRef(
        '[tid=999]Topic[/tid] text',
        999,
      );
      expect(a!.isMainFloor, isTrue);
      final b = ThreadTreeBuilder.extractPrimaryQuoteRef(
        '[pid=0,999,1]Topic[/pid] text',
        999,
      );
      expect(b!.isMainFloor, isTrue);
      expect(b.crossTopic, isFalse);
    });

    test('marks cross-topic quote', () {
      final ref = ThreadTreeBuilder.extractPrimaryQuoteRef(
        '[quote][pid=100,777,0]Reply[/pid][/quote]',
        999,
      );
      expect(ref!.crossTopic, isTrue);
    });

    test('returns null for plain content', () {
      expect(
        ThreadTreeBuilder.extractPrimaryQuoteRef('just a normal floor', 999),
        isNull,
      );
    });
  });

  group('ThreadTreeBuilder buildThreadTree', () {
    test('pins main floor to top with no children attached', () {
      final replies = [
        _reply(lou: 0, pid: 1, authorId: 1, content: 'main'),
        _reply(lou: 1, pid: 10),
        _reply(lou: 2, pid: 20),
      ];
      final tree = ThreadTreeBuilder.buildThreadTree(replies, 999);
      expect(tree.mainFloor!.lou, 0);
      expect(tree.roots.length, 2);
      // 主楼不作为任何节点的父，两个无引用楼层各自升根。
      expect(tree.descendantCount, 0);
    });

    test('flattens multi-level descendants under the top root by lou', () {
      final replies = [
        _reply(lou: 0, pid: 1, authorId: 1),
        _reply(lou: 1, pid: 10, authorId: 200), // 顶层根
        _reply(lou: 2, pid: 20, authorId: 201,
            content: '[quote][pid=10,999,0]Reply[/pid][/quote] me'),
        _reply(lou: 3, pid: 30, authorId: 202,
            content: '[quote][pid=20,999,0]Reply[/pid][/quote] me'),
        _reply(lou: 4, pid: 40, authorId: 203), // 另一个顶层根
      ];
      final tree = ThreadTreeBuilder.buildThreadTree(replies, 999);
      expect(tree.rootCount, 2);
      final root = tree.roots.firstWhere((r) => r.reply.pid == 10);
      expect(root.children.map((c) => c.reply.lou), [2, 3]);
      // 孙节点记录的是直接父（20）而非顶层根（10）。
      final grand = root.children.firstWhere((c) => c.reply.pid == 30);
      expect(grand.parentPid, 20);
      expect(grand.parentAuthor, 201);
    });

    test('promotes orphan/cross-topic/self-ref/cycle floors to top roots', () {
      final replies = [
        _reply(lou: 0, pid: 1, authorId: 1),
        _reply(lou: 1, pid: 10, content: '[pid=999999,999,0]x'), // 目标不存在
        _reply(lou: 2, pid: 20, content: '[pid=10,777,0]x'), // 跨帖
        _reply(lou: 3, pid: 30, content: '[pid=30,999,0]x'), // 自引用
      ];
      final tree = ThreadTreeBuilder.buildThreadTree(replies, 999);
      expect(tree.rootCount, 3);
      expect(tree.descendantCount, 0);
    });

    test('onlyAuthorId filters others and promotes their children', () {
      final replies = [
        _reply(lou: 0, pid: 1, authorId: 1),
        _reply(lou: 1, pid: 10, authorId: 55), // 被过滤
        _reply(lou: 2, pid: 20, authorId: 77,
            content: '[quote][pid=10,999,0]Reply[/pid][/quote]'), // 保留，父被过滤
        _reply(lou: 3, pid: 30, authorId: 77),
      ];
      final tree = ThreadTreeBuilder.buildThreadTree(
        replies,
        999,
        onlyAuthorId: 77,
      );
      expect(tree.mainFloor!.authorId, 1);
      expect(tree.rootCount, 2);
      expect(tree.roots.map((r) => r.reply.lou), [2, 3]);
    });

    test('collapses when more than 3 descendants, shows first 2', () {
      final replies = [
        _reply(lou: 0, pid: 1, authorId: 1),
        _reply(lou: 1, pid: 10),
        for (var i = 2; i <= 6; i++)
          _reply(
            lou: i,
            pid: 10 + i,
            content: '[quote][pid=10,999,0]Reply[/pid][/quote]',
          ),
      ];
      final tree = ThreadTreeBuilder.buildThreadTree(replies, 999);
      final root = tree.roots.single;
      expect(root.children.length, 5);
      expect(root.collapsedByDefault, isTrue);
      expect(root.visibleCount, 2);
      expect(root.hiddenCount, 3);
    });

    test('keeps all when exactly 3 descendants', () {
      final replies = [
        _reply(lou: 0, pid: 1, authorId: 1),
        _reply(lou: 1, pid: 10),
        for (var i = 2; i <= 4; i++)
          _reply(
            lou: i,
            pid: 10 + i,
            content: '[quote][pid=10,999,0]Reply[/pid][/quote]',
          ),
      ];
      final tree = ThreadTreeBuilder.buildThreadTree(replies, 999);
      final root = tree.roots.single;
      expect(root.children.length, 3);
      expect(root.collapsedByDefault, isFalse);
      expect(root.visibleCount, 3);
    });
  });

  group('VoteParser', () {
    test('decodes key~value options and stats', () {
      const raw = '1~苹果~2~香蕉~_1~10,0,8~_2~5,0,8~max_select~1~type~0~end~1700000000~opt~0~done~0';
      final data = VoteParser.parse(raw)!;
      expect(data.options.length, 2);
      expect(data.options[0].title, '苹果');
      expect(data.options[0].votes, 10);
      expect(data.options[1].title, '香蕉');
      expect(data.options[1].votes, 5);
      expect(data.maxSelect, 1);
      expect(data.type, 0);
      expect(data.end, 1700000000);
      expect(data.totalVotes, 15);
      expect(data.totalVoters, 8);
      expect(data.isMultiSelect, isFalse);
    });

    test('percent uses one-decimal floor', () {
      const raw = '1~A~2~B~3~C~_1~1,0,3~_2~1,0,3~_3~1,0,3';
      final data = VoteParser.parse(raw)!;
      expect(data.totalVotes, 3);
      expect(data.percentOf(data.options[0]), 33.3);
    });

    test('handles multi-select and stats before titles', () {
      const raw = '_1~7,0,9~_2~3,0,9~1~甲~2~乙~max_select~2~type~0';
      final data = VoteParser.parse(raw)!;
      expect(data.options.length, 2);
      expect(data.isMultiSelect, isTrue);
      expect(data.maxSelect, 2);
      expect(data.options.firstWhere((o) => o.id == '1').votes, 7);
      expect(data.options.firstWhere((o) => o.id == '2').title, '乙');
    });

    test('tolerates empty / malformed strings', () {
      expect(VoteParser.parse(null), isNull);
      expect(VoteParser.parse(''), isNull);
      expect(VoteParser.parse('onlyone'), isNull);
      expect(VoteParser.parse('max_select~1~type~0'), isNull);
    });

    test('mergeVotes increments only voted options', () {
      const raw = '1~A~2~B~_1~10,0,8~_2~5,0,8~max_select~1';
      final merged = VoteParser.mergeVotes(raw, const ['2']);
      final data = VoteParser.parse(merged)!;
      expect(data.options.firstWhere((o) => o.id == '1').votes, 10);
      expect(data.options.firstWhere((o) => o.id == '2').votes, 6);
    });
  });

  group('FavoriteFolder', () {
    test('parses result array with default flag', () {
      final folders = parseFavoriteFolders({
        'result': [
          {'id': '0', 'name': '默认收藏夹', 'length': 12, 'default': 1},
          {'id': '5', 'name': '技术', 'length': 3, 'default': 0},
        ],
      });
      expect(folders.length, 2);
      expect(folders.first.isDefault, isTrue);
      expect(folders.first.id, '0');
      expect(folders.last.name, '技术');
      expect(folders.last.length, 3);
    });

    test('parses indexed map and string default flag', () {
      final folders = parseFavoriteFolders({
        'result': {
          '0': {'id': '2', 'name': 'A', 'length': '4', 'default': '1'},
        },
      });
      expect(folders.single.isDefault, isTrue);
      expect(folders.single.length, 4);
    });

    test('copyWith and equality', () {
      const folder = FavoriteFolder(id: '3', name: 'X', length: 1);
      final renamed = folder.copyWith(name: 'Y');
      expect(renamed.id, '3');
      expect(renamed.name, 'Y');
      expect(renamed, isNot(folder));
      expect(FavoriteFolder.fromJson(folder.toJson()), folder);
    });
  });

  group('ThreadReadMode', () {
    test('defaults to list for unknown keys', () {
      expect(ThreadReadMode.fromKey(null), ThreadReadMode.list);
      expect(ThreadReadMode.fromKey('tree'), ThreadReadMode.tree);
      expect(ThreadReadMode.fromKey('bogus'), ThreadReadMode.list);
      expect(ThreadReadMode.tree.label, '递进树');
    });
  });
}
