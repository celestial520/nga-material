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

  /// 是否为整棵根树的最后一个节点（与 NGA `ThreadedTreeNode.isLastInTree` 一致）。
  bool get isLastInTree =>
      !hasChildren &&
      (depth == 0 || (isLastSibling && ancestorHasMore.every((m) => !m)));
}

const Set<String> _kGenericHupuAuthors = {
  '虎扑jrs',
  '匿名用户',
  '虎扑用户',
};

String _normalizeTreeMatchText(String html) {
  final plain = HupuParser.extractPlainText(html);
  if (plain.isEmpty) return '';
  return plain
      .toLowerCase()
      .replaceAll(RegExp(r'[\s\u200B-\u200D\uFEFF]+'), '')
      .trim();
}

bool _isGenericAuthor(String author) =>
    author.isEmpty || _kGenericHupuAuthors.contains(author.toLowerCase());

final RegExp _kSyntheticHupuPidRe = RegExp(r'^r_\d+_\d+$');

bool _isSyntheticHupuPid(String pid) => _kSyntheticHupuPidRe.hasMatch(pid);

String _replyContentFingerprint(HupuReply r) {
  final plain = r.plainText != null
      ? r.plainText!
            .toLowerCase()
            .replaceAll(RegExp(r'[\s\u200B-\u200D\uFEFF]+'), '')
            .trim()
      : _normalizeTreeMatchText(r.contentHtml);
  return '${r.author.trim().toLowerCase()}|${r.timeText?.trim() ?? ''}|$plain';
}

/// 合并多页虎扑回复并彻底去重：
/// - 真实 `pid` 按 `pid` 去重；
/// - 有效正数楼层号（`floor > 0`）按楼层号去重（防翻页偏移或合成 `pid` 导致同楼层重复）；
/// - 缺失真实 `pid` 且无楼层号的合成节点（`r_<page>_<idx>`）按作者+时间+正文指纹去重。
({List<HupuReply> replies, int addedCount}) mergeHupuReplies(
  List<HupuReply> existing,
  List<HupuReply> incoming,
) {
  final seenPids = <String>{};
  final seenFloors = <int>{};
  final seenFingerprints = <String>{};
  final merged = <HupuReply>[];

  bool accept(HupuReply r) {
    final pid = r.pid.trim();
    final isSynthetic = pid.isEmpty || _isSyntheticHupuPid(pid);
    if (!isSynthetic && !seenPids.add(pid)) return false;
    final floor = r.floor;
    if (floor != null && floor > 0 && !seenFloors.add(floor)) return false;
    if (isSynthetic && (floor == null || floor <= 0)) {
      if (!seenFingerprints.add(_replyContentFingerprint(r))) return false;
    }
    return true;
  }

  for (final r in existing) {
    if (accept(r)) merged.add(r);
  }
  final baseLen = merged.length;
  for (final r in incoming) {
    if (accept(r)) merged.add(r);
  }
  return (replies: merged, addedCount: merged.length - baseLen);
}

/// 将虎扑楼层列表组织为多级递进对话树（DFS 展平，保持 NGA 脉络视图体验）。
///
/// 关联优先级：
/// 1. 优先通过 `quotePid` 精确匹配父楼层；
/// 2. 其次通过 `quoteFloor` 精确匹配楼层号；
/// 3. 无 `quotePid` / 无 `quoteAuthor`（或作者为通用占位「虎扑JRs」）时，通过引用正文文本
///    规范化匹配父回复（先向前回溯，再支持亮评等非时间序场景向后检索）；
/// 4. 仅在 `quoteAuthor` 为具体非匿名昵称时回退同作者最近前序回复；
/// 5. 自动防自环/循环引用；[onlyOp] 为 true 时仅保留楼主回复。
List<HupuThreadedNode> buildHupuThreadedTree(
  List<HupuReply> replies, {
  bool onlyOp = false,
}) {
  if (replies.isEmpty) return const [];

  final deduped = mergeHupuReplies(const <HupuReply>[], replies).replies;
  final filtered = onlyOp
      ? deduped.where((r) => r.isOp).toList(growable: false)
      : deduped;
  if (filtered.isEmpty) return const [];

  final byPid = <String, HupuReply>{};
  final byFloor = <int, HupuReply>{};
  final normTextByPid = <String, String>{};
  final trimmedAuthorByPid = <String, String>{};

  for (var i = 0; i < filtered.length; i++) {
    final r = filtered[i];
    byPid[r.pid] = r;
    if (r.floor != null && r.floor! > 0) {
      byFloor.putIfAbsent(r.floor!, () => r);
    }
    final plain = r.plainText;
    normTextByPid[r.pid] = plain != null
        ? (plain.isEmpty
              ? ''
              : plain
                    .toLowerCase()
                    .replaceAll(RegExp(r'[\s\u200B-\u200D\uFEFF]+'), '')
                    .trim())
        : _normalizeTreeMatchText(r.contentHtml);
    trimmedAuthorByPid[r.pid] = r.author.trim();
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

  bool isTextMatch(String candidateNorm, String quoteNorm) {
    if (candidateNorm.isEmpty || quoteNorm.isEmpty) return false;
    if (candidateNorm == quoteNorm) return true;
    final minLen = candidateNorm.length < quoteNorm.length
        ? candidateNorm.length
        : quoteNorm.length;
    if (minLen >= 6 &&
        (candidateNorm.contains(quoteNorm) ||
            quoteNorm.contains(candidateNorm))) {
      return true;
    }
    if (quoteNorm.length >= 16 && candidateNorm.length >= 16) {
      final prefix = quoteNorm.substring(0, 16);
      if (candidateNorm.contains(prefix)) return true;
    }
    return false;
  }

  String? resolveParentPid(HupuReply reply, int currentIndex) {
    // 1. 精确 quotePid 匹配
    final qPid = reply.quotePid?.trim();
    if (qPid != null &&
        qPid.isNotEmpty &&
        qPid != reply.pid &&
        byPid.containsKey(qPid) &&
        !createsCycle(reply.pid, qPid)) {
      return qPid;
    }

    // 2. 精确 quoteFloor 匹配
    final qFloor = reply.quoteFloor;
    if (qFloor != null && qFloor > 0) {
      final floorTarget = byFloor[qFloor];
      if (floorTarget != null &&
          floorTarget.pid != reply.pid &&
          !createsCycle(reply.pid, floorTarget.pid)) {
        return floorTarget.pid;
      }
    }

    final qAuthor = reply.quoteAuthor?.trim() ?? '';
    final hasConcreteAuthor = !_isGenericAuthor(qAuthor);
    final quoteNorm = reply.quoteContentHtml != null
        ? _normalizeTreeMatchText(reply.quoteContentHtml!)
        : '';

    // 3. 引用正文内容匹配（无需 quoteAuthor，也能在亮评非时间序场景下精准挂靠）
    if (quoteNorm.length >= 4) {
      String? bestNonAuthorMatch;
      // 先向前回溯，再向后查找（零额外列表分配）
      for (var i = currentIndex - 1; i >= 0; i--) {
        final candidate = filtered[i];
        if (candidate.pid == reply.pid) continue;
        final candidateNorm = normTextByPid[candidate.pid] ?? '';
        if (!isTextMatch(candidateNorm, quoteNorm)) continue;
        if (createsCycle(reply.pid, candidate.pid)) continue;
        if (hasConcreteAuthor && trimmedAuthorByPid[candidate.pid] == qAuthor) {
          return candidate.pid;
        }
        bestNonAuthorMatch ??= candidate.pid;
      }
      for (var i = currentIndex + 1; i < filtered.length; i++) {
        final candidate = filtered[i];
        if (candidate.pid == reply.pid) continue;
        final candidateNorm = normTextByPid[candidate.pid] ?? '';
        if (!isTextMatch(candidateNorm, quoteNorm)) continue;
        if (createsCycle(reply.pid, candidate.pid)) continue;
        if (hasConcreteAuthor && trimmedAuthorByPid[candidate.pid] == qAuthor) {
          return candidate.pid;
        }
        bestNonAuthorMatch ??= candidate.pid;
      }
      if (bestNonAuthorMatch != null) return bestNonAuthorMatch;
    }

    // 4. 同作者前序回退（仅限具体昵称，避免通用「虎扑JRs」误挂载）
    if (!hasConcreteAuthor) return null;
    for (var i = currentIndex - 1; i >= 0; i--) {
      final candidate = filtered[i];
      if (candidate.pid == reply.pid) continue;
      if (trimmedAuthorByPid[candidate.pid] != qAuthor) continue;
      if (createsCycle(reply.pid, candidate.pid)) continue;
      return candidate.pid;
    }
    return null;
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
    required bool hasMoreInClampedCol,
  }) {
    if (!emitted.add(reply.pid)) return;
    final children = childrenByPid[reply.pid] ?? const <HupuReply>[];
    final clampedDepth = depth.clamp(0, kHupuTreeMaxVisualDepth);
    final atVisualCap =
        kHupuTreeMaxVisualDepth > 0 && clampedDepth == kHupuTreeMaxVisualDepth;
    // 到达视觉深度上限后不再开新缩进列，避免画出悬空圆点与短竖线
    final hasVisualChildren =
        children.isNotEmpty && clampedDepth < kHupuTreeMaxVisualDepth;
    // 在视觉深度上限处，只要有扁平化子节点或同列后续仍有节点，父干线必须继续向下延伸
    final effectiveIsLastSibling = atVisualCap
        ? !(children.isNotEmpty || hasMoreInClampedCol)
        : isLastSibling;

    out.add(
      HupuThreadedNode(
        reply: reply,
        depth: clampedDepth,
        hasChildren: hasVisualChildren,
        isLastSibling: effectiveIsLastSibling,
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
      final childIsLast = i == children.length - 1;
      final childHasMoreInClampedCol = atVisualCap
          ? (!childIsLast || hasMoreInClampedCol)
          : (kHupuTreeMaxVisualDepth > 0 &&
                clampedDepth + 1 == kHupuTreeMaxVisualDepth &&
                !childIsLast);
      visit(
        children[i],
        depth: depth + 1,
        isLastSibling: childIsLast,
        ancestorHasMore: nextAncestors,
        parentReply: reply,
        hasMoreInClampedCol: childHasMoreInClampedCol,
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
      hasMoreInClampedCol: false,
    );
  }

  return out;
}
