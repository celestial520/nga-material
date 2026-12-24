import 'hupu_models.dart';
import 'hupu_parser.dart';

/// 虎扑脉络树最大视觉缩进层级（与 NGA `ThreadedTreeTile` 保持一致）。
const int kHupuTreeMaxVisualDepth = 4;

/// 虎扑递进脉络树单个渲染节点（包含与 NGA 脉络树一致的连线绘制元数据）。
class HupuThreadedNode {
  const HupuThreadedNode({
    required this.reply,
    required this.depth,
    required this.hasChildren,
    required this.isLastSibling,
    required this.ancestorHasMore,
    this.parentReply,
  });

  final HupuReply reply;
  final int depth;
  final bool hasChildren;
  final bool isLastSibling;
  final List<bool> ancestorHasMore;
  final HupuReply? parentReply;
}

/// 将虎扑楼层列表组织为多级递进对话树（DFS 展平，保持 NGA 脉络视图体验）。
///
/// 关联优先级：
/// 1. 优先通过 `quotePid` 精确匹配前序回复；
/// 2. 无 `quotePid` 但有 `quoteAuthor` 时，向前回溯匹配同作者且引用文本吻合（或最近）的前序回复；
/// 3. 自动防自环/循环引用；
/// 4. [onlyOp] 为 true 时仅保留楼主回复，并将其下级子回复提升到最近的合法父节点。
List<HupuThreadedNode> buildHupuThreadedTree(
  List<HupuReply> replies, {
  bool onlyOp = false,
}) {
  if (replies.isEmpty) return const [];

  final filtered = onlyOp
      ? replies.where((r) => r.isOp).toList(growable: false)
      : replies;
  if (filtered.isEmpty) return const [];

  final byPid = <String, HupuReply>{};
  final plainByPid = <String, String>{};
  final orderIndex = <String, int>{};

  for (var i = 0; i < filtered.length; i++) {
    final r = filtered[i];
    byPid[r.pid] = r;
    orderIndex[r.pid] = i;
    plainByPid[r.pid] = HupuParser.extractPlainText(r.contentHtml);
  }

  final parentPidOf = <String, String>{};
  final childrenByPid = <String, List<HupuReply>>{};
  final roots = <HupuReply>[];

  bool createsCycle(String childPid, String candidateParentPid) {
    var cursor = candidateParentPid;
    final visited = <String>{childPid};
    while (true) {
      if (!visited.add(cursor)) return true;
      final next = parentPidOf[cursor];
      if (next == null) return false;
      cursor = next;
    }
  }

  String? resolveParentPid(HupuReply reply, int currentIndex) {
    final qPid = reply.quotePid?.trim();
    if (qPid != null &&
        qPid.isNotEmpty &&
        qPid != reply.pid &&
        byPid.containsKey(qPid) &&
        !createsCycle(reply.pid, qPid)) {
      return qPid;
    }

    final qAuthor = reply.quoteAuthor?.trim() ?? '';
    if (qAuthor.isEmpty) return null;

    final qSnippet = reply.quoteContentHtml != null
        ? HupuParser.extractPlainText(reply.quoteContentHtml!)
        : '';
    final normalizedSnippet = qSnippet.length > 24
        ? qSnippet.substring(0, 24)
        : qSnippet;

    String? authorFallback;
    for (var i = currentIndex - 1; i >= 0; i--) {
      final candidate = filtered[i];
      if (candidate.pid == reply.pid) continue;
      if (candidate.author.trim() != qAuthor) continue;
      if (createsCycle(reply.pid, candidate.pid)) continue;
      if (normalizedSnippet.isNotEmpty) {
        final candidateText = plainByPid[candidate.pid] ?? '';
        if (candidateText.contains(normalizedSnippet)) {
          return candidate.pid;
        }
      }
      authorFallback ??= candidate.pid;
    }
    return authorFallback;
  }

  for (var i = 0; i < filtered.length; i++) {
    final reply = filtered[i];
    final parentPid = resolveParentPid(reply, i);
    if (parentPid != null) {
      parentPidOf[reply.pid] = parentPid;
      childrenByPid.putIfAbsent(parentPid, () => <HupuReply>[]).add(reply);
    } else {
      roots.add(reply);
    }
  }

  final out = <HupuThreadedNode>[];
  final emitted = <String>{};

  void visit(
    HupuReply reply, {
    required int depth,
    required bool isLastSibling,
    required List<bool> ancestorHasMore,
    required HupuReply? parentReply,
  }) {
    if (!emitted.add(reply.pid)) return;
    final children = childrenByPid[reply.pid] ?? const <HupuReply>[];
    final clampedDepth = depth.clamp(0, kHupuTreeMaxVisualDepth);

    out.add(
      HupuThreadedNode(
        reply: reply,
        depth: clampedDepth,
        hasChildren: children.isNotEmpty,
        isLastSibling: isLastSibling,
        ancestorHasMore: List<bool>.unmodifiable(ancestorHasMore),
        parentReply: parentReply,
      ),
    );

    if (children.isEmpty) return;

    final nextAncestors = depth == 0
        ? <bool>[]
        : depth < kHupuTreeMaxVisualDepth
        ? <bool>[...ancestorHasMore, !isLastSibling]
        : List<bool>.of(ancestorHasMore);

    for (var i = 0; i < children.length; i++) {
      visit(
        children[i],
        depth: depth + 1,
        isLastSibling: i == children.length - 1,
        ancestorHasMore: nextAncestors,
        parentReply: reply,
      );
    }
  }

  for (var i = 0; i < roots.length; i++) {
    visit(
      roots[i],
      depth: 0,
      isLastSibling: i == roots.length - 1,
      ancestorHasMore: const [],
      parentReply: null,
    );
  }

  return out;
}
