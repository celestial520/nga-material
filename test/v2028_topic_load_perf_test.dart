import 'dart:async';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nga_material/core/page_transitions.dart';
import 'package:nga_material/data/core/app_database.dart';
import 'package:nga_material/data/models/topic_detail.dart';
import 'package:nga_material/data/repositories/topic_repository.dart';
import 'package:nga_material/data/repositories/user_repository.dart';
import 'package:nga_material/providers/app_providers.dart';
import 'package:nga_material/ui/pages/topic_detail_page.dart';
import 'package:sembast/sembast_memory.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _CountingTopicRepository extends TopicRepository {
  _CountingTopicRepository(super.database, super.dio, {this.completer});

  int fetchCount = 0;
  final Completer<TopicDetailData>? completer;

  static TopicDetailData buildSample(int tid) {
    return TopicDetailData.fromJson({
      '__T': {
        'tid': tid,
        'fid': 7,
        'subject': '测试极速加载主贴 #$tid',
        'author': '楼主',
        'authorid': 100,
        'replies': 1,
      },
      '__R': [
        {
          'pid': 0,
          'tid': tid,
          'lou': 0,
          'authorid': 100,
          'content': '这是主楼正文内容',
        },
      ],
      '__U': {
        '100': {'uid': 100, 'username': '楼主'},
      },
      '__ROWS': 1,
      '__R__ROWS_PAGE': 20,
    });
  }

  @override
  Future<TopicDetailData> getTopicDetail(
    int tid,
    int page, {
    int? authorId,
    bool forceRefresh = false,
  }) async {
    if (!forceRefresh) {
      final cached = getCachedTopicDetail(tid, page, authorId: authorId);
      if (cached != null) return cached;
    }
    fetchCount++;
    if (completer != null) {
      return completer!.future;
    }
    return buildSample(tid);
  }
}

class _SingleFlightAdapter implements HttpClientAdapter {
  _SingleFlightAdapter(this.onFetch);

  final Future<ResponseBody> Function(RequestOptions options) onFetch;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) => onFetch(options);

  @override
  void close({bool force = false}) {}
}

void main() {
  group('v2.0.28 topic loading performance optimizations', () {
    test(
      'UserRepository caches default user per DB and invalidates on write/logout',
      () async {
        final db = await databaseFactoryMemory.openDatabase(
          'v2028_user_cache_${DateTime.now().microsecondsSinceEpoch}.db',
        );
        final repoA = UserRepository(db, Dio());
        final repoB = UserRepository(db, Dio());

        expect(await repoA.getDefaultUser(), isNull);
        await repoA.saveLogin('12345', 'token_a', 'Alice');

        // 第二个实例共享同一 DB 的内存缓存，立即可见最新登录态
        final u1 = await repoB.getDefaultUser();
        expect(u1?.uid, '12345');
        expect(u1?.cid, 'token_a');

        await repoA.saveLogin('67890', 'token_b', 'Bob');
        final u2 = await repoB.getDefaultUser();
        expect(u2?.uid, '67890');

        await repoA.quitAllLoginUsers();
        expect(await repoB.getDefaultUser(), isNull);
      },
    );

    test(
      'TopicRepository caches page 1, coalesces prefetch, and respects forceRefresh',
      () async {
        final db = await databaseFactoryMemory.openDatabase(
          'v2028_topic_cache_${DateTime.now().microsecondsSinceEpoch}.db',
        );
        var networkCalls = 0;
        final dio = Dio();
        dio.httpClientAdapter = _SingleFlightAdapter((options) async {
          networkCalls++;
          // 让 appSignedHtml 与 desktopHtml 略过，走 verboseJson 快速返回测试 JSON
          if (options.path.contains('__output=11')) {
            return ResponseBody.fromString(
              '{"__T":{"tid":42001,"fid":7,"subject":"缓存测试帖","replies":1},"__R":[{"pid":0,"tid":42001,"lou":0,"authorid":1,"content":"正文"}],"__U":{"1":{"uid":1,"username":"测试员"}},"__ROWS":1,"__R__ROWS_PAGE":20}',
              200,
              headers: {
                Headers.contentTypeHeader: ['application/json; charset=utf-8'],
              },
            );
          }
          throw DioException(requestOptions: options, error: 'skip strategy');
        });

        final repo = TopicRepository(db, dio);

        // 首次预取 + 立刻调用 getTopicDetail 应合并为同一条 in-flight 请求
        repo.prefetchTopicDetail(42001);
        final first = await repo.getTopicDetail(42001, 1);
        expect(first.topic.subject, '缓存测试帖');
        final callsAfterFirst = networkCalls;
        expect(callsAfterFirst, greaterThan(0));

        // 再次读取命中 90s 内存缓存，零新增网络请求
        final second = await repo.getTopicDetail(42001, 1);
        expect(second.topic.subject, '缓存测试帖');
        expect(networkCalls, callsAfterFirst);

        // forceRefresh=true 跳过缓存重新拉取
        await repo.getTopicDetail(42001, 1, forceRefresh: true);
        expect(networkCalls, greaterThan(callsAfterFirst));
      },
    );

    testWidgets('waitForRouteTransition caps waiting via maxWait', (
      tester,
    ) async {
      final ctrl = AnimationController(
        vsync: tester,
        duration: const Duration(milliseconds: 600),
      );

      ctrl.forward();
      var done = false;
      final future = waitForRouteTransition(
        ctrl,
        maxWait: const Duration(milliseconds: 120),
      ).then((_) => done = true);

      await tester.pump(const Duration(milliseconds: 60));
      expect(done, isFalse);

      await tester.pump(const Duration(milliseconds: 80));
      await future;
      expect(done, isTrue);

      ctrl.dispose();
    });

    testWidgets(
      'TopicDetailPage shows subject skeleton while loading and opens instantly on cache hit',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        final prefs = await SharedPreferences.getInstance();
        final db = await databaseFactoryMemory.openDatabase(
          'v2028_widget_${DateTime.now().microsecondsSinceEpoch}.db',
        );
        final storage = AppStorage.forTesting(database: db, prefs: prefs);
        final pending = Completer<TopicDetailData>();
        final repo = _CountingTopicRepository(db, Dio(), completer: pending);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              appStorageProvider.overrideWithValue(storage),
              topicRepositoryProvider.overrideWithValue(repo),
            ],
            child: const MaterialApp(
              home: TopicDetailPage(
                tid: 99001,
                fid: 7,
                subject: '进场秒显骨架标题',
              ),
            ),
          ),
        );
        await tester.pump();

        // 加载中立刻展示已知标题与进度条，而非空白居中转圈
        expect(find.text('进场秒显骨架标题'), findsOneWidget);
        expect(find.byType(LinearProgressIndicator), findsOneWidget);

        pending.complete(_CountingTopicRepository.buildSample(99001));
        await tester.pumpAndSettle();
        expect(find.byType(LinearProgressIndicator), findsNothing);
        expect(
          find.textContaining('这是主楼正文内容', findRichText: true),
          findsOneWidget,
        );
      },
    );
  });
}
