import 'dart:collection';

/// BBCode → HTML 解析结果的轻量 LRU 缓存。
///
/// 帖子详情每次重建都会重新解析可见楼层的 UBB 文本，长贴滚动时开销明显。
/// 这里用固定容量的 `LinkedHashMap` 做进程内缓存：
/// 命中时把条目移到队尾，超出容量时淘汰队首（最久未使用）。
class NgaHtmlCache {
  NgaHtmlCache({this.capacity = 500}) : assert(capacity > 0);

  final int capacity;
  final LinkedHashMap<String, String> _store = LinkedHashMap<String, String>();

  int get length => _store.length;

  /// 命中返回缓存值并移到队尾；未命中返回 null。
  String? get(String key) {
    final value = _store.remove(key);
    if (value != null) {
      _store[key] = value;
    }
    return value;
  }

  /// 写入并返回内容，超出容量时淘汰最旧条目。
  String put(String key, String value) {
    _store.remove(key);
    _store[key] = value;
    while (_store.length > capacity) {
      _store.remove(_store.keys.first);
    }
    return value;
  }

  /// 命中直接返回缓存，否则调用 [create] 生成并写入。
  String fetch(String key, String Function() create) => get(key) ?? put(key, create());

  void clear() => _store.clear();

  /// 引用块内容的确定性摘要。不能用 `hashCode`：
  /// 单条保留 `pid:长度` 精确格式；多条采用与插入顺序无关的零分配混合摘要。
  static String quoteKey(Map<int, String>? quoteBodyByPid) {
    if (quoteBodyByPid == null || quoteBodyByPid.isEmpty) return '';
    if (quoteBodyByPid.length == 1) {
      final e = quoteBodyByPid.entries.first;
      return '${e.key}:${e.value.length}';
    }
    var sum = 0;
    var xor = 0;
    for (final e in quoteBodyByPid.entries) {
      final mix = ((e.key * 0x9e3779b1) ^ (e.value.length * 0x85ebca6b)) & 0x7fffffff;
      sum = (sum + mix) & 0x7fffffff;
      xor ^= mix;
    }
    return 'h:${quoteBodyByPid.length}:$sum:$xor';
  }

  /// 与插入顺序无关的确定性 FNV-1a 引用内容指纹，避免等长修改引用内容时命中旧缓存。
  static String _quoteContentDigest(Map<int, String>? quoteBodyByPid) {
    if (quoteBodyByPid == null || quoteBodyByPid.isEmpty) return '';
    var sum = 0;
    var xor = 0;
    for (final e in quoteBodyByPid.entries) {
      var h = 0x811c9dc5;
      h ^= e.key & 0xffffffff;
      h = (h * 0x01000193) & 0xffffffff;
      final units = e.value.codeUnits;
      for (var i = 0; i < units.length; i++) {
        h ^= units[i];
        h = (h * 0x01000193) & 0xffffffff;
      }
      sum = (sum + h) & 0xffffffff;
      xor ^= h;
    }
    return '$sum:$xor';
  }

  /// 组装缓存键：渲染结果只由这些字段决定。
  static String buildKey({
    required bool isComment,
    required String baseUrl,
    int? authorId,
    int? tid,
    int? pid,
    int? postDateTimestamp,
    Map<int, String>? quoteBodyByPid,
    required String content,
  }) {
    return <String>[
      isComment ? 'comment' : 'reply',
      baseUrl,
      '${authorId ?? ''}',
      '${tid ?? ''}',
      '${pid ?? ''}',
      '${postDateTimestamp ?? ''}',
      quoteKey(quoteBodyByPid),
      _quoteContentDigest(quoteBodyByPid),
      content,
    ].join('\u0001');
  }
}

/// 全局解析缓存（500 条 ≈ 一屏看几十楼时的数倍余量）。
final NgaHtmlCache ngaHtmlCache = NgaHtmlCache();
