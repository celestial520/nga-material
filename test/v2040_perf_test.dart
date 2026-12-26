import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nga_material/data/core/topic_parse_worker.dart';
import 'package:nga_material/data/hupu/hupu_parser.dart';
import 'package:nga_material/data/hupu/hupu_repository.dart';
import 'package:nga_material/parser/nga_html_cache.dart';
import 'package:nga_material/ui/widgets/nga_html_view.dart';

class _BytesAdapter implements HttpClientAdapter {
  _BytesAdapter(this.handler);

  final ResponseBody Function(RequestOptions options) handler;
  int calls = 0;

  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    calls++;
    return handler(options);
  }
}

void main() {
  group('v2.0.40 Batch 2 performance optimizations', () {
    test('HupuParser precomputes plainText and imageUrls during parse', () {
      final detail = HupuParser.parseThreadApiJson({
        'data': {
          'totalPage': 2,
          'thread': {
            'tid': '7001',
            'title': '性能测试帖',
            'username': 'OP',
            'content':
                '<p>主楼第一行</p><img src="//i1.hoopchina.com.cn/op.jpg" />',
            'replies': 25,
          },
          'replies': [
            {
              'pid': 'r1',
              'floor': 1,
              'username': 'JR1',
              'content':
                  '<p>回复正文</p><img data-origin="https://i1.hoopchina.com.cn/r1.jpg" />',
            },
          ],
        },
      }, tid: '7001', page: 1);

      expect(detail, isNotNull);
      expect(detail!.plainText, '主楼第一行');
      expect(detail.imageUrls, ['https://i1.hoopchina.com.cn/op.jpg']);
      expect(detail.replies.single.plainText, '回复正文');
      expect(
        detail.replies.single.imageUrls,
        ['https://i1.hoopchina.com.cn/r1.jpg'],
      );
    });

    test('TopicParseWorker parses Hupu API JSON and board HTML off main isolate', () async {
      final apiPayload = jsonEncode({
        'data': {
          'totalPage': 1,
          'thread': {
            'tid': '7002',
            'title': 'Isolate 解析标题',
            'username': 'JR',
            'content': '<p>${'内容' * 1200}</p>',
            'replies': 1,
          },
          'replies': [
            {'pid': '1', 'floor': 1, 'username': 'A', 'content': '<p>ok</p>'},
          ],
        },
      });
      final apiDetail = await TopicParseWorker.instance.parseHupuThreadApiBytes(
        utf8.encode(apiPayload),
        tid: '7002',
        page: 1,
      );
      expect(apiDetail, isNotNull);
      expect(apiDetail!.title, 'Isolate 解析标题');
      expect(apiDetail.replies, hasLength(1));

      final boardHtml =
          '<html><body>${' ' * 4200}<a href="/63991234.html">版块测试帖</a></body></html>';
      final boardPage = await TopicParseWorker.instance.parseHupuBoardHtmlBytes(
        utf8.encode(boardHtml),
        boardSlug: 'digital',
        page: 1,
      );
      expect(boardPage.topics, isNotEmpty);
      expect(boardPage.topics.first.tid, '63991234');
    });

    test('HupuRepository caches arbitrary pages and invalidates all pages by tid', () async {
      final dio = Dio();
      final adapter = _BytesAdapter((options) {
        final page = options.queryParameters['page'] ?? 1;
        return ResponseBody.fromBytes(
          utf8.encode(
            jsonEncode({
              'data': {
                'totalPage': 3,
                'thread': {
                  'tid': '7003',
                  'title': '多页缓存 p$page',
                  'username': 'OP',
                  'content': '<p>body</p>',
                  'replies': 50,
                },
                'replies': [
                  {
                    'pid': 'p$page-1',
                    'floor': 1,
                    'username': 'U',
                    'content': '<p>hi</p>',
                  },
                ],
              },
            }),
          ),
          200,
          headers: {
            Headers.contentTypeHeader: ['application/json; charset=utf-8'],
          },
        );
      });
      dio.httpClientAdapter = adapter;

      final repo = HupuRepository(dio);
      final p2 = await repo.fetchTopicDetail('7003', page: 2);
      expect(p2.title, '多页缓存 p2');
      expect(adapter.calls, 1);

      // 命中第 2 页缓存
      final p2Cached = await repo.fetchTopicDetail('7003', page: 2);
      expect(p2Cached.title, '多页缓存 p2');
      expect(adapter.calls, 1);

      // invalidateTopicDetailCache('7003') 同时失效所有页码缓存
      repo.invalidateTopicDetailCache('7003');
      expect(repo.getCachedTopicDetail('7003', page: 2), isNull);
    });

    test('NgaHtmlCache.quoteKey is order-independent and preserves single-entry format', () {
      expect(NgaHtmlCache.quoteKey(null), '');
      expect(NgaHtmlCache.quoteKey(const {}), '');
      expect(NgaHtmlCache.quoteKey({5: 'abcdef'}), '5:6');
      final a = NgaHtmlCache.quoteKey({10: 'aaa', 11: 'bb'});
      final b = NgaHtmlCache.quoteKey({11: 'bb', 10: 'aaa'});
      final c = NgaHtmlCache.quoteKey({10: 'aaa', 11: 'bbbb'});
      expect(a, b);
      expect(a, isNot(c));
    });

    testWidgets('NgaHtml uses plain Text fast path and honors wrapSelectionArea', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: NgaHtml(
              '纯文本快路径内容',
              wrapSelectionArea: false,
            ),
          ),
        ),
      );
      expect(find.text('纯文本快路径内容'), findsOneWidget);
      expect(find.byType(SelectionArea), findsNothing);
    });
  });
}
