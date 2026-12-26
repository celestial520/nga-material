import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nga_material/data/core/nga_html_topic_parser.dart';
import 'package:nga_material/data/hupu/hupu_models.dart';
import 'package:nga_material/data/hupu/hupu_parser.dart';
import 'package:nga_material/data/hupu/hupu_repository.dart';
import 'package:nga_material/data/models/block.dart';
import 'package:nga_material/data/models/forum.dart';
import 'package:nga_material/data/models/user.dart';
import 'package:nga_material/data/repositories/forum_repository.dart';
import 'package:nga_material/data/repositories/topic_repository.dart';
import 'package:nga_material/data/sources/forum_source.dart';
import 'package:sembast/sembast_memory.dart';

class _CapturingAdapter implements HttpClientAdapter {
  _CapturingAdapter(this.handler);

  final ResponseBody Function(RequestOptions options) handler;
  final List<RequestOptions> requests = [];

  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    return handler(options);
  }
}

void main() {
  group('v2.0.39 Batch 1 bug fixes', () {
    test('HupuAccount handles malformed percent-encoding in u cookie', () {
      final acc = HupuAccount.parseFromCookieString(
        'u=123456%ZZbad; us=token_ok',
      );
      expect(acc, isNotNull);
      expect(acc!.uid, '123456');
    });

    test('HupuParser scopes synthetic reply pids by page', () {
      final json = {
        'title': '测试帖',
        'replies': {
          'total': 3,
          'list': [
            {'author': {'puname': 'A'}, 'content': '<p>hello</p>'},
            {'author': {'puname': 'B'}, 'content': '<p>world</p>'},
          ],
        },
      };
      final p1 = HupuParser.parseThreadApiJson(json, tid: '1', page: 1);
      final p2 = HupuParser.parseThreadApiJson(json, tid: '1', page: 2);
      expect(p1, isNotNull);
      expect(p2, isNotNull);
      expect(p1!.replies.map((r) => r.pid).toList(), ['r_1_0', 'r_1_1']);
      expect(p2!.replies.map((r) => r.pid).toList(), ['r_2_0', 'r_2_1']);
    });

    test('HupuParser prefers quoteUserObj nickname over header avatar URL', () {
      final json = {
        'title': '测试引用',
        'replies': {
          'list': [
            {
              'pid': '900',
              'author': {'puname': '回帖人'},
              'content': '<p>回复</p>',
              'quote': {
                'pid': '100',
                'header': 'https://i1.hoopchina.com.cn/avatar.jpg',
                'userInfo': {'puname': '原作者昵称'},
                'content': '<p>原话</p>',
              },
            },
          ],
        },
      };
      final detail = HupuParser.parseThreadApiJson(json, tid: '1', page: 1);
      expect(detail!.replies.single.quoteAuthor, '原作者昵称');
    });

    test('HupuParser normalizeHupuHtml supports data-origin and preserves data-thumb-src', () {
      const html =
          '<img data-thumb-src="https://a/t.jpg" data-origin="//img.hupu.com/full.jpg" alt="x">';
      final out = HupuParser.normalizeHupuHtml(html);
      expect(out, contains('data-thumb-src="https://a/t.jpg"'));
      expect(out, contains('src="https://img.hupu.com/full.jpg"'));
    });

    test('HupuRepository rejects contradictory status 200 with code 401', () async {
      final dio = Dio();
      dio.httpClientAdapter = _CapturingAdapter(
        (_) => ResponseBody.fromString(
          jsonEncode({'status': 200, 'code': 401, 'msg': '未登录'}),
          200,
          headers: {
            Headers.contentTypeHeader: ['application/json'],
          },
        ),
      );
      final repo = HupuRepository(dio);
      final res = await repo.lightReply(tid: '1', pid: '2');
      expect(res.success, isFalse);
      expect(res.message, '未登录');
    });

    test('NgaHtmlTopicParser scopes comments per floor and keeps nested spans', () {
      const html = '''
<html><body>
<script>var __CURRENT_TID=123; var __CURRENT_FID=7; var __PAGE={0:1,1:2,2:20};</script>
<span id="postsubject0">标题</span>
<div id="postcontent0">主楼</div>
<div id="comment_for_10">
  <span id="commentposterinfo_101"></span>
  <span id="postcomment_101"><span>嵌套高亮</span>文本</span>
  <span id="commentInfo_101"><span title="reply time">2026-12-01 10:00</span></span>
</div>
<div id="postcontent1">二楼</div>
<div id="comment_for_20">
  <span id="commentposterinfo_201"></span>
  <span id="postcomment_201">二楼贴条</span>
  <span id="commentInfo_201"><span title="reply time">2026-12-01 11:00</span></span>
</div>
<script>
commonui.postArg.proc(0,'','','postcontent0','','','','','','',10,0,0,100,1700000000,'0,0,0','','','');
commonui.postArg.proc(1,'','','postcontent1','','','','','','',20,0,0,101,1700000001,'0,0,0','','','');
commonui.postArg.proc('_101','','','','','','','','','',101,1,0,102,1700000002,'0,0,0','','','');
commonui.postArg.proc('_201','','','','','','','','','',201,1,0,103,1700000003,'0,0,0','','','');
</script>
</body></html>
''';
      final parsed = NgaHtmlTopicParser.parseTopicHtml(html, tid: 123, page: 1);
      expect(parsed, isNotNull);
      final mainComments = parsed!.replyList['0']!.commentList;
      final secondComments = parsed.replyList['1']!.commentList;
      expect(mainComments.map((c) => c.pid).toList(), [101]);
      expect(mainComments.single.content, '<span>嵌套高亮</span>文本');
      expect(secondComments.map((c) => c.pid).toList(), [201]);
    });

    test('TopicRepository encodes attachments in createTopic and createReply', () async {
      final db = await databaseFactoryMemory.openDatabase('test_v2039_topic');
      final dio = Dio(BaseOptions(baseUrl: 'https://bbs.nga.cn/'));
      final adapter = _CapturingAdapter(
        (_) => ResponseBody.fromString(
          '<!--msgcodestart-->0<!--msgcodeend--><!--msginfostart-->发帖完毕<!--msginfoend-->',
          200,
        ),
      );
      dio.httpClientAdapter = adapter;
      final repo = TopicRepository(db, dio);

      await repo.createTopic(
        fid: 7,
        subject: 'hi',
        content: 'body',
        attachments: 'a+b\tc&d=e',
        attachmentsCheck: 'x+y\tz=1',
      );
      await repo.createReply(
        tid: 1,
        fid: 7,
        content: 'reply',
        attachments: 'a+b\tc',
        attachmentsCheck: 'x+y\tz',
      );

      final body0 = adapter.requests[0].data as String;
      final body1 = adapter.requests[1].data as String;
      expect(body0, contains('attachments=a%2Bb%09c%26d%3De'));
      expect(body0, contains('attachments_check=x%2By%09z%3D1'));
      expect(body1, contains('attachments=a%2Bb%09c'));
      expect(body1, contains('attachments_check=x%2By%09z'));
    });

    test('BlockedTopicRule isolates NGA and Hupu while keeping legacy compatibility', () {
      const ngaRule = BlockedTopicRule(
        tid: 100,
        subject: 'NGA帖',
        mode: BlockedTopicMode.hide,
        createdAtMs: 1700000000000,
        source: ForumSource.nga,
      );
      const hupuRule = BlockedTopicRule(
        tid: 100,
        subject: '虎扑帖',
        mode: BlockedTopicMode.collapse,
        createdAtMs: 1700000000000,
        source: ForumSource.hupu,
      );
      const legacyRule = BlockedTopicRule(
        tid: 101,
        subject: '旧规则',
        mode: BlockedTopicMode.hide,
        createdAtMs: 1700000000000,
      );

      expect(ngaRule.matchesSource(ForumSource.nga), isTrue);
      expect(ngaRule.matchesSource(ForumSource.hupu), isFalse);
      expect(hupuRule.matchesSource(ForumSource.hupu), isTrue);
      expect(hupuRule.matchesSource(ForumSource.nga), isFalse);
      expect(legacyRule.matchesSource(ForumSource.nga), isTrue);
      expect(legacyRule.matchesSource(ForumSource.hupu), isTrue);

      final roundTrip = BlockedTopicRule.fromJson(hupuRule.toJson());
      expect(roundTrip.source, ForumSource.hupu);
    });

    test('ForumRepository.syncFavouriteList clears local cache on empty list response', () async {
      final db = await databaseFactoryMemory.openDatabase('test_v2039_forum');
      final dio = Dio(BaseOptions(baseUrl: 'https://bbs.nga.cn/'));
      dio.httpClientAdapter = _CapturingAdapter(
        (_) => ResponseBody.fromString(
          jsonEncode({'0': []}),
          200,
          headers: {
            Headers.contentTypeHeader: ['application/json'],
          },
        ),
      );
      const user = CacheUser('42', 'cid', 'tester', true);
      final repo = ForumRepository(db, dio, () async => user);
      await repo.saveFavouriteOrder(const [Forum(7, '议事厅')]);
      final synced = await repo.syncFavouriteList();
      expect(synced, isEmpty);
    });
  });
}
