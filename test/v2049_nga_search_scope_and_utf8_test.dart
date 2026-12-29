import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nga_material/data/core/app_database.dart';
import 'package:nga_material/data/core/nga_dio_configurator.dart';
import 'package:nga_material/data/models/topic.dart';
import 'package:nga_material/data/repositories/topic_repository.dart';
import 'package:nga_material/providers/app_providers.dart';
import 'package:nga_material/ui/pages/search_page.dart';
import 'package:sembast/sembast_memory.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _StubAdapter implements HttpClientAdapter {
  _StubAdapter(this._handler);

  final Future<ResponseBody> Function(RequestOptions options) _handler;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) => _handler(options);

  @override
  void close({bool force = false}) {}
}

class _RecordingTopicRepository extends TopicRepository {
  _RecordingTopicRepository(super.db, super.dio);

  final List<({String keyword, int? fid, int type, bool content, int page})>
  calls = [];

  @override
  Future<TopicListData> searchTopic({
    required String keyword,
    int? fid,
    int type = 0,
    bool content = false,
    int page = 1,
  }) async {
    calls.add((
      keyword: keyword,
      fid: fid,
      type: type,
      content: content,
      page: page,
    ));
    return TopicListData.fromJson(const {}, page);
  }
}

ResponseBody _jsonResponse(Map<String, dynamic> payload) =>
    ResponseBody.fromString(
      jsonEncode(payload),
      200,
      headers: {
        Headers.contentTypeHeader: ['application/json; charset=utf-8'],
      },
    );

void main() {
  group('v2.0.49 NGA search UTF-8, negative fid, stid, and dual-scope global search', () {
    test('buildSearchQueryPath uses __inchst=UTF8 and handles negative fid, positive fid, and stid', () {
      final encoded = Uri.encodeQueryComponent('信号');

      final negBoardPath = TopicRepository.buildSearchQueryPath(
        keyword: '信号',
        fid: -576177,
        type: 0,
        page: 1,
      );
      expect(negBoardPath, contains('__output=8'));
      expect(negBoardPath, contains('__inchst=UTF8'));
      expect(negBoardPath, contains('key=$encoded'));
      expect(negBoardPath, contains('fid=-576177'));
      expect(negBoardPath, contains('fidgroup=user'));
      expect(negBoardPath, isNot(contains('stid=')));

      final posBoardPath = TopicRepository.buildSearchQueryPath(
        keyword: '信号',
        fid: 7,
        type: 0,
        page: 2,
        content: true,
      );
      expect(posBoardPath, contains('fid=7'));
      expect(posBoardPath, contains('page=2'));
      expect(posBoardPath, contains('content=1'));
      expect(posBoardPath, isNot(contains('fidgroup=user')));

      final stidPath = TopicRepository.buildSearchQueryPath(
        keyword: '信号',
        fid: 25705702,
        type: 1,
        page: 1,
      );
      expect(stidPath, contains('stid=25705702'));
      expect(stidPath, isNot(contains('fid=')));
      expect(stidPath, isNot(contains('fidgroup=user')));
    });

    test('global search queries both official and fidgroup=user scopes, deduplicates by tid, and sorts by recency', () async {
      final capturedPaths = <String>[];
      final dio = Dio(BaseOptions(baseUrl: 'https://bbs.nga.cn/'));
      dio.httpClientAdapter = _StubAdapter((options) async {
        capturedPaths.add(options.path);
        if (options.path.contains('fidgroup=user')) {
          return _jsonResponse({
            'data': {
              '__ROWS': 20,
              '__T__ROWS_PAGE': 35,
              '__T': {
                '0': {
                  'tid': 2001,
                  'fid': -576177,
                  'subject': '信号2撒花完结 如何评价第二季？',
                  'author': '跨过青山',
                  'postdate': 1766990000,
                  'lastpost': 1766995000,
                  'replies': 49,
                },
                '1': {
                  'tid': 1001, // duplicate across scopes
                  'fid': 7,
                  'subject': '重复帖子',
                  'author': 'userA',
                  'postdate': 1766980000,
                  'lastpost': 1766985000,
                  'replies': 10,
                },
              },
            },
          });
        }
        return _jsonResponse({
          'data': {
            '__ROWS': 70,
            '__T__ROWS_PAGE': 35,
            '__T': {
              '0': {
                'tid': 1001,
                'fid': 7,
                'subject': '官方版信号讨论',
                'author': 'userA',
                'postdate': 1766980000,
                'lastpost': 1766985000,
                'replies': 10,
              },
            },
          },
        });
      });
      NgaDioConfigurator(() async => null).configure(dio);

      final db = await databaseFactoryMemory.openDatabase(
        'v2049_global_merge_${DateTime.now().microsecondsSinceEpoch}.db',
      );
      addTearDown(() => db.close());

      final repo = TopicRepository(db, dio, () async => null);
      final data = await repo.searchTopic(keyword: '信号', page: 1);

      expect(capturedPaths, hasLength(2));
      expect(
        capturedPaths.any((p) => !p.contains('fidgroup=user')),
        isTrue,
      );
      expect(
        capturedPaths.any((p) => p.contains('fidgroup=user')),
        isTrue,
      );
      expect(data.topics.map((t) => t.tid).toList(), [2001, 1001]);
      expect(data.maxPage, 2);
    });

    test('global search degrades gracefully when one scope returns empty or errors', () async {
      final dio = Dio(BaseOptions(baseUrl: 'https://bbs.nga.cn/'));
      dio.httpClientAdapter = _StubAdapter((options) async {
        if (options.path.contains('fidgroup=user')) {
          return _jsonResponse({
            'data': {
              '__ROWS': 1,
              '__T__ROWS_PAGE': 35,
              '__T': {
                '0': {
                  'tid': 3001,
                  'fid': -576177,
                  'subject': '仅用户版命中：信号2',
                  'author': 'test',
                  'postdate': 1766990000,
                  'lastpost': 1766991000,
                  'replies': 5,
                },
              },
            },
          });
        }
        return _jsonResponse({
          'data': {
            '__MESSAGE': {'1': '没有符合条件的结果'},
          },
        });
      });
      NgaDioConfigurator(() async => null).configure(dio);

      final db = await databaseFactoryMemory.openDatabase(
        'v2049_global_degrade_${DateTime.now().microsecondsSinceEpoch}.db',
      );
      addTearDown(() => db.close());

      final repo = TopicRepository(db, dio, () async => null);
      final data = await repo.searchTopic(keyword: '信号', page: 1);
      expect(data.topics, hasLength(1));
      expect(data.topics.first.tid, 3001);
    });

    testWidgets('SearchPage forwards initialType=1 (stid) to TopicRepository.searchTopic', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final db = await databaseFactoryMemory.openDatabase(
        'v2049_search_page_stid_${DateTime.now().microsecondsSinceEpoch}.db',
      );
      addTearDown(() => db.close());
      final storage = AppStorage.forTesting(database: db, prefs: prefs);
      final recorder = _RecordingTopicRepository(db, Dio());

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appStorageProvider.overrideWithValue(storage),
            topicRepositoryProvider.overrideWithValue(recorder),
          ],
          child: const MaterialApp(
            home: SearchPage(initialFid: 25705702, initialType: 1),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), '信号');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();

      expect(recorder.calls, hasLength(1));
      expect(recorder.calls.first.fid, 25705702);
      expect(recorder.calls.first.type, 1);
      expect(recorder.calls.first.keyword, '信号');
    });
  });
}
