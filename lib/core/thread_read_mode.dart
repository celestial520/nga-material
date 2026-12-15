/// 帖子默认阅读样式。
enum ThreadReadMode {
  /// 常规楼层列表（默认）。
  list('list', '常规列表'),

  /// 楼中楼递进树阅读。
  tree('tree', '递进树');

  const ThreadReadMode(this.key, this.label);

  final String key;
  final String label;

  static ThreadReadMode fromKey(String? key) {
    for (final mode in values) {
      if (mode.key == key) return mode;
    }
    return ThreadReadMode.list;
  }
}
