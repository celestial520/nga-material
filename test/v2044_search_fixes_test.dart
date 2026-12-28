import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nga_material/core/code_utils.dart' as code_utils;
import 'package:nga_material/data/core/app_database.dart';
import 'package:nga_material/data/core/nga_dio_configurator.dart';
import 'package:nga_material/data/repositories/topic_repository.dart';
import 'package:nga_material/data/sources/federated_search_service.dart';
import 'package:nga_material/data/sources/forum_source.dart';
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
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) => _handler(options);

  @override
  void close({bool force = false}) {}
}

class _RecordingFederatedSearchService extends FederatedSearchService {
  _RecordingFederatedSearchService({required this.onSearch}) : super(const []);

  final void Function(Set<ForumSource> sources) onSearch;

  @override
  Future<FederatedSearchResult> search({
    required String keyword,
    required Set<ForumSource> sources,
    int page = 1,
    bool includeContent = false,
    FederatedSortMode sort = FederatedSortMode.relevance,
    Set<String> existingKeys = const <String>{},
  }) async {
    onSearch(sources);
    return FederatedSearchResult(
      items: [
        if (sources.contains(ForumSource.nga))
          const UnifiedTopic(
            source: ForumSource.nga,
            id: '1001',
            title: 'NGA Gemini 讨论',
            author: 'NGA作者',
            replies: 12,
          ),
        if (sources.contains(ForumSource.hupu))
          const UnifiedTopic(
            source: ForumSource.hupu,
            id: '2001',
            title: '虎扑 Gemini 讨论',
            author: '虎扑作者',
            replies: 8,
          ),
      ],
      hasMoreBySource: {for (final s in sources) s: false},
      errorsBySource: const {},
    );
  }
}

void main() {
  group('v2.0.44 SearchPage & NGA GBK search regression', () {
    test(
      'TopicRepository.searchTopic GBK-encodes Chinese keywords and maps empty message',
      () async {
        String? capturedPath;
        final dio = Dio(BaseOptions(baseUrl: 'https://bbs.nga.cn/'));
        dio.httpClientAdapter = _StubAdapter((options) async {
          capturedPath = options.path;
          return ResponseBody.fromString(
            jsonEncode({'data': {'__T': {}, '__ROWS': 0}}),
            200,
            headers: {
              Headers.contentTypeHeader: ['application/json; charset=utf-8'],
            },
          );
        });
        NgaDioConfigurator(() async => null).configure(dio);

        final db = await databaseFactoryMemory.openDatabase(
          'v2044_search_gbk_${DateTime.now().microsecondsSinceEpoch}.db',
        );
        addTearDown(() => db.close());
        final repo = TopicRepository(db, dio, () async => null);

        await repo.searchTopic(keyword: '琳院长', page: 1);
        final expectedKey = code_utils.urlEncodeGbk('琳院长');
        expect(capturedPath, contains('key=$expectedKey'));
        expect(capturedPath, contains('__output=8'));

        final emptyDio = Dio(BaseOptions(baseUrl: 'https://bbs.nga.cn/'));
        emptyDio.httpClientAdapter = _StubAdapter((options) async {
          return ResponseBody.fromString(
            jsonEncode({
              'data': {
                '__MESSAGE': {'1': '没有符合条件的结果'},
              },
            }),
            200,
            headers: {
              Headers.contentTypeHeader: ['application/json; charset=utf-8'],
            },
          );
        });
        NgaDioConfigurator(() async => null).configure(emptyDio);
        final emptyRepo = TopicRepository(db, emptyDio, () async => null);
        final emptyRes = await emptyRepo.searchTopic(keyword: '琳院长', page: 1);
        expect(emptyRes.topics, isEmpty);
      },
    );

    testWidgets(
      'SearchPage defaults to NGA, supports Hupu / NGA+Hupu, and unfocuses keyboard on submit & topic navigation',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        final prefs = await SharedPreferences.getInstance();
        final db = await databaseFactoryMemory.openDatabase(
          'v2044_search_page_${DateTime.now().microsecondsSinceEpoch}.db',
        );
        addTearDown(() => db.close());
        final storage = AppStorage.forTesting(database: db, prefs: prefs);

        final calledSources = <Set<ForumSource>>[];
        final fakeService = _RecordingFederatedSearchService(
          onSearch: (sources) => calledSources.add(sources),
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              appStorageProvider.overrideWithValue(storage),
              federatedSearchServiceProvider.overrideWithValue(fakeService),
            ],
            child: const MaterialApp(home: SearchPage()),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('NGA'), findsOneWidget);
        expect(find.text('虎扑'), findsOneWidget);
        expect(find.text('NGA+虎扑'), findsOneWidget);

        final searchBar = find.byType(SearchBar);
        await tester.tap(searchBar);
        await tester.pump();
        await tester.enterText(searchBar, 'Gemini');
        await tester.tap(find.byTooltip('搜索'));
        await tester.pumpAndSettle();

        expect(calledSources.last, {ForumSource.nga});
        final editable = tester.widget<EditableText>(find.byType(EditableText));
        expect(editable.focusNode.hasFocus, isFalse);

        await tester.tap(searchBar);
        await tester.pump();
        expect(editable.focusNode.hasFocus, isTrue);
        await tester.tap(find.text('NGA Gemini 讨论'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        await tester.pageBack();
        await tester.pumpAndSettle();
        expect(editable.focusNode.hasFocus, isFalse);

        await tester.tap(find.text('虎扑'));
        await tester.pumpAndSettle();
        expect(calledSources.last, {ForumSource.hupu});

        await tester.tap(find.text('NGA+虎扑'));
        await tester.pumpAndSettle();
        expect(calledSources.last, {ForumSource.nga, ForumSource.hupu});
      },
    );
  });
}
