import 'package:sembast/sembast.dart';

import '../models/saved_topic.dart';

/// 离线整帖的本地存储（sembast `saved_topics` store，key 为 tid）。
class SavedTopicStore {
  SavedTopicStore(this.database);

  final Database database;
  final StoreRef<int, Map<String, dynamic>> _store =
      intMapStoreFactory.store('saved_topics');

  Future<void> save(SavedTopicRecord record) async {
    await _store.record(record.tid).put(database, record.toJson());
  }

  Future<SavedTopicRecord?> get(int tid) async {
    final value = await _store.record(tid).get(database);
    if (value == null) return null;
    return SavedTopicRecord.fromJson(value);
  }

  Future<bool> exists(int tid) async =>
      (await _store.record(tid).get(database)) != null;

  /// 按保存时间倒序返回全部离线帖子（仅元数据，不解析每页楼层）。
  Future<List<SavedTopicRecord>> list() async {
    final records = await _store.find(
      database,
      finder: Finder(sortOrders: [SortOrder('savedAtMs', false)]),
    );
    return [
      for (final record in records)
        if (record.value is Map) SavedTopicRecord.fromJson(record.value),
    ];
  }

  Future<void> delete(int tid) => _store.record(tid).delete(database);

  Future<int> clear() => _store.delete(database);
}
