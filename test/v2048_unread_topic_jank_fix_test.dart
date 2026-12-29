import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nga_material/data/core/app_database.dart';
import 'package:nga_material/data/models/topic.dart';
import 'package:nga_material/data/models/topic_detail.dart';
import 'package:nga_material/data/models/topic_history.dart';
import 'package:nga_material/data/repositories/topic_repository.dart';
import 'package:nga_material/providers/app_providers.dart';
import 'package:nga_material/ui/pages/topic_detail_page.dart';
import 'package:sembast/sembast_memory.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeColdWarmTopicRepo extends TopicRepository {
  _FakeColdWarmTopicRepo(super.db, super.dio, super.cookieProvider, this.detail);

  final TopicDetailData detail;
  bool warmCacheHit = false;
  int insertHistoryCalls = 0;

  @override
  TopicDetailData? getCachedTopicDetail(int tid, int page, {int? authorId}) {
    return warmCacheHit ? detail : null;
  }

  @override
  Future<TopicDetailData> getTopicDetail(
    int tid,
    int page, {
    int? authorId,
    int? pid,
    bool forceRefresh = false,
  }) async {
    return detail;
  }

  @override
  Future<int> insertTopicHistory(TopicHistory history) async {
    insertHistoryCalls++;
    return 1;
  }
}

TopicDetailData _sampleDetail() {
  return TopicDetailData(
    topic: Topic(tid: 556677, fid: 7, subject: '未读冷帖首帧防掉帧测试'),
    replyList: {
      '0': Reply(
        pid: 0,
        tid: 556677,
        lou: 0,
        authorId: 1,
        content: '主楼正文内容',
        commentList: const [],
        attachmentList: const [],
      ),
      '1': Reply(
        pid: 1001,
        tid: 556677,
        lou: 1,
        authorId: 2,
        content: '一楼回复内容',
        commentList: const [],
        attachmentList: const [],
      ),
    },
    userList: const {},
    groupList: const {},
    medalList: const {},
    rows: 2,
    currentRows: 2,
    replyPageRows: 20,
    hotReplies: const [],
  );
}

void main() {
  group('v2.0.48 NGA 未读冷帖首帧渐进缓冲与历史记录避让', () {
    testWidgets('未读冷帖首帧使用 250px 轻量 cacheExtent，稳定后展开为 1200px', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final db = await databaseFactoryMemory.openDatabase(
        'v2048_cold_${DateTime.now().microsecondsSinceEpoch}.db',
      );
      addTearDown(() => db.close());
      final storage = AppStorage.forTesting(database: db, prefs: prefs);
      final repo = _FakeColdWarmTopicRepo(
        db,
        Dio(),
        () async => null,
        _sampleDetail(),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appStorageProvider.overrideWithValue(storage),
            topicRepositoryProvider.overrideWithValue(repo),
            historyTopicIdsProvider.overrideWith((ref) async => <int>{}),
          ],
          child: const MaterialApp(
            home: TopicDetailPage(tid: 556677, subject: '未读冷帖首帧防掉帧测试'),
          ),
        ),
      );
      // 等待首帧异步数据落位（未到 120ms 展开定时器）
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 20));

      final listBefore = tester.widget<ListView>(find.byType(ListView));
      expect(listBefore.scrollCacheExtent, const ScrollCacheExtent.pixels(250));

      // 超过 120ms 后自动平滑展开到 1200px，同时完成延迟历史记录写入
      await tester.pump(const Duration(milliseconds: 300));
      final listAfter = tester.widget<ListView>(find.byType(ListView));
      expect(listAfter.scrollCacheExtent, const ScrollCacheExtent.pixels(1200));
      expect(repo.insertHistoryCalls, 1);
    });

    testWidgets('已读命中热缓存秒开时直接使用 1200px cacheExtent', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final db = await databaseFactoryMemory.openDatabase(
        'v2048_warm_${DateTime.now().microsecondsSinceEpoch}.db',
      );
      addTearDown(() => db.close());
      final storage = AppStorage.forTesting(database: db, prefs: prefs);
      final repo = _FakeColdWarmTopicRepo(
        db,
        Dio(),
        () async => null,
        _sampleDetail(),
      )..warmCacheHit = true;

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appStorageProvider.overrideWithValue(storage),
            topicRepositoryProvider.overrideWithValue(repo),
            historyTopicIdsProvider.overrideWith((ref) async => <int>{556677}),
          ],
          child: const MaterialApp(
            home: TopicDetailPage(tid: 556677, subject: '未读冷帖首帧防掉帧测试'),
          ),
        ),
      );
      await tester.pump();

      final list = tester.widget<ListView>(find.byType(ListView));
      expect(list.scrollCacheExtent, const ScrollCacheExtent.pixels(1200));
      // 消耗延迟历史记录定时器，确保无残留 pending timer
      await tester.pump(const Duration(milliseconds: 300));
    });
  });
}
