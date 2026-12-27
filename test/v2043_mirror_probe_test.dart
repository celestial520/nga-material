import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nga_material/core/theme.dart';
import 'package:nga_material/data/models/base_url_config.dart';
import 'package:nga_material/data/repositories/update_repository.dart';
import 'package:nga_material/providers/app_providers.dart';
import 'package:nga_material/ui/pages/about_page.dart';
import 'package:nga_material/data/core/app_database.dart';
import 'package:nga_material/data/models/topic.dart';
import 'package:nga_material/data/models/topic_detail.dart';
import 'package:nga_material/data/models/user.dart';
import 'package:nga_material/ui/pages/topic_detail_page.dart';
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

class _TestSettingsNotifier extends AppSettingsNotifier {
  @override
  AppSettingsState build() => const AppSettingsState(
    themeMode: ThemeMode.light,
    colorPreset: AppColorPreset.ngaClassic,
    baseUrlPreset: BaseUrlPreset.bbsNga,
    userAgentPreset: UserAgentPreset.android,
    fontScale: 1.0,
    listFontScale: 1.0,
    lineHeight: 1.5,
    blockUsers: [],
    blockWords: [],
    followedUsers: {},
    userNotes: {},
    downloadMirror: DownloadMirror.direct,
  );

  @override
  Future<void> setDownloadMirror(DownloadMirror mirror) async {
    state = state.copyWith(downloadMirror: mirror);
  }
}

class _FakeProbeUpdateRepository extends UpdateRepository {
  _FakeProbeUpdateRepository(this._results);

  final Map<DownloadMirror, MirrorProbeResult> _results;
  String? lastProbeApkUrl;

  @override
  Future<Map<DownloadMirror, MirrorProbeResult>> probeAllMirrors({
    String? probeApkUrl,
    Duration timeout = const Duration(seconds: 6),
    CancelToken? cancelToken,
    void Function(MirrorProbeResult result)? onSingleResult,
  }) async {
    lastProbeApkUrl = probeApkUrl;
    for (final m in DownloadMirror.values) {
      final res =
          _results[m] ??
          MirrorProbeResult(mirror: m, available: false, error: '连接失败');
      onSingleResult?.call(res);
    }
    return {
      for (final m in DownloadMirror.values)
        m:
            _results[m] ??
            MirrorProbeResult(mirror: m, available: false, error: '连接失败'),
    };
  }
}

void main() {
  group('v2.0.43 DownloadMirror probing & migration', () {
    test('migrates deprecated mirror names to active high-speed mirrors', () {
      expect(DownloadMirror.fromName('ghFast'), DownloadMirror.ghProxyEdgeOneOrg);
      expect(DownloadMirror.fromName('ghFileGeeker'), DownloadMirror.ghProxyCdnOrg);
      expect(DownloadMirror.fromName('ghProxyHk'), DownloadMirror.ghProxyHkOrg);
      expect(DownloadMirror.fromName(null), DownloadMirror.ghProxyEdgeOneOrg);
      expect(DownloadMirror.fromName('not_exist'), DownloadMirror.ghProxyEdgeOneOrg);
    });

    test('probeMirror validates APK ZIP magic header and rejects HTML error pages', () async {
      const apkUrl =
          'https://github.com/celestial520/nga-material/releases/download/v2.0.42/app.apk';
      final dio = Dio()
        ..httpClientAdapter = _StubAdapter((options) async {
          final url = options.uri.toString();
          if (url.startsWith('https://edgeone.gh-proxy.org/')) {
            expect(options.headers['Range'], 'bytes=0-63');
            return ResponseBody.fromBytes(
              Uint8List.fromList([0x50, 0x4B, 0x03, 0x04, 0x14, 0x00]),
              206,
            );
          }
          if (url.startsWith('https://tvv.tw/')) {
            // 假可用：返回 200 HTML 拦截页，必须判为不可用
            return ResponseBody.fromBytes(
              utf8.encode('<html><body>Blocked</body></html>'),
              200,
            );
          }
          return ResponseBody.fromBytes(const [], 404);
        });

      final repo = UpdateRepository(dio: dio);

      final ok = await repo.probeMirror(
        DownloadMirror.ghProxyEdgeOneOrg,
        probeApkUrl: apkUrl,
      );
      expect(ok.available, isTrue);
      expect(ok.latencyMs, isNotNull);
      expect(ok.latencyMs!, greaterThanOrEqualTo(1));

      final fakeHtml = await repo.probeMirror(
        DownloadMirror.tvvTw,
        probeApkUrl: apkUrl,
      );
      expect(fakeHtml.available, isFalse);
      expect(fakeHtml.error, '返回异常内容');

      final notFound = await repo.probeMirror(
        DownloadMirror.wgetLa,
        probeApkUrl: apkUrl,
      );
      expect(notFound.available, isFalse);
      expect(notFound.error, 'HTTP 404');
    });

    test('probeMirror validates pubspec.yaml fallback when APK URL is absent', () async {
      final dio = Dio()
        ..httpClientAdapter = _StubAdapter((options) async {
          if (options.uri.toString().startsWith('https://v6.gh-proxy.org/')) {
            return ResponseBody.fromBytes(
              utf8.encode('name: nga_material\nversion: 2.0.43+70\n'),
              200,
            );
          }
          throw DioException(
            requestOptions: options,
            type: DioExceptionType.connectionTimeout,
          );
        });

      final repo = UpdateRepository(dio: dio);

      final ok = await repo.probeMirror(DownloadMirror.ghProxyV6Org);
      expect(ok.available, isTrue);

      final timeout = await repo.probeMirror(DownloadMirror.direct);
      expect(timeout.available, isFalse);
      expect(timeout.error, '超时');
    });

    test('pickFastestMirror selects lowest-latency available route', () {
      final results = <DownloadMirror, MirrorProbeResult>{
        DownloadMirror.direct: const MirrorProbeResult(
          mirror: DownloadMirror.direct,
          available: false,
          error: '超时',
        ),
        DownloadMirror.ghProxyEdgeOneOrg: const MirrorProbeResult(
          mirror: DownloadMirror.ghProxyEdgeOneOrg,
          available: true,
          latencyMs: 320,
        ),
        DownloadMirror.ghProxyV6Org: const MirrorProbeResult(
          mirror: DownloadMirror.ghProxyV6Org,
          available: true,
          latencyMs: 145,
        ),
        DownloadMirror.tvvTw: const MirrorProbeResult(
          mirror: DownloadMirror.tvvTw,
          available: true,
          latencyMs: 510,
        ),
      };

      expect(
        UpdateRepository.pickFastestMirror(results),
        DownloadMirror.ghProxyV6Org,
      );
      expect(
        UpdateRepository.pickFastestMirror({
          DownloadMirror.direct: const MirrorProbeResult(
            mirror: DownloadMirror.direct,
            available: false,
            error: '超时',
          ),
        }),
        isNull,
      );
    });

    testWidgets('AboutPage one-click speed test probes routes and switches to fastest', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(430, 900));
      final fakeRepo = _FakeProbeUpdateRepository({
        DownloadMirror.ghProxyEdgeOneOrg: const MirrorProbeResult(
          mirror: DownloadMirror.ghProxyEdgeOneOrg,
          available: true,
          latencyMs: 420,
        ),
        DownloadMirror.ghProxyV6Org: const MirrorProbeResult(
          mirror: DownloadMirror.ghProxyV6Org,
          available: true,
          latencyMs: 128,
        ),
      });
      final container = ProviderContainer(
        overrides: [
          settingsProvider.overrideWith(_TestSettingsNotifier.new),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: AppThemeBuilder.buildLight(AppColorPreset.ngaClassic),
            home: AboutPage(updateRepository: fakeRepo),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('一键测速'), findsOneWidget);
      await tester.tap(find.text('一键测速'));
      await tester.pumpAndSettle();

      expect(
        container.read(settingsProvider).downloadMirror,
        DownloadMirror.ghProxyV6Org,
      );
      expect(find.textContaining('2 条可用'), findsOneWidget);
      expect(find.text('128ms'), findsOneWidget);
    });

    testWidgets('InAppUpdateDialog probes APK URL and selects fastest mirror', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(430, 900));
      const release = AppReleaseInfo(
        tagName: 'v2.0.43',
        name: 'v2.0.43',
        body: 'Mirror probe test',
        htmlUrl: 'https://github.com/celestial520/nga-material/releases/tag/v2.0.43',
        apkDownloadUrl:
            'https://github.com/celestial520/nga-material/releases/download/v2.0.43/nga-material-v2.0.43-release.apk',
        apkSize: 2048,
      );
      final fakeRepo = _FakeProbeUpdateRepository({
        DownloadMirror.ghProxyHkOrg: const MirrorProbeResult(
          mirror: DownloadMirror.ghProxyHkOrg,
          available: true,
          latencyMs: 190,
        ),
      });
      final container = ProviderContainer(
        overrides: [
          settingsProvider.overrideWith(_TestSettingsNotifier.new),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: AppThemeBuilder.buildLight(AppColorPreset.ngaClassic),
            home: Scaffold(
              body: InAppUpdateDialog(
                currentVersion: '2.0.42',
                release: release,
                updateRepository: fakeRepo,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('一键测速所有线路'));
      await tester.pumpAndSettle();

      expect(fakeRepo.lastProbeApkUrl, release.apkDownloadUrl);
      expect(
        container.read(settingsProvider).downloadMirror,
        DownloadMirror.ghProxyHkOrg,
      );
      expect(find.textContaining('已优选最快线路（190ms）'), findsOneWidget);
    });
  
    testWidgets(
      'TopicDetailPage updates floating page pill to 2 / 2 when scrolled to bottom with short page 2',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(430, 844));
        SharedPreferences.setMockInitialValues({});
        final prefs = await SharedPreferences.getInstance();
        final db = await databaseFactoryMemory.openDatabase(
          'v2043_page_pill_test.db',
        );
        addTearDown(() => db.close());
        final storage = AppStorage.forTesting(database: db, prefs: prefs);

        final page1Replies = <String, Reply>{
          for (var i = 0; i < 12; i++)
            '$i': Reply(
              pid: 1000 + i,
              tid: 999,
              lou: i,
              authorId: 1,
              content: '第 1 页第 $i 楼内容\n' * 4,
              commentList: const [],
              attachmentList: const [],
            ),
        };
        final page1 = TopicDetailData(
          topic: Topic(tid: 999, fid: 7, subject: '两页测试帖', authorId: 1),
          rows: 21,
          replyPageRows: 20,
          currentRows: 12,
          hotReplies: const [],
          groupList: const {},
          medalList: const {},
          userList: {'1': User(uid: 1, username: '楼主')},
          replyList: page1Replies,
        );
        final page2 = TopicDetailData(
          topic: Topic(tid: 999, fid: 7, subject: '两页测试帖', authorId: 1),
          rows: 21,
          replyPageRows: 20,
          currentRows: 1,
          hotReplies: const [],
          groupList: const {},
          medalList: const {},
          userList: {'1': User(uid: 1, username: '楼主')},
          replyList: {
            '0': Reply(
              pid: 2001,
              tid: 999,
              lou: 20,
              authorId: 1,
              content: '第 2 页短回复',
              commentList: const [],
              attachmentList: const [],
            ),
          },
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [appStorageProvider.overrideWithValue(storage)],
            child: MaterialApp(
              theme: AppThemeBuilder.buildLight(AppColorPreset.ngaClassic),
              home: TopicDetailPage(
                tid: 999,
                fid: 7,
                subject: '两页测试帖',
                offlinePages: [page1, page2],
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('1 / 2'), findsOneWidget);

        final scrollable = find.byType(Scrollable).first;
        await tester.drag(scrollable, const Offset(0, -4000));
        await tester.pumpAndSettle();
        await tester.drag(scrollable, const Offset(0, -4000));
        await tester.pumpAndSettle();

        expect(find.text('— 已加载全部 2 页 —'), findsOneWidget);
        expect(find.text('2 / 2'), findsOneWidget);

        await tester.drag(scrollable, const Offset(0, 8000));
        await tester.pumpAndSettle();
        expect(find.text('1 / 2'), findsOneWidget);
      },
    );
  });
}
