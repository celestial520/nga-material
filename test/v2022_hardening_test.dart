import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nga_material/data/core/topic_parse_worker.dart';
import 'package:nga_material/data/repositories/update_repository.dart';
import 'package:nga_material/parser/content_parser.dart';

class _FakeApkAdapter implements HttpClientAdapter {
  _FakeApkAdapter(this.payload);

  final Uint8List payload;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    return ResponseBody.fromBytes(
      payload,
      200,
      headers: {
        Headers.contentLengthHeader: ['${payload.length}'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  test('NgaContentParser does not serve stale quote body when same PID updates', () {
    const raw = '[b]Reply to [pid=100,200,1]Reply[/pid] Post by [uid=1]Tester[/uid] (2026-12-18 10:00)[/b]\n新回复';

    final first = NgaContentParser.parse(
      raw,
      tid: 200,
      pid: 101,
      quoteBodyByPid: const {100: '旧的引用正文'},
    );
    final second = NgaContentParser.parse(
      raw,
      tid: 200,
      pid: 101,
      quoteBodyByPid: const {100: '更新后的引用正文'},
    );

    expect(first, contains('旧的引用正文'));
    expect(second, contains('更新后的引用正文'));
    expect(second, isNot(contains('旧的引用正文')));
  });

  test('TopicParseWorker recovers automatically after unexpected Isolate exit', () async {
    await TopicParseWorker.instance.warmUp();
    TopicParseWorker.instance.debugTerminateForTest();
    // Give the exitPort event a moment to fire and reset internal worker state.
    await Future<void>.delayed(const Duration(milliseconds: 50));

    final payload = Uint8List.fromList(
      utf8.encode(
        json.encode({
          'template': 'read',
          'html': '''
            <html>
              <head><title>自愈测试 NGA玩家社区</title></head>
              <body>
                <span id="postcontent0">Isolate 重启后解析成功</span>
                <script>
                  commonui.postArg.proc(0, 2001, 0, 0, 1700000000, '', '', '', '', '', '', '', '', '', '', '', 0, 0, 0, '');
                </script>
              </body>
            </html>
          ''',
        }),
      ),
    );

    final outcome = await TopicParseWorker.instance.parseAppSignedBytes(
      payload,
      tid: 99999,
      page: 1,
    );

    expect(outcome.serverErrorMessage, isNull);
    expect(outcome.formatErrorMessage, isNull);
    expect(outcome.data, isNotNull);
    expect(outcome.data!.replyList.isNotEmpty, isTrue);
  });

  test('UpdateRepository preserves old APK on size mismatch and cleans up after valid download', () async {
    final tempDir = await Directory.systemTemp.createTemp('nga_update_test_');
    addTearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    final oldApk = File('${tempDir.path}/nga_material_update_v2.0.21.apk');
    await oldApk.writeAsBytes(List<int>.filled(2048, 0x41));

    // 1. Mismatched size should throw and keep oldApk intact.
    final badDio = Dio()..httpClientAdapter = _FakeApkAdapter(Uint8List(2048));
    final badRepo = UpdateRepository(dio: badDio);
    await expectLater(
      () => badRepo.downloadApk(
        rawUrl: 'https://github.com/celestial520/nga-material/releases/download/v2.0.22/app.apk',
        versionTag: 'v2.0.22',
        mirror: DownloadMirror.direct,
        expectedSizeBytes: 4096,
        onProgress: (_, _) {},
        tempDir: tempDir,
      ),
      throwsA(isA<FormatException>()),
    );
    expect(await oldApk.exists(), isTrue);

    // 2. Exact size match should succeed and clean up oldApk.
    final goodDio = Dio()..httpClientAdapter = _FakeApkAdapter(Uint8List(4096));
    final goodRepo = UpdateRepository(dio: goodDio);
    final savedPath = await goodRepo.downloadApk(
      rawUrl: 'https://github.com/celestial520/nga-material/releases/download/v2.0.22/app.apk',
      versionTag: 'v2.0.22',
      mirror: DownloadMirror.direct,
      expectedSizeBytes: 4096,
      onProgress: (_, _) {},
      tempDir: tempDir,
    );
    expect(await File(savedPath).exists(), isTrue);
    expect(await File(savedPath).length(), 4096);
    expect(await oldApk.exists(), isFalse);
  });
}
