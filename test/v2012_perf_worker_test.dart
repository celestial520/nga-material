import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:nga_material/data/core/topic_parse_worker.dart';

void main() {
  test('TopicParseWorker parses valid appSigned JSON + HTML off main thread', () async {
    await TopicParseWorker.instance.warmUp();

    final payload = json.encode({
      'template': 'read',
      'html': '''
        <html>
          <head><title>测试标题 NGA玩家社区</title></head>
          <body>
            <span id="postcontent0">主楼正文内容</span>
            <script>
              commonui.postArg.proc(0, 1001, 0, 0, 1700000000, '', '', '', '', '', '', '', '', '', '', '', 0, 0, 0, '');
            </script>
          </body>
        </html>
      ''',
    });
    final bytes = Uint8List.fromList(utf8.encode(payload));

    final outcome = await TopicParseWorker.instance.parseAppSignedBytes(
      bytes,
      tid: 12345,
      page: 1,
    );

    expect(outcome.serverErrorMessage, isNull);
    expect(outcome.formatErrorMessage, isNull);
    expect(outcome.data, isNotNull);
    expect(outcome.data!.replyList.isNotEmpty, isTrue);
  });

  test('TopicParseWorker detects std_error and error_code 15 cleanly', () async {
    final rateLimited = Uint8List.fromList(
      utf8.encode(json.encode({'error_code': '15'})),
    );
    final res1 = await TopicParseWorker.instance.parseAppSignedBytes(
      rateLimited,
      tid: 1,
      page: 1,
    );
    expect(res1.serverErrorMessage, '访问过于频繁，请稍后再试');

    final stdErr = Uint8List.fromList(
      utf8.encode(
        json.encode({
          'template': 'std_error',
          'html': '<!--msginfostart-->帖子不存在或已被删除<!--msginfoend-->',
        }),
      ),
    );
    final res2 = await TopicParseWorker.instance.parseAppSignedBytes(
      stdErr,
      tid: 1,
      page: 1,
    );
    expect(res2.serverErrorMessage, '帖子不存在或已被删除');
  });
}
