import '../data/models/topic_detail.dart';

/// 楼层正文开头解析出的主引用目标。
///
/// 只描述「这一楼在回复谁」，不涉及用户昵称等展示信息，便于纯逻辑单测。
class QuoteRef {
  const QuoteRef({
    this.targetPid,
    this.targetTid,
    this.isMainFloor = false,
    this.crossTopic = false,
  });

  /// 被引用楼层的 pid（`[pid=A,B,C]` 里的 A）。引用主楼时为 null。
  final int? targetPid;

  /// 被引用帖子 / 楼层所在帖的 tid（`[pid=A,B,C]` 里的 B 或 `[tid=T]` 的 T）。
  final int? targetTid;

  /// 是否引用主楼（`[tid=T]Topic[/tid]` 或 `[pid=0,T,1]`）。
  final bool isMainFloor;

  /// 是否跨帖引用（目标 tid 与当前帖不同），这类引用一律视为顶层根。
  final bool crossTopic;
}

/// 递进树第二层（平铺在顶层根下）的一个后代节点。
class ThreadChildNode {
  const ThreadChildNode({
    required this.reply,
    this.parentPid,
    this.parentAuthor,
  });

  final Reply reply;

  /// 本节点直接回复的楼层 pid（可能是树中的中间节点，而非顶层根）。
  final int? parentPid;

  /// 直接回复对象的作者 uid，UI 可据此解析昵称显示「回复 @xxx →」。
  final int? parentAuthor;
}

/// 递进树第一层：一个顶层根 + 任意深度、统一平铺的后代。
class ThreadRootNode {
  ThreadRootNode({
    required this.reply,
    required List<ThreadChildNode> children,
  }) : children = List.unmodifiable(children);

  final Reply reply;
  final List<ThreadChildNode> children;

  /// 后代超过 3 条时默认折叠，只展示前 2 条。
  bool get collapsedByDefault => children.length > 3;

  int get visibleCount => collapsedByDefault ? 2 : children.length;

  List<ThreadChildNode> get visibleChildren =>
      children.take(visibleCount).toList();

  int get hiddenCount =>
      collapsedByDefault ? children.length - visibleCount : 0;
}

/// 两层递进树：主楼置顶 + 若干顶层根。
class ThreadTreeData {
  ThreadTreeData({
    this.mainFloor,
    required List<ThreadRootNode> roots,
  }) : roots = List.unmodifiable(roots);

  final Reply? mainFloor;
  final List<ThreadRootNode> roots;

  bool get isEmpty => mainFloor == null && roots.isEmpty;

  int get rootCount => roots.length;

  int get descendantCount =>
      roots.fold<int>(0, (sum, r) => sum + r.children.length);
}

/// 楼中楼递进树的纯逻辑构建器。
class ThreadTreeBuilder {
  ThreadTreeBuilder._();

  static final _reReplyToPid = RegExp(
    r'^\[b\]\s*Reply to\s*\[pid=(\d+),(\d+),(\d+)\]',
  );
  static final _rePid = RegExp(r'^\[pid=(\d+),(\d+),(\d+)\]');
  static final _reTid = RegExp(r'^\[tid=(\d+)\]');

  /// 从正文开头提取第一个有效引用头。
  ///
  /// 兼容：
  /// - `[quote][pid=A,B,C]Reply[/pid]...[/quote]`
  /// - `[b]Reply to [pid=A,B,C]Reply[/pid] Post by ...`（`[/b]` 前粘连正文也可）
  /// - `[tid=T]Topic[/tid]`、`[pid=0,T,1]`（引用主楼）
  ///
  /// 若 `B != currentTid` 或 `T != currentTid`，标记为跨帖引用。
  static QuoteRef? extractPrimaryQuoteRef(String content, int currentTid) {
    var s = content.trimLeft();
    if (s.startsWith('[quote]')) {
      s = s.substring('[quote]'.length).trimLeft();
    }

    final tidMatch = _reTid.firstMatch(s);
    if (tidMatch != null) {
      final t = int.tryParse(tidMatch.group(1) ?? '');
      if (t != null) {
        return QuoteRef(
          targetTid: t,
          isMainFloor: true,
          crossTopic: _isCrossTopic(t, currentTid),
        );
      }
    }

    final pidMatch = _reReplyToPid.firstMatch(s) ?? _rePid.firstMatch(s);
    if (pidMatch == null) return null;
    final a = int.tryParse(pidMatch.group(1) ?? '');
    if (a == null) return null;
    final b = int.tryParse(pidMatch.group(2) ?? '');
    final cross = b == null ? false : _isCrossTopic(b, currentTid);
    if (a == 0) {
      return QuoteRef(targetTid: b, isMainFloor: true, crossTopic: cross);
    }
    return QuoteRef(targetPid: a, targetTid: b, crossTopic: cross);
  }

  static bool _isCrossTopic(int tid, int currentTid) =>
      tid > 0 && tid != currentTid;

  /// 构建两层递进树。
  ///
  /// - 主楼（`lou == 0`）单独置顶，不挂载子节点。
  /// - [onlyAuthorId] 不为空时先按作者过滤（主楼保留）；被过滤父楼层的
  ///   子楼层因目标不在集合内会自动提升为顶层根。
  /// - 无有效引用 / 引用主楼 / 跨帖 / 目标不存在 / 自引用 / 成环 -> 顶层根。
  /// - 每个根的任意深度后代统一平铺，按 lou 升序；子节点记录其直接回复对象。
  static ThreadTreeData buildThreadTree(
    List<Reply> replies,
    int currentTid, {
    int? onlyAuthorId,
  }) {
    Reply? main;
    final candidates = <Reply>[];
    for (final r in replies) {
      if (r.lou == 0) {
        main ??= r;
        continue;
      }
      if (onlyAuthorId != null && r.authorId != onlyAuthorId) continue;
      candidates.add(r);
    }

    final byPid = <int, Reply>{};
    for (final r in candidates) {
      if (r.pid != null) byPid.putIfAbsent(r.pid!, () => r);
    }

    // 每个候选楼层的直接父楼层（null 表示没有有效父节点 -> 顶层根）。
    final parentOf = <Reply, Reply?>{};
    for (final r in candidates) {
      final ref = extractPrimaryQuoteRef(r.content, currentTid);
      if (ref == null || ref.isMainFloor || ref.crossTopic) {
        parentOf[r] = null;
        continue;
      }
      final target = ref.targetPid == null ? null : byPid[ref.targetPid];
      if (target == null ||
          identical(target, r) ||
          identical(target, main)) {
        parentOf[r] = null;
      } else {
        parentOf[r] = target;
      }
    }

    // 沿父链上溯找到顶层根，遇到环则把当前节点提升为根。
    Reply rootOf(Reply start) {
      var cur = start;
      final seen = <Reply>{};
      while (true) {
        if (!seen.add(cur)) return cur;
        final p = parentOf[cur];
        if (p == null) return cur;
        cur = p;
      }
    }

    final rootByReply = <Reply, Reply>{};
    for (final r in candidates) {
      rootByReply[r] = rootOf(r);
    }

    final rootReplies = candidates
        .where((r) => identical(rootByReply[r], r))
        .toList()
      ..sort(_byLou);

    final childrenByRoot = <Reply, List<Reply>>{};
    for (final r in candidates) {
      final root = rootByReply[r]!;
      if (identical(root, r)) continue;
      childrenByRoot.putIfAbsent(root, () => []).add(r);
    }

    final roots = <ThreadRootNode>[];
    for (final root in rootReplies) {
      final childReplies = List<Reply>.of(childrenByRoot[root] ?? const <Reply>[])
        ..sort(_byLou);
      final children = <ThreadChildNode>[];
      for (final child in childReplies) {
        final parent = parentOf[child];
        children.add(
          ThreadChildNode(
            reply: child,
            parentPid: parent?.pid ?? _quotedPid(child, currentTid),
            parentAuthor: parent?.authorId,
          ),
        );
      }
      roots.add(ThreadRootNode(reply: root, children: children));
    }

    return ThreadTreeData(mainFloor: main, roots: roots);
  }

  static int _byLou(Reply a, Reply b) => (a.lou ?? 0).compareTo(b.lou ?? 0);

  /// 父节点被过滤时，子节点已升根；这里仅在展示层兜底取引用头里的 pid。
  static int? _quotedPid(Reply reply, int currentTid) {
    final ref = extractPrimaryQuoteRef(reply.content, currentTid);
    return ref?.targetPid;
  }
}
