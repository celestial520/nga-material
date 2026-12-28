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

  static final _reLeadingNoise = RegExp(
    r'^(?:\s|<br\s*/?>)+',
    caseSensitive: false,
  );
  static final _reReplyToPid = RegExp(
    r'^\[b\]\s*Reply to\s*\[pid=(\d+),(\d+),(\d+)\]',
    caseSensitive: false,
  );
  static final _reReplyToTid = RegExp(
    r'^\[b\]\s*Reply to\s*\[tid=(\d+)\]',
    caseSensitive: false,
  );
  static final _rePid = RegExp(
    r'^\[pid=(\d+),(\d+),(\d+)\]',
    caseSensitive: false,
  );
  static final _reTid = RegExp(r'^\[tid=(\d+)\]', caseSensitive: false);

  /// 从正文开头提取第一个有效引用头。
  ///
  /// 兼容：
  /// - `[quote][pid=A,B,C]Reply[/pid]...[/quote]`
  /// - `[b]Reply to [pid=A,B,C]Reply[/pid] Post by ...`（`[/b]` 前粘连正文也可）
  /// - `[tid=T]Topic[/tid]`、`[b]Reply to [tid=T]Topic[/tid]`、`[pid=0,T,1]`（引用主楼）
  ///
  /// 若 `B != currentTid` 或 `T != currentTid`，标记为跨帖引用。
  static QuoteRef? extractPrimaryQuoteRef(String content, int currentTid) {
    var s = content.replaceFirst(_reLeadingNoise, '');
    if (s.length >= 7 && s.substring(0, 7).toLowerCase() == '[quote]') {
      s = s.substring(7).replaceFirst(_reLeadingNoise, '');
    }

    final tidMatch = _reReplyToTid.firstMatch(s) ?? _reTid.firstMatch(s);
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


/// RE 脉络视图中的单个扁平 DFS 节点，携带绘制连线所需的全部拓扑信息。
class ThreadedTreeNode {
  const ThreadedTreeNode({
    required this.reply,
    required this.depth,
    required this.trueDepth,
    this.parentPid,
    required this.hasChildren,
    required this.isLastSibling,
    required this.ancestorHasMore,
    required this.isLastInTree,
  });

  final Reply reply;

  /// 视觉缩进层级（0 为顶层根，子回复范围 1..maxDepth）。
  final int depth;

  /// 真实回复嵌套深度（不受 maxDepth 截断）。
  final int trueDepth;

  /// 直接父楼层 pid（顶层根为 null）。
  final int? parentPid;

  /// 该节点下方是否直接挂有子回复（用于绘制圆点与向下干线）。
  final bool hasChildren;

  /// 是否为父节点的最后一个直接子节点（决定父干线在此处弯折收尾还是继续向下）。
  final bool isLastSibling;

  /// 长度等于 [depth]：第 c 位表示祖先列 c 是否仍有后续兄弟节点需要贯穿竖线。
  final List<bool> ancestorHasMore;

  /// 是否为整棵根树的最后一个节点（仅在树末尾显示分隔线）。
  final bool isLastInTree;
}

/// RE 风格多级脉络树结果：主楼 + 按 DFS 展开的全部节点（默认全部展开不折叠）。
class ThreadedTreeData {
  ThreadedTreeData({
    this.mainFloor,
    required List<ThreadedTreeNode> nodes,
  }) : nodes = List.unmodifiable(nodes);

  final Reply? mainFloor;
  final List<ThreadedTreeNode> nodes;

  bool get isEmpty => mainFloor == null && nodes.isEmpty;
}

extension ThreadedTreeBuilderExt on ThreadTreeBuilder {
  // 占位扩展；实际静态方法见下方顶层工具函数与静态方法。
}

/// 构建 RE 风格多级脉络树（DFS 深度优先，默认全部展开，视觉缩进上限 [maxDepth]）。
ThreadedTreeData buildThreadedTree(
  List<Reply> replies,
  int currentTid, {
  int? onlyAuthorId,
  int maxDepth = 4,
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

  final parentOf = <Reply, Reply?>{};
  for (final r in candidates) {
    final ref = ThreadTreeBuilder.extractPrimaryQuoteRef(r.content, currentTid);
    if (ref == null || ref.isMainFloor || ref.crossTopic) {
      parentOf[r] = null;
      continue;
    }
    final target = ref.targetPid == null ? null : byPid[ref.targetPid];
    if (target == null || identical(target, r) || identical(target, main)) {
      parentOf[r] = null;
    } else {
      parentOf[r] = target;
    }
  }

  // 检测并打断环，避免 DFS 死循环
  for (final r in candidates) {
    var cur = parentOf[r];
    final seen = <Reply>{r};
    while (cur != null) {
      if (!seen.add(cur)) {
        parentOf[r] = null;
        break;
      }
      cur = parentOf[cur];
    }
  }

  int byLou(Reply a, Reply b) => (a.lou ?? 0).compareTo(b.lou ?? 0);

  final roots = candidates.where((r) => parentOf[r] == null).toList()
    ..sort(byLou);
  final directChildren = <Reply, List<Reply>>{};
  for (final r in candidates) {
    final p = parentOf[r];
    if (p != null) {
      directChildren.putIfAbsent(p, () => []).add(r);
    }
  }
  for (final list in directChildren.values) {
    list.sort(byLou);
  }

  final nodes = <ThreadedTreeNode>[];

  for (final root in roots) {
    final treeStartIdx = nodes.length;

    void dfs(
      Reply node,
      int trueDepth,
      int? parentPid,
      bool isLastSibling,
      List<bool> ancestorHasMore,
      bool hasMoreInClampedCol,
    ) {
      final children = directChildren[node] ?? const <Reply>[];
      final visualDepth = trueDepth > maxDepth ? maxDepth : trueDepth;
      // 当到达视觉深度上限时，不再为下一层开新缩进列，而是将所有后代扁平化挂在同一父干线上
      final atVisualCap = maxDepth > 0 && visualDepth == maxDepth;
      final hasVisualChildren = children.isNotEmpty && visualDepth < maxDepth;
      // 在视觉深度上限处，只要当前节点还有扁平化子节点或同列后续仍有兄弟/分支，
      // 父干线（col = maxDepth - 1）就必须继续向下延伸，避免连线在拐角处提前中断“缺一节”
      final effectiveIsLastSibling = atVisualCap
          ? !(children.isNotEmpty || hasMoreInClampedCol)
          : isLastSibling;

      nodes.add(
        ThreadedTreeNode(
          reply: node,
          depth: visualDepth,
          trueDepth: trueDepth,
          parentPid: parentPid,
          hasChildren: hasVisualChildren,
          isLastSibling: effectiveIsLastSibling,
          ancestorHasMore: List<bool>.unmodifiable(ancestorHasMore),
          isLastInTree: false,
        ),
      );

      for (var i = 0; i < children.length; i++) {
        final child = children[i];
        final childIsLast = i == children.length - 1;
        final nextAncestors = List<bool>.of(ancestorHasMore);
        if (visualDepth < maxDepth) {
          if (visualDepth > 0) {
            nextAncestors[visualDepth - 1] = !isLastSibling;
          }
          nextAncestors.add(!childIsLast);
        }
        final childHasMoreInClampedCol = atVisualCap
            ? (!childIsLast || hasMoreInClampedCol)
            : (maxDepth > 0 && visualDepth + 1 == maxDepth && !childIsLast);
        dfs(
          child,
          trueDepth + 1,
          node.pid,
          childIsLast,
          nextAncestors,
          childHasMoreInClampedCol,
        );
      }
    }

    dfs(root, 0, null, true, const [], false);

    if (nodes.length > treeStartIdx) {
      final last = nodes.last;
      nodes[nodes.length - 1] = ThreadedTreeNode(
        reply: last.reply,
        depth: last.depth,
        trueDepth: last.trueDepth,
        parentPid: last.parentPid,
        hasChildren: last.hasChildren,
        isLastSibling: last.isLastSibling,
        ancestorHasMore: last.ancestorHasMore,
        isLastInTree: true,
      );
    }
  }

  return ThreadedTreeData(mainFloor: main, nodes: nodes);
}

final _reLeadingBrOrSpace = RegExp(r'^(?:\s|<br\s*/?>)+', caseSensitive: false);
final _reQuoteTagToken = RegExp(r'\[/?quote\]', caseSensitive: false);
final _reLeadingReplyToAny = RegExp(
  r'^(?:\s|<br\s*/?>)*\[b\]\s*Reply to\s*(?:\[pid=\d+,\d+,\d+\](?:Reply|Topic)\[/pid\]|\[tid=\d+\]Topic\[/tid\])[\s\S]*?\[/b\](?:\s|<br\s*/?>)*',
  caseSensitive: false,
);
final _reLeadingUnclosedPostByAny = RegExp(
  r'^(?:\s|<br\s*/?>)*(?:\[pid=\d+,\d+,\d+\](?:Reply|Topic)\[/pid\]|\[tid=\d+\]Topic\[/tid\])\s*\[b\]Post by[\s\S]*?\[/b\](?:\s|<br\s*/?>)*',
  caseSensitive: false,
);

/// 在脉络视图中剥离楼层开头的冗余引用块：
/// - 若提供了 [parentPid]，剥离指向直接父楼层 [parentPid] 的引用；
/// - 若 [stripMainFloor] 为 true，同时剥离指向当前帖主楼（#0）的引用；
/// - 指向已删除/缺失/跨帖楼层的引用会保留；若剥离后正文为空亦保留原文。
String stripLeadingParentQuote(
  String content,
  int? parentPid, {
  bool stripMainFloor = false,
  int currentTid = 0,
}) {
  if (content.isEmpty) return content;
  if (parentPid == null && !stripMainFloor) return content;

  final ref = ThreadTreeBuilder.extractPrimaryQuoteRef(content, currentTid);
  if (ref == null || (currentTid > 0 && ref.crossTopic)) return content;
  final matchesParent = parentPid != null && ref.targetPid == parentPid;
  final matchesMain = stripMainFloor && ref.isMainFloor;
  if (!matchesParent && !matchesMain) return content;

  String? stripped;
  final trimmed = content.replaceFirst(_reLeadingBrOrSpace, '');

  // 1) [quote]...[/quote]（支持嵌套 quote 计数匹配）
  if (trimmed.length >= 7 &&
      trimmed.substring(0, 7).toLowerCase() == '[quote]') {
    var depth = 0;
    var endIdx = -1;
    for (final m in _reQuoteTagToken.allMatches(trimmed)) {
      final tok = m.group(0)!.toLowerCase();
      if (tok == '[quote]') {
        depth++;
      } else {
        depth--;
        if (depth == 0) {
          endIdx = m.end;
          break;
        }
      }
    }
    if (endIdx > 7) {
      stripped = trimmed
          .substring(endIdx)
          .replaceFirst(_reLeadingBrOrSpace, '');
    }
  }

  // 2) [b]Reply to [pid=... / tid=...]...[/b]
  if (stripped == null) {
    final m = _reLeadingReplyToAny.firstMatch(content);
    if (m != null) {
      stripped = content.substring(m.end).replaceFirst(_reLeadingBrOrSpace, '');
    }
  }

  // 3) [pid=... / tid=...] [b]Post by ...[/b]
  if (stripped == null) {
    final m = _reLeadingUnclosedPostByAny.firstMatch(content);
    if (m != null) {
      stripped = content.substring(m.end).replaceFirst(_reLeadingBrOrSpace, '');
    }
  }

  if (stripped == null) return content;
  final plainCheck = stripped
      .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '')
      .trim();
  return plainCheck.isEmpty ? content : stripped;
}
