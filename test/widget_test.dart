import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:fast_gbk/fast_gbk.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nga_material/core/app_icon_service.dart';
import 'package:nga_material/core/app_logger.dart';
import 'package:nga_material/core/code_utils.dart' as code_utils;
import 'package:nga_material/core/layout.dart';
import 'package:nga_material/core/name_utils.dart';
import 'package:nga_material/core/search_paging.dart';
import 'package:nga_material/core/share_card_metrics.dart';
import 'package:nga_material/core/nga_crypt.dart';
import 'package:nga_material/core/nga_domains.dart';
import 'package:nga_material/core/theme.dart';
import 'package:nga_material/data/core/nga_app_signer.dart';
import 'package:nga_material/data/core/nga_dio_configurator.dart';
import 'package:nga_material/data/core/nga_html_topic_parser.dart';
import 'package:nga_material/data/models/base_url_config.dart';
import 'package:nga_material/data/models/block.dart';
import 'package:nga_material/data/models/saved_topic.dart';
import 'package:nga_material/data/models/forum.dart';
import 'package:nga_material/data/models/topic.dart';
import 'package:nga_material/data/models/topic_detail.dart';
import 'package:nga_material/data/models/user.dart';
import 'package:nga_material/data/repositories/forum_repository.dart';
import 'package:nga_material/data/repositories/saved_topic_store.dart';
import 'package:nga_material/data/repositories/topic_repository.dart';
import 'package:nga_material/data/repositories/update_repository.dart';
import 'package:nga_material/parser/content_parser.dart';
import 'package:nga_material/parser/nga_html_cache.dart';
import 'package:nga_material/providers/app_providers.dart';
import 'package:nga_material/ui/pages/about_page.dart';
import 'package:nga_material/ui/pages/forums_page.dart';
import 'package:nga_material/ui/pages/home_shell.dart';
import 'package:nga_material/ui/pages/logs_page.dart';
import 'package:nga_material/ui/pages/settings_page.dart';
import 'package:nga_material/ui/pages/topic_detail_page.dart';
import 'package:nga_material/ui/widgets/error_retry_view.dart';
import 'package:nga_material/ui/widgets/nga_html_view.dart';
import 'package:nga_material/ui/widgets/reply_card.dart';
import 'package:sembast/sembast_memory.dart';

void main() {
  group('NgaDomains & Cookie Security', () {
    test('normalizes dead image origins to nga.cn', () {
      expect(
        normalizeNgaImageUrl('https://img.nga.178.com/attachments/a.jpg'),
        'https://img.nga.cn/attachments/a.jpg',
      );
      expect(
        normalizeNgaImageUrl('//img4.ngacn.cc/ngabbs/post/smile/ac0.png'),
        'https://img4.nga.cn/ngabbs/post/smile/ac0.png',
      );
    });

    test('only attaches login cookies to NGA or configured base hosts', () {
      expect(
        NgaDioConfigurator.shouldAttachLoginCookie(
          RequestOptions(path: 'https://bbs.nga.cn/thread.php'),
        ),
        isTrue,
      );
      expect(
        NgaDioConfigurator.shouldAttachLoginCookie(
          RequestOptions(path: 'https://example.com/pic.png'),
        ),
        isFalse,
      );
    });
  });

  group('NGA Parser & Crypto', () {
    test('parses quotes, collapse, emoticons, dice, and images', () {
      final html = NgaContentParser.parse(
        '[quote][pid=100,200,1]Reply[/pid] [b]Post by [uid=1]Alice[/uid] (2026-01-01):[/b]\nHello[/quote]'
        '[collapse=Spoiler]Secret[/collapse]'
        '[s:ac:goodjob]'
        '[dice]d100[/dice]'
        '[img]./mon_202601/01/pic.png[/img]',
        authorId: 1,
        tid: 200,
        pid: 101,
      );
      expect(html, contains('<nga_quote'));
      expect(html, contains("title='Spoiler'"));
      expect(html, contains('<nga_emoticon'));
      expect(html, contains('🎲 d100 →'));
      expect(
        html,
        contains('https://img.nga.cn/attachments/mon_202601/01/pic.png'),
      );
    });

    test('RC4 NgaCrypt roundtrip works with Chinese text', () {
      final cipher = NgaCrypt.encrypt('secret123', '你好艾泽拉斯');
      expect(NgaCrypt.isValidCipher(cipher), isTrue);
      expect(NgaCrypt.decrypt('secret123', cipher), '你好艾泽拉斯');
    });

    test('decodes anonymous username cleanly', () {
      expect(
        getShowName('#anony_1234567890abcdef'),
        isNot('#anony_1234567890abcdef'),
      );
      expect(getShowName('普通用户名'), '普通用户名');
    });
  });

  group('Models & Blocklist', () {
    test('parses TopicDetailData with list-encoded __U and __R', () {
      final data = TopicDetailData.fromJson({
        '__T': {'tid': 123, 'fid': 7, 'subject': 'Test Subject', 'authorid': 1},
        '__U': {
          '1': {'uid': 1, 'username': 'Tester', 'groupid': 1},
          '__GROUPS': {
            '1': {'0': '学徒', '2': 1},
          },
        },
        '__R': [
          {'pid': 999, 'tid': 123, 'authorid': 1, 'lou': 0, 'content': 'Body'},
        ],
        '__ROWS': 1,
        '__R__ROWS_PAGE': 20,
      });
      expect(data.topic.tid, 123);
      expect(data.userList['1']?.username, 'Tester');
      expect(data.groupList['1']?.name, '学徒');
      expect(data.replyList['0']?.content, 'Body');
    });

    test('handles PHP empty string sub_forums without throwing', () {
      final listData = TopicListData.fromJson({
        '__F': {'fid': 436, 'sub_forums': ''},
        '__T': {
          '0': {'tid': 999, 'fid': 436, 'subject': '手机研究所测试贴', 'parent': ''},
        },
        '__ROWS': 1,
      }, 1);
      expect(listData.forum.fid, 436);
      expect(listData.forum.subForums, isEmpty);
      expect(listData.topics.first.subject, '手机研究所测试贴');
    });

    test('BlockMatcher filters blocked users and keywords', () {
      final matcher = BlockMatcher(users: ['123', 'BadUser'], words: ['广告']);
      expect(
        matcher.matchesTopic(const Topic(tid: 1, subject: '纯属广告贴')),
        isTrue,
      );
      expect(
        matcher.matchesTopic(
          const Topic(tid: 2, authorId: 123, subject: '正常标题'),
        ),
        isTrue,
      );
      expect(
        matcher.matchesTopic(
          const Topic(tid: 3, author: 'GoodUser', subject: '正常讨论'),
        ),
        isFalse,
      );
    });
  });

  group('Search result pagination', () {
    test('appends the next page after de-duplicating by tid', () {
      final merged = mergeSearchPage(
        current: const [Topic(tid: 1), Topic(tid: 2)],
        incoming: const [Topic(tid: 2), Topic(tid: 3)],
        nextPage: 2,
        maxPage: 5,
      );
      expect(merged.topics.map((t) => t.tid), [1, 2, 3]);
      expect(merged.added, 1);
      expect(merged.hasMore, isTrue);
    });

    test('stops at the last page even when new rows were appended', () {
      final merged = mergeSearchPage(
        current: const [Topic(tid: 1)],
        incoming: const [Topic(tid: 2), Topic(tid: 3)],
        nextPage: 3,
        maxPage: 3,
      );
      expect(merged.topics.length, 3);
      expect(merged.added, 2);
      expect(merged.hasMore, isFalse);
    });

    test('stops when the page is empty', () {
      final merged = mergeSearchPage(
        current: const [Topic(tid: 1)],
        incoming: const [],
        nextPage: 2,
        maxPage: 0,
      );
      expect(merged.topics.length, 1);
      expect(merged.added, 0);
      expect(merged.hasMore, isFalse);
    });

    test('stops when every row was already loaded', () {
      final merged = mergeSearchPage(
        current: const [Topic(tid: 1), Topic(tid: 2)],
        incoming: const [Topic(tid: 1), Topic(tid: 2)],
        nextPage: 2,
        maxPage: 9,
      );
      expect(merged.topics.map((t) => t.tid), [1, 2]);
      expect(merged.added, 0);
      expect(merged.hasMore, isFalse);
    });

    test('keeps paging when maxPage is unknown', () {
      final merged = mergeSearchPage(
        current: const [Topic(tid: 1)],
        incoming: const [Topic(tid: 2)],
        nextPage: 2,
        maxPage: 0,
      );
      expect(merged.added, 1);
      expect(merged.hasMore, isTrue);
    });

    test('keeps rows without tid because they cannot be de-duplicated', () {
      final merged = mergeSearchPage(
        current: const [],
        incoming: const [Topic(subject: 'no tid row')],
        nextPage: 1,
        maxPage: 0,
      );
      expect(merged.topics.length, 1);
      expect(merged.added, 1);
      expect(merged.hasMore, isTrue);
    });
  });

  group('Favourite forum drag reorder', () {
    List<Forum> favs() => [
      Forum(10, 'A'),
      Forum(11, 'B'),
      Forum(12, 'C'),
      Forum(13, 'D'),
    ];
    String key(Forum f) => f.identity.storageKey;
    String names(List<Forum> list) => list.map((f) => f.name).join(',');

    test('moves a card down onto a lower slot', () {
      final list = favs();
      final next = reorderByIdentity(list, key(list[0]), key(list[2]));
      expect(names(next), 'B,C,A,D');
      // 拖到谁身上就占谁的格子，被顶掉的那个往左挪一格
      expect(next[2].name, 'A');
      expect(names(list), 'A,B,C,D', reason: '原列表不能被就地修改');
    });

    test('moves a card up onto a higher slot', () {
      final list = favs();
      final next = reorderByIdentity(list, key(list[3]), key(list[1]));
      expect(names(next), 'A,D,B,C');
    });

    test('keeps the list untouched when dropping onto itself', () {
      final list = favs();
      expect(identical(reorderByIdentity(list, key(list[1]), key(list[1])), list),
          isTrue);
    });

    test('ignores unknown identities', () {
      final list = favs();
      expect(identical(reorderByIdentity(list, '0:999', key(list[1])), list),
          isTrue);
      expect(identical(reorderByIdentity(list, key(list[1]), '0:999'), list),
          isTrue);
    });

    test('stays consistent across consecutive cross-row drags', () {
      var list = favs();
      // 第一行首格拖到第二行末格
      list = reorderByIdentity(list, key(list[0]), key(list[3]));
      expect(names(list), 'B,C,D,A');
      // 再拖回去，跨行连续搬运
      list = reorderByIdentity(list, '0:12', '0:11');
      expect(names(list), 'C,B,D,A');
      list = reorderByIdentity(list, '0:13', '0:12');
      expect(names(list), 'D,C,B,A');
      // 全程不丢项、不重复
      expect(list.length, 4);
      expect(list.map(key).toSet(), {'0:10', '0:11', '0:12', '0:13'});
    });
  });

  group('Adaptive Phone & Tablet Layout', () {
    testWidgets(
      'MasterDetailLayout switches between single pane and split pane',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(400, 800));
        await tester.pumpWidget(
          MaterialApp(
            theme: AppThemeBuilder.buildLight(AppColorPreset.ngaClassic),
            home: MasterDetailLayout(
              masterBuilder: (_, isTwoPane) => Text('master:$isTwoPane'),
              detailBuilder: (_) => const Text('detail'),
            ),
          ),
        );
        expect(find.text('master:false'), findsOneWidget);
        expect(find.text('detail'), findsNothing);

        await tester.binding.setSurfaceSize(const Size(1024, 768));
        await tester.pumpAndSettle();
        expect(find.text('master:true'), findsOneWidget);
        expect(find.text('detail'), findsOneWidget);
      },
    );

    test('WindowSizeClass classifies phone vs tablet correctly', () {
      expect(WindowSizeClass.fromWidth(390), WindowSizeClass.compact);
      expect(WindowSizeClass.fromWidth(720), WindowSizeClass.medium);
      expect(WindowSizeClass.fromWidth(1024), WindowSizeClass.expanded);
      expect(HomeShell, isNotNull);
    });
  });

  group('GitHub Update Checker', () {
    test('compares semantic version tags accurately', () {
      expect(AppReleaseInfo.isNewerVersion('v1.0.1', '1.0.0'), isTrue);
      expect(AppReleaseInfo.isNewerVersion('v1.1.0', '1.0.9'), isTrue);
      expect(AppReleaseInfo.isNewerVersion('v2.0.0', '1.9.9'), isTrue);
      expect(AppReleaseInfo.isNewerVersion('v1.0.0', '1.0.0'), isFalse);
      expect(AppReleaseInfo.isNewerVersion('v0.9.9', '1.0.0'), isFalse);
    });

    test('resolves GitHub direct and mirror URLs properly', () {
      const raw =
          'https://github.com/celestial520/nga-material/releases/download/v1.0.2/nga-material-v1.0.2-release.apk';
      expect(DownloadMirror.direct.resolveUrl(raw), raw);
      expect(
        DownloadMirror.ghProxyEdgeOneOrg.resolveUrl(raw),
        'https://edgeone.gh-proxy.org/$raw',
      );
      expect(
        DownloadMirror.ghProxyV6Org.resolveUrl(raw),
        'https://v6.gh-proxy.org/$raw',
      );
      expect(
        DownloadMirror.ghProxyHkOrg.resolveUrl(raw),
        'https://hk.gh-proxy.org/$raw',
      );
      expect(
        DownloadMirror.ghProxyCdnOrg.resolveUrl(raw),
        'https://cdn.gh-proxy.org/$raw',
      );
      expect(
        DownloadMirror.ghProxyOrg.resolveUrl(raw),
        'https://gh-proxy.org/$raw',
      );
      expect(
        DownloadMirror.tvvTw.resolveUrl(raw),
        'https://tvv.tw/$raw',
      );
      expect(
        DownloadMirror.ghProxyNet.resolveUrl(raw),
        'https://ghproxy.net/$raw',
      );
      expect(
        DownloadMirror.wgetLa.resolveUrl(raw),
        'https://wget.la/$raw',
      );
      expect(
        DownloadMirror.ghProxyEdgeOne.resolveUrl(raw),
        'https://edgeone.gh-proxy.com/$raw',
      );
      expect(
        DownloadMirror.ghProxy.resolveUrl(raw),
        'https://gh-proxy.com/$raw',
      );
    });
  });

  group('Quote Collapse & Expand Behavior', () {
    testWidgets('expands long quote without triggering floor jump callback', (
      tester,
    ) async {
      var jumped = false;
      final longQuoteHtml =
          "<nga_quote author='Tester' date='2026-12-13'>"
          '第一行内容<br/>第二行内容<br/>第三行内容<br/>第四行内容<br/>第五行内容<br/>第六行内容'
          '</nga_quote>';

      await tester.binding.setSurfaceSize(const Size(360, 700));
      await tester.pumpWidget(
        MaterialApp(
          theme: AppThemeBuilder.buildLight(AppColorPreset.ngaClassic),
          home: Scaffold(
            body: NgaHtml(
              longQuoteHtml,
              onTapQuote: (_, _) => jumped = true,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('展开'), findsOneWidget);
      await tester.tap(find.text('展开'));
      await tester.pumpAndSettle();
      expect(find.text('收起'), findsOneWidget);
      expect(jumped, isFalse);

      await tester.tap(find.text('回复 Tester · 2026-12-13'));
      await tester.pumpAndSettle();
      expect(jumped, isTrue);
    });
  });

  group('TopicDetailPage Jump-Back FAB', () {
    testWidgets(
      'replaces reply + FAB in place with undo on quote/top jump, ignores slider, and restores + after one tap',
      (tester) async {
        final db = await databaseFactoryMemory.openDatabase('jump_fab_test.db');
        addTearDown(() => db.close());

        await tester.binding.setSurfaceSize(const Size(390, 844));
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              settingsProvider.overrideWith(_TestAppSettingsNotifier.new),
              topicRepositoryProvider.overrideWithValue(
                _FakeTopicRepository(db),
              ),
              historyTopicIdsProvider.overrideWith((ref) async => <int>{}),
            ],
            child: MaterialApp(
              theme: AppThemeBuilder.buildLight(AppColorPreset.ngaClassic),
              home: const TopicDetailPage(
                tid: 123,
                subject: 'Test Jump Thread',
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final fabFinder = find.byType(FloatingActionButton);
        expect(fabFinder, findsOneWidget);
        expect(find.byIcon(Icons.add), findsOneWidget);
        expect(find.byIcon(Icons.undo), findsNothing);
        final initialSize = tester.getSize(fabFinder);
        final initialShape = tester.widget<FloatingActionButton>(fabFinder).shape;
        expect(
          initialShape,
          RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        );

        // Slider jump from page 1 to page 2 must NOT activate undo FAB.
        await tester.tap(find.text('1 / 2'));
        await tester.pumpAndSettle();
        final slider = find.byType(Slider);
        await tester.tapAt(tester.getTopRight(slider) - const Offset(4, 0));
        await tester.pumpAndSettle();
        await tester.tap(find.text('跳转'));
        await tester.pumpAndSettle();

        expect(find.text('2 / 2'), findsOneWidget);
        expect(fabFinder, findsOneWidget);
        expect(find.byIcon(Icons.add), findsOneWidget);
        expect(find.byIcon(Icons.undo), findsNothing);

        // Quote jump from page 2 to page 1 OP swaps + FAB into undo in place.
        await tester.tap(find.text('回复 Alice · 2026-01-01'));
        await tester.pumpAndSettle();

        expect(find.text('1 / 2'), findsOneWidget);
        expect(fabFinder, findsOneWidget);
        expect(find.byIcon(Icons.undo), findsOneWidget);
        expect(find.byIcon(Icons.add), findsNothing);
        expect(tester.getSize(fabFinder), initialSize);
        expect(
          tester.widget<FloatingActionButton>(fabFinder).shape,
          initialShape,
        );

        // Tapping undo once returns to page 2 and immediately restores + FAB.
        await tester.tap(fabFinder);
        await tester.pumpAndSettle();

        expect(find.text('2 / 2'), findsOneWidget);
        expect(fabFinder, findsOneWidget);
        expect(find.byIcon(Icons.add), findsOneWidget);
        expect(find.byIcon(Icons.undo), findsNothing);

        // Tapping top title on page 2 jumps to page 1 and activates undo FAB.
        await tester.tap(find.byKey(const Key('topic_detail_appbar_top_tap')));
        await tester.pumpAndSettle();

        expect(find.text('1 / 2'), findsOneWidget);
        expect(fabFinder, findsOneWidget);
        expect(find.byIcon(Icons.undo), findsOneWidget);
        expect(find.byIcon(Icons.add), findsNothing);

        await tester.tap(fabFinder);
        await tester.pumpAndSettle();

        expect(find.text('2 / 2'), findsOneWidget);
        expect(find.byIcon(Icons.add), findsOneWidget);
        expect(find.byIcon(Icons.undo), findsNothing);
      },
    );

    testWidgets(
      'top-aligns with 10% headroom on quote jump and jump-back',
      (tester) async {
        final db = await databaseFactoryMemory.openDatabase('center_jump_test.db');
        addTearDown(() => db.close());

        await tester.binding.setSurfaceSize(const Size(390, 844));
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              settingsProvider.overrideWith(_TestAppSettingsNotifier.new),
              topicRepositoryProvider.overrideWithValue(
                _MultiFloorTopicRepository(db),
              ),
              historyTopicIdsProvider.overrideWith((ref) async => <int>{}),
            ],
            child: MaterialApp(
              theme: AppThemeBuilder.buildLight(AppColorPreset.ngaClassic),
              home: const TopicDetailPage(
                tid: 456,
                subject: 'Center Position Thread',
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Jump via slider to page 2
        await tester.tap(find.text('1 / 2'));
        await tester.pumpAndSettle();
        final slider = find.byType(Slider);
        await tester.tapAt(tester.getTopRight(slider) - const Offset(4, 0));
        await tester.pumpAndSettle();
        await tester.tap(find.text('跳转'));
        await tester.pumpAndSettle();
        expect(find.text('2 / 2'), findsOneWidget);

        // Scroll page 2 until floor #30 (pid 210) is visible and tap its quote
        final quoteFinder = find.text('回复 Alice · 2026-01-01');
        await tester.scrollUntilVisible(
          quoteFinder,
          250,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        await tester.tap(quoteFinder);
        await tester.pumpAndSettle();

        // v1.1.12: target floor #10 on page 1 now aligns to the top edge
        expect(find.text('1 / 2'), findsOneWidget);
        final targetFloor = find.ancestor(
          of: find.text('#10'),
          matching: find.byType(ReplyCard),
        );
        expect(targetFloor, findsOneWidget);
        final targetViewportTop = tester
            .getTopLeft(
              find
                  .ancestor(
                    of: targetFloor,
                    matching: find.byType(Scrollable),
                  )
                  .first,
            )
            .dy;
        // v1.1.14: alignment 0.1，目标楼层距视口顶部保留约 10% 余量
        final targetGap =
            tester.getTopLeft(targetFloor).dy - targetViewportTop;
        expect(targetGap, greaterThanOrEqualTo(0));
        expect(targetGap, lessThan(422 * 0.1 + 60));
        // 不再垂直居中：卡片中心必须明显高于屏幕中线
        expect(tester.getCenter(targetFloor).dy, lessThan(422 - 80));

        // Tap undo once -> returns to page 2 and top-aligns source floor #30
        await tester.tap(find.byType(FloatingActionButton));
        await tester.pumpAndSettle();

        expect(find.text('2 / 2'), findsOneWidget);
        expect(find.byIcon(Icons.add), findsOneWidget);
        final sourceFloor = find.ancestor(
          of: find.text('#30'),
          matching: find.byType(ReplyCard),
        );
        expect(sourceFloor, findsOneWidget);
        final sourceViewportTop = tester
            .getTopLeft(
              find
                  .ancestor(
                    of: sourceFloor,
                    matching: find.byType(Scrollable),
                  )
                  .first,
            )
            .dy;
        final sourceGap =
            tester.getTopLeft(sourceFloor).dy - sourceViewportTop;
        expect(sourceGap, greaterThanOrEqualTo(0));
        expect(sourceGap, lessThan(422 * 0.1 + 60));
        expect(tester.getCenter(sourceFloor).dy, lessThan(422 - 80));
      },
    );
  });

  group('JSON Resilience & Dio Response Parsing', () {
    test('sanitizes invalid escapes, trailing commas, and JS wrappers without touching strings', () {
      const raw = r'''
window.script_muti_get_var_store={
  data: {
    msg: "it\'s a regex \\d+ and \d+ with \x41 and \u12 incomplete and {keep:me}",
    list: ["a", "b",],
  },
};
''';
      final outer = code_utils.extractOuterJsonObject(
        raw.replaceFirst('window.script_muti_get_var_store=', ''),
      );
      final cleaned = code_utils.fixUnquotedJsonKeys(
        code_utils.stripTrailingJsonCommas(
          code_utils.sanitizeJsonControlChars(outer),
        ),
      );
      final decoded = json.decode(cleaned) as Map<String, dynamic>;
      final msg = (decoded['data'] as Map<String, dynamic>)['msg'] as String;
      expect(msg, contains('{keep:me}'));
      expect(msg, contains(r'\d+'));
      expect(msg, contains(r'\u12'));
    });

    test('NgaDioConfigurator decodes GBK JS wrapper and UTF-8 fallback responses', () async {
      final dio = Dio();
      final gbkPayload =
          "<html><head><meta http-equiv='Content-Type' content='text/html; charset=GBK'></head>"
          '<body><script>window.script_muti_get_var_store={data:{title:"测试\\\'标题 \\d+ \\u12",},};</script></body></html>';
      final utf8Payload = '{"data":{"title":"你好UTF8帖子"}}';

      var mode = 0;
      dio.httpClientAdapter = _MemoryDioAdapter((options) async {
        if (mode == 0) {
          return ResponseBody.fromBytes(
            const GbkCodec(allowMalformed: true).encode(gbkPayload),
            200,
          );
        }
        if (mode == 1) {
          return ResponseBody.fromBytes(utf8.encode(utf8Payload), 200);
        }
        return ResponseBody.fromBytes(
          utf8.encode('<html><title>访问受限</title><body>Forbidden</body></html>'),
          200,
        );
      });
      NgaDioConfigurator(() async => null).configure(dio);

      final res0 = await dio.get<Map<String, dynamic>>('https://bbs.nga.cn/read.php?lite=js&tid=1');
      expect(res0.data?['title'], contains('测试'));
      expect(res0.data?['title'], contains(r'\d+'));

      mode = 1;
      final res1 = await dio.get<Map<String, dynamic>>('https://bbs.nga.cn/read.php?__output=8&tid=2');
      expect(res1.data?['title'], '你好UTF8帖子');

      mode = 2;
      AppLogger.instance.clear();
      await expectLater(
        () => dio.get<Map<String, dynamic>>('https://bbs.nga.cn/read.php?__output=8&tid=3'),
        throwsA(
          isA<NgaDioException>().having(
            (e) => e.toString(),
            'toString',
            allOf(contains('访问受限'), isNot(contains('DioException [unknown]: null'))),
          ),
        ),
      );
      expect(AppLogger.instance.length, greaterThanOrEqualTo(1));
      expect(
        AppLogger.instance.formatAll(),
        allOf(contains('JSON解析失败'), contains('bodyHead:')),
      );
    });
  });

  group('Bounded Diagnostic Logger & UI', () {
    test('evicts oldest entries, truncates details, and masks cookies', () {
      final logger = AppLogger.forTest(
        maxEntries: 3,
        maxDetailLength: 10,
        maxTotalChars: 500,
      );
      for (var i = 0; i < 5; i++) {
        logger.error(
          'Test',
          'msg $i ngaPassportCid=secret123&ngaPassportUid=999',
          detail: '0123456789ABCDEF',
        );
      }
      expect(logger.length, 3);
      final dump = logger.formatAll();
      expect(dump, contains('msg 4'));
      expect(dump, contains('msg 2'));
      expect(dump, isNot(contains('msg 1')));
      expect(dump, isNot(contains('secret123')));
      expect(dump, contains('ngaPassportCid=***'));
      expect(dump, contains('…[truncated'));
      logger.clear();
      expect(logger.length, 0);
    });

    testWidgets('ErrorRetryView copies diagnostics and LogsPage displays and clears them', (
      tester,
    ) async {
      String? copiedText;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          copiedText = (call.arguments as Map)['text'] as String?;
        }
        return null;
      });
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(SystemChannels.platform, null),
      );

      AppLogger.instance.clear();
      AppLogger.instance.error('Dio', 'Sample failure', detail: 'status=200');
      var retried = false;

      await tester.pumpWidget(
        MaterialApp(
          theme: AppThemeBuilder.buildLight(AppColorPreset.ngaClassic),
          home: Scaffold(
            body: ErrorRetryView(
              error: '测试错误提示',
              contextLabel: '帖子 tid=123',
              onRetry: () => retried = true,
            ),
          ),
        ),
      );

      await tester.tap(find.text('复制日志'));
      await tester.pumpAndSettle();
      expect(copiedText, contains('帖子 tid=123'));
      expect(copiedText, contains('Sample failure'));

      await tester.tap(find.text('重试'));
      expect(retried, isTrue);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppThemeBuilder.buildLight(AppColorPreset.ngaClassic),
          home: const LogsPage(),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Sample failure'), findsOneWidget);
      await tester.tap(find.byTooltip('清空日志'));
      await tester.pumpAndSettle();
      expect(find.text('Sample failure'), findsNothing);
    });
  });

  group('Update Mirror Persistence', () {
    test('DownloadMirror.fromName defaults to ghProxyEdgeOneOrg and migrates deprecated routes', () {
      expect(DownloadMirror.fromName(null), DownloadMirror.ghProxyEdgeOneOrg);
      expect(DownloadMirror.fromName('unknown'), DownloadMirror.ghProxyEdgeOneOrg);
      expect(DownloadMirror.fromName('direct'), DownloadMirror.direct);
      expect(DownloadMirror.fromName('ghFast'), DownloadMirror.ghProxyEdgeOneOrg);
      expect(DownloadMirror.fromName('ghProxy'), DownloadMirror.ghProxy);
      expect(DownloadMirror.fromName('ghProxyOrg'), DownloadMirror.ghProxyOrg);
      expect(DownloadMirror.fromName('ghProxyHk'), DownloadMirror.ghProxyHkOrg);
      expect(
        DownloadMirror.fromName('ghProxyEdgeOne'),
        DownloadMirror.ghProxyEdgeOne,
      );
      expect(DownloadMirror.fromName('wgetLa'), DownloadMirror.wgetLa);
      expect(
        DownloadMirror.fromName('ghFileGeeker'),
        DownloadMirror.ghProxyCdnOrg,
      );
    });

    testWidgets('InAppUpdateDialog defaults to ghProxy and remembers user mirror selection', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(430, 844));
      const release = AppReleaseInfo(
        tagName: 'v1.1.4',
        name: 'v1.1.4',
        body: 'Test update',
        htmlUrl: 'https://github.com/celestial520/nga-material/releases/tag/v1.1.4',
        apkDownloadUrl:
            'https://github.com/celestial520/nga-material/releases/download/v1.1.4/nga-material-v1.1.4-release.apk',
        apkSize: 1024,
      );

      final container = ProviderContainer(
        overrides: [
          settingsProvider.overrideWith(_TestAppSettingsNotifier.new),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: AppThemeBuilder.buildLight(AppColorPreset.ngaClassic),
            home: const Scaffold(
              body: InAppUpdateDialog(currentVersion: '1.1.3', release: release),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('gh-proxy 备用 (gh-proxy.com)'), findsOneWidget);

      await tester.tap(find.byType(DropdownButtonFormField<DownloadMirror>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('gh-proxy 主站 (gh-proxy.org)').last);
      await tester.pumpAndSettle();

      expect(
        container.read(settingsProvider).downloadMirror,
        DownloadMirror.ghProxyOrg,
      );

      // Reopen dialog with the same persisted state and confirm it stays ghProxyOrg.
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: AppThemeBuilder.buildLight(AppColorPreset.ngaClassic),
            home: const Scaffold(
              body: InAppUpdateDialog(currentVersion: '1.1.3', release: release),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('gh-proxy 主站 (gh-proxy.org)'), findsOneWidget);
    });
  });

  group('NGA 2/3 Truncation Recovery', () {
    test('recoverTruncatedJsonMap salvages cut strings, keys, and arrays', () {
      // 1) Cut mid-string value with trailing U+FFFD
      const cutInString =
          '{"data":{"__U":{"1":{"uid":1,"username":"A"}},"__R":{"0":{"pid":10,"authorid":1,"lou":0,"content":"话梅、葡萄等\uFFFD';
      final r1 = code_utils.recoverTruncatedJsonMap(cutInString);
      expect(r1, isNotNull);
      final d1 = TopicDetailData.fromJson(r1!['data'] as Map<String, dynamic>);
      expect(d1.isPartialTruncated, isTrue);
      expect(d1.replyList['0']?.content, contains('话梅、葡萄等'));

      // 2) Cut mid-object-key (,"recommend)
      const cutInKey =
          '{"data":{"__U":{"1":{"uid":1,"username":"A"}},"__R":{"0":{"pid":10,"authorid":1,"lou":0,"content":"ok"},"1":{"pid":11,"authorid":1,"score_2":0,"recommend';
      final r2 = code_utils.recoverTruncatedJsonMap(cutInKey);
      expect(r2, isNotNull);
      final d2 = TopicDetailData.fromJson(r2!['data'] as Map<String, dynamic>);
      expect(d2.replyList.length, 2);

      // 3) Cut in __output=11 array right after numeric field
      const cutInArray =
          '{"data":{"__U":{"1":{"uid":1,"username":"A"}},"__R":[{"pid":10,"authorid":1,"lou":0,"content":"first"},{"pid":11,"authorid":60';
      final r3 = code_utils.recoverTruncatedJsonMap(cutInArray);
      expect(r3, isNotNull);
      final d3 = TopicDetailData.fromJson(r3!['data'] as Map<String, dynamic>);
      expect(d3.replyList.length, 2);
    });

    test('TopicRepository recovers via guest fallback or partial JSON when NGA truncates 2/3', () async {
      final db = await databaseFactoryMemory.openDatabase('trunc_repo_test.db');
      addTearDown(() => db.close());

      var allowGuestSuccess = true;
      final dio = Dio(BaseOptions(baseUrl: 'https://bbs.nga.cn/'));
      dio.httpClientAdapter = _MemoryDioAdapter((options) async {
        final hasCookie = options.headers['Cookie'] != null;
        if (!hasCookie) {
          if (!allowGuestSuccess) {
            return ResponseBody.fromBytes(
              utf8.encode('{"error":{"0":"你需要登录"}}'),
              200,
            );
          }
          return ResponseBody.fromBytes(
            const GbkCodec(allowMalformed: true).encode(
              '{"data":{"__U":{"1":{"uid":1,"username":"Alice"}},"__R":{"0":{"pid":1,"authorid":1,"lou":0,"content":"完整内容"},"1":{"pid":2,"authorid":1,"lou":1,"content":"二楼"}},"__T":{"tid":47375453,"subject":"Complete"}}}',
            ),
            200,
          );
        }
        // Authenticated requests suffer NGA 2/3 truncation; __output=11 has more replies
        if (options.path.contains('__output=11')) {
          return ResponseBody.fromBytes(
            utf8.encode(
              '{"data":{"__U":{"1":{"uid":1,"username":"Alice"}},"__R":[{"pid":1,"authorid":1,"lou":0,"content":"一楼"},{"pid":2,"authorid":1,"lou":1,"content":"二楼"},{"pid":3,"authorid":1,"lou":2,"content":"三楼截断',
            ),
            200,
          );
        }
        return ResponseBody.fromBytes(
          const GbkCodec(allowMalformed: true).encode(
            '{"data":{"__U":{"1":{"uid":1,"username":"Alice"}},"__R":{"0":{"pid":1,"authorid":1,"lou":0,"content":"截断了',
          ),
          200,
        );
      });
      NgaDioConfigurator(
        () async => const CacheUser('39729454', 'abc', 'Test', true),
      ).configure(dio);

      final repo = TopicRepository(db, dio);

      // Case A: public thread succeeds completely via guestNoCookie
      final full = await repo.getTopicDetail(47375453, 1);
      expect(full.isPartialTruncated, isFalse);
      expect(full.replyList.length, 2);
      expect(full.topic.subject, 'Complete');

      // Case B: login-only thread falls back to partial JSON recovery using longest candidate
      allowGuestSuccess = false;
      final partial = await repo.getTopicDetail(48093704, 1);
      expect(partial.isPartialTruncated, isTrue);
      expect(partial.replyList.length, 3);
    });
  });

  group('Simplified Chinese Dates, Infinite Scroll, Board Reorder & HTML Fallback', () {
    test('formatPostDate outputs clean Simplified Chinese without spaces', () {
      final now = DateTime.now();
      expect(
        code_utils.formatPostDate(now.subtract(const Duration(seconds: 20)).millisecondsSinceEpoch),
        '刚刚',
      );
      expect(
        code_utils.formatPostDate(now.subtract(const Duration(minutes: 15)).millisecondsSinceEpoch),
        '15分钟前',
      );
      final twoHours = code_utils.formatPostDate(
        now.subtract(const Duration(hours: 2)).millisecondsSinceEpoch,
      );
      expect(twoHours, '2小时前');
      expect(twoHours, isNot(contains('約')));
      expect(twoHours, isNot(contains('時')));
      expect(
        code_utils.formatPostDate(now.subtract(const Duration(days: 1)).millisecondsSinceEpoch),
        '1天前',
      );
    });

    test('NgaHtmlTopicParser parses NGA desktop HTML and TopicRepository prefers desktopHtml over partial cut', () async {
      const sampleHtml = '''
<html><head><title>测试帖子</title></head><body>
<script>
var __CURRENT_FID=parseInt('-7');
var __CURRENT_TID=parseInt('48099999');
var __PAGE = {0:'/read.php?tid=48099999',1:3,2:1,3:20};
commonui.userInfo.setAll({"100":{"uid":100,"username":"Tester","regdate":1600000000,"postnum":50}});
</script>
<a class='nav_link'>网事杂谈</a>
<a class='nav_link'>HTML测试主题</a>
<h3 id='postsubject0'>HTML测试主题</h3>
<p id='postcontent0' class='postcontent ubbcode'>一楼正文[b]加粗[/b]</p>
<script>
commonui.postArg.proc(0,\$('postcontainer0'),\$('postsubject0'),\$('postcontent0'),null,null,null,null,null,null,0,0,null,'100',1797086600,'5,1,0','10','','','0 /','',null,0);
</script>
<span id='postcontent1' class='postcontent ubbcode'>二楼完整回复</span>
<script>
commonui.postArg.proc(1,\$('postcontainer1'),\$('postsubject1'),\$('postcontent1'),null,null,null,null,null,null,9001,0,null,'100',1797086700,'2,0,0','10','','','0 /','',null,0);
</script>
</body></html>
''';
      final parsed = NgaHtmlTopicParser.parseTopicHtml(sampleHtml, tid: 48099999, page: 1);
      expect(parsed, isNotNull);
      expect(parsed!.maxPage, 3);
      expect(parsed.topic.subject, 'HTML测试主题');
      expect(parsed.topic.parent?.name, '网事杂谈');
      expect(parsed.replyList.length, 2);
      expect(parsed.replyList['1']?.pid, 9001);

      final db = await databaseFactoryMemory.openDatabase('html_fallback_test.db');
      addTearDown(() => db.close());
      final dio = Dio(BaseOptions(baseUrl: 'https://bbs.nga.cn/'));
      dio.httpClientAdapter = _MemoryDioAdapter((options) async {
        if (!options.path.contains('__output=') && !options.path.contains('lite=js')) {
          return ResponseBody.fromBytes(
            const GbkCodec(allowMalformed: true).encode(sampleHtml),
            200,
          );
        }
        if (options.headers['Cookie'] == null) {
          return ResponseBody.fromBytes(utf8.encode('{"error":{"0":"你需要登录"}}'), 200);
        }
        return ResponseBody.fromBytes(
          utf8.encode('{"data":{"__U":{"1":{"uid":1,"username":"A"}},"__R":{"0":{"pid":1,"lou":0,"content":"truncated'),
          200,
        );
      });
      NgaDioConfigurator(() async => const CacheUser('39729454', 'abc', 'Test', true)).configure(dio);

      final repo = TopicRepository(db, dio);
      final data = await repo.getTopicDetail(48099999, 1);
      expect(data.isPartialTruncated, isFalse);
      expect(data.replyList.length, 2);
      expect(data.maxPage, 3);
    });

    testWidgets('TopicDetailPage continuously loads next page when scrolling near bottom', (
      tester,
    ) async {
      final db = await databaseFactoryMemory.openDatabase('infinite_scroll_test.db');
      addTearDown(() => db.close());

      await tester.binding.setSurfaceSize(const Size(390, 844));
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            settingsProvider.overrideWith(_TestAppSettingsNotifier.new),
            topicRepositoryProvider.overrideWithValue(
              _MultiFloorTopicRepository(db),
            ),
            historyTopicIdsProvider.overrideWith((ref) async => <int>{}),
          ],
          child: MaterialApp(
            theme: AppThemeBuilder.buildLight(AppColorPreset.ngaClassic),
            home: const TopicDetailPage(tid: 456, subject: 'Infinite Scroll Test'),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('1 / 2'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('#30'),
        500,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();

      expect(find.text('2 / 2'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('— 已加载全部 2 页 —'),
        500,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      expect(find.text('— 已加载全部 2 页 —'), findsOneWidget);
    });

    test('ForumRepository persists custom favourite board ordering', () async {
      final db = await databaseFactoryMemory.openDatabase('forums_reorder_test.db');
      addTearDown(() => db.close());

      final dio = Dio(BaseOptions(baseUrl: 'https://bbs.nga.cn/'));
      final repo = ForumRepository(db, dio, () async => null);
      const b1 = Forum(7, '议事厅');
      const b2 = Forum(436, '消费电子');
      await repo.saveFavouriteOrder([b1, b2]);
      expect((await repo.getFavouriteList()).map((e) => e.fid).toList(), [7, 436]);

      await repo.saveFavouriteOrder([b2, b1]);
      expect((await repo.getFavouriteList()).map((e) => e.fid).toList(), [436, 7]);
    });

    testWidgets('ForumsPage enters reorder edit mode on long press and saves custom order', (
      tester,
    ) async {
      const b1 = Forum(7, '议事厅');
      const b2 = Forum(436, '消费电子');
      final notifier = _TestFavouriteForumsNotifier([b1, b2]);

      await tester.binding.setSurfaceSize(const Size(390, 844));
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            favouriteForumsProvider.overrideWith(() => notifier),
            forumCategoriesProvider.overrideWith((ref) async => const []),
            accountProvider.overrideWith(_EmptyAccountNotifier.new),
          ],
          child: MaterialApp(
            theme: AppThemeBuilder.buildLight(AppColorPreset.ngaClassic),
            home: const ForumsPage(enableNetworkIcons: false),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('议事厅'), findsOneWidget);
      expect(find.text('消费电子'), findsOneWidget);

      await tester.longPress(find.text('议事厅'));
      await tester.pumpAndSettle();

      expect(find.text('完成'), findsOneWidget);
      expect(find.text('按住版块拖动排序 · 可上下滑动 · 点 × 移除'), findsOneWidget);

      await tester.tap(find.text('完成'));
      await tester.pumpAndSettle();
      expect(find.text('完成'), findsNothing);
    });

    testWidgets(
      'dragging a card in edit mode swaps neighbours by identity and keeps order',
      (tester) async {
        const b1 = Forum(7, '议事厅');
        const b2 = Forum(436, '消费电子');
        const b3 = Forum(8, '网事杂谈');
        final notifier = _TestFavouriteForumsNotifier([b1, b2, b3]);

        await tester.binding.setSurfaceSize(const Size(390, 844));
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              favouriteForumsProvider.overrideWith(() => notifier),
              forumCategoriesProvider.overrideWith((ref) async => const []),
              accountProvider.overrideWith(_EmptyAccountNotifier.new),
            ],
            child: MaterialApp(
              theme: AppThemeBuilder.buildLight(AppColorPreset.ngaClassic),
              home: const ForumsPage(enableNetworkIcons: false),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.longPress(find.text('议事厅'));
        await tester.pumpAndSettle();

        const k1 = ValueKey('fav-drag-0:7');
        const k2 = ValueKey('fav-drag-0:436');
        expect(find.byKey(k1), findsOneWidget);
        expect(find.byKey(k2), findsOneWidget);
        expect(
          tester.getCenter(find.byKey(k1)).dx,
          lessThan(tester.getCenter(find.byKey(k2)).dx),
        );

        // 把第一格拖到第二格：目标格实时让位，被拖项落到第二格
        final target = tester.getCenter(find.byKey(k2));
        final gesture = await tester.startGesture(
          tester.getCenter(find.byKey(k1)),
        );
        await tester.pump(const Duration(milliseconds: 200));
        await gesture.moveBy(const Offset(24, 0));
        await tester.pump(const Duration(milliseconds: 40));
        await gesture.moveTo(target);
        await tester.pump(const Duration(milliseconds: 200));
        await gesture.up();
        await tester.pumpAndSettle();

        expect(
          tester.getCenter(find.byKey(k2)).dx,
          lessThan(tester.getCenter(find.byKey(k1)).dx),
          reason: '消费电子应让位到左格，议事厅落到右格',
        );
        expect(find.byKey(k1), findsOneWidget, reason: '重排后不能丢项');

        await tester.tap(find.text('完成'));
        await tester.pumpAndSettle();
        expect(find.text('完成'), findsNothing);
        expect(
          tester.getCenter(find.text('消费电子')).dx,
          lessThan(tester.getCenter(find.text('议事厅')).dx),
          reason: '松手保存后顺序应保持',
        );
      },
    );

    test('AppIconStyle defaults to iconN02 and parses icon03/icon67/icon69 safely', () {
      expect(AppIconStyle.fromId(null), AppIconStyle.iconN02);
      expect(AppIconStyle.fromId('unknown'), AppIconStyle.iconN02);
      expect(AppIconStyle.fromId('icon_n02'), AppIconStyle.iconN02);
      expect(AppIconStyle.fromId('icon_03'), AppIconStyle.icon03);
      expect(AppIconStyle.fromId('icon_67'), AppIconStyle.icon67);
      expect(AppIconStyle.fromId('icon_69'), AppIconStyle.icon69);
      expect(AppIconStyle.values.length, 4);
      expect(AppIconStyle.iconN02.isDefault, isTrue);
      expect(AppIconStyle.icon03.isDefault, isFalse);
      expect(AppIconStyle.icon67.isDefault, isFalse);
      expect(AppIconStyle.icon69.isDefault, isFalse);
    });

    testWidgets('SettingsPage shows N02/03/67/69 icons and switches native launcher alias via MethodChannel', (
      tester,
    ) async {
      final calls = <MethodCall>[];
      const channel = MethodChannel('com.nga.material/app_icon');
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        channel,
        (call) async {
          calls.add(call);
          return true;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null),
      );

      final container = ProviderContainer(
        overrides: [
          settingsProvider.overrideWith(_TestAppSettingsNotifier.new),
        ],
      );
      addTearDown(container.dispose);

      await tester.binding.setSurfaceSize(const Size(390, 844));
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: AppThemeBuilder.buildLight(AppColorPreset.ngaClassic),
            home: const SettingsPage(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('桌面图标样式'), findsOneWidget);
      expect(find.text('N02 极简气泡红N'), findsOneWidget);
      expect(find.text('03 极简红蓝掌机'), findsOneWidget);
      expect(find.text('67 游戏卡带与掌机'), findsOneWidget);
      expect(find.text('69 微缩3D游戏桌面'), findsOneWidget);
      expect(container.read(settingsProvider).appIconStyle, AppIconStyle.iconN02);

      await tester.ensureVisible(find.byKey(const ValueKey('app_icon_option_icon_69')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('app_icon_option_icon_69')));
      await tester.pumpAndSettle();

      expect(calls.length, 1);
      expect(calls.first.method, 'setAppIcon');
      expect(calls.first.arguments, {'iconId': 'icon_69'});
      expect(container.read(settingsProvider).appIconStyle, AppIconStyle.icon69);
      expect(find.text('已切换为「69 微缩3D游戏桌面」，桌面图标约数秒内刷新'), findsOneWidget);

      await Scrollable.ensureVisible(
        tester.element(find.byKey(const ValueKey('app_icon_option_icon_n02'))),
        alignment: 0.5,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('app_icon_option_icon_n02')));
      await tester.pumpAndSettle();

      expect(calls.length, 2);
      expect(calls.last.method, 'setAppIcon');
      expect(calls.last.arguments, {'iconId': 'icon_n02'});
      expect(container.read(settingsProvider).appIconStyle, AppIconStyle.iconN02);
    });
  });

  group('NGA Official App Signed Channel (v1.1.9)', () {
    test('NgaAppSigner md5Hex matches RFC 1321 and makeSign follows NGA formula', () {
      expect(NgaAppSigner.md5Hex('abc'), '900150983cd24fb0d6963f7d28e17f72');
      expect(NgaAppSigner.md5Hex(''), 'd41d8cd98f00b204e9800998ecf8427e');
      expect(NgaAppSigner.md5Hex('中文测试'), '089b4943ea034acfa445d050c7913e55');

      const appId = '1010';
      const secret = '392e916a6d1d8b7523e2701470000c30bc2165a1';
      const ts = '1700000000000';
      expect(
        NgaAppSigner.makeSign(
          accessUid: '39729454',
          accessToken: 'cid',
          ts: ts,
        ),
        NgaAppSigner.md5Hex('$appId' '39729454' 'cid' '' '$ts' '$secret'),
      );
      expect(
        NgaAppSigner.makeSign(accessUid: '1', ts: ts, secret: 'abc'),
        NgaAppSigner.md5Hex('${appId}1${ts}abc'),
      );
    });

    test('NgaAppSigner buildSignedFields defaults to 10-digit second timestamp', () {
      final fields = NgaAppSigner.buildSignedFields(params: const {});
      final value = fields['t'] ?? '';
      // NGA 协议要求 10 位 Unix 秒级时间戳，13 位毫秒会被服务端判为非法时间。
      expect(
        RegExp(r'^\d{10}$').hasMatch(value),
        isTrue,
        reason: '期望 10 位秒级时间戳，实际为 $value',
      );
      expect(fields['sign'], isNotEmpty);
      expect(fields['app_id'], '1010');
      expect(fields['__output'], '17');

      final explicit = NgaAppSigner.buildSignedFields(
        params: const {'tid': '1'},
        ts: '1700000000',
      );
      expect(explicit['t'], '1700000000');
      expect(explicit['tid'], '1');
    });

    test(
      'NgaHtmlTopicParser maps recommend/score/score2, attachments, comments and hot replies',
      () {
        const html = '''
<html><body>
<script>var __CURRENT_FID=parseInt('-7');var __CURRENT_TID=parseInt('48099999');</script>
<span id='postcontent0' class='postcontent ubbcode'>楼主正文</span>
<script>commonui.postArg.proc(0,\$('postcontainer0'),\$('postsubject0'),\$('postcontent0'),null,null,null,null,null,null,0,0,null,'100',1797086600,'8,3,1','10','','','0 /','',null,0);</script>
<span id='postcontent1' class='postcontent ubbcode'>一楼正文</span>
<script>commonui.postArg.proc(1,\$('postcontainer1'),\$('postsubject1'),\$('postcontent1'),null,null,null,null,null,null,9001,0,null,'100',1797086700,'2,0,0','10','','','0 /','',null,0);</script>
<script>ubbcode.attach.load('postattach1','attachment1','postcontent1',[{url:'mon_202612/14/a.jpg',name:'a.jpg',type:'img',size:'12345',dscp:'说明'}]);</script>
<div id='comment_for_9001'>
<span id='commentposterinfo_555'>A</span><span id='postcomment_555' class='comment'>贴条内容 &amp; 符号</span>
<span id='commentInfo_555'><span title='reply time'>2026-01-01 12:00</span></span>
</div>
<div id='postsign1'></div>
<script>commonui.postArg.proc('_555',null,null,null,null,null,null,null,null,null,555,0,null,'200',1797086800,'4,2,0','10','','','0 /','',null,0);</script>
<span id='commentposterinfo__777'>热评</span><span id='postcomment_777'>热评内容</span>
</body></html>
''';
        final parsed = NgaHtmlTopicParser.parseTopicHtml(html, tid: 48099999, page: 1);
        expect(parsed, isNotNull);
        expect(parsed!.replyList.length, 2);
        // 旧版把 args[15] 的首位当成 score，导致推荐值与赞数错位。
        expect(parsed.replyList['0']!.recommend, 8);
        expect(parsed.replyList['0']!.score, 3);
        expect(parsed.replyList['0']!.score2, 1);
        expect(parsed.replyList['1']!.recommend, 2);
        expect(parsed.replyList['1']!.score, 0);

        final attachments = parsed.replyList['1']!.attachmentList;
        expect(attachments.length, 1);
        expect(attachments.first.attachUrl, 'mon_202612/14/a.jpg');
        expect(attachments.first.name, 'a.jpg');
        expect(attachments.first.type, 'img');
        expect(attachments.first.ext, 'jpg');
        expect(attachments.first.size, 12345);
        expect(attachments.first.dscp, '说明');

        final comments = parsed.replyList['1']!.commentList;
        expect(comments.length, 1);
        expect(comments.first.content, '贴条内容 & 符号');
        expect(comments.first.pid, 555);
        expect(comments.first.tid, 48099999);
        expect(comments.first.fid, -7);
        expect(comments.first.authorId, 200);
        expect(comments.first.recommend, 4);
        expect(comments.first.score, 2);
        expect(comments.first.score2, 0);
        expect(comments.first.postDate, '2026-01-01 12:00');

        expect(parsed.hotReplies, [777]);
      },
    );

    test('NgaHtmlTopicParser parses NGA JS attach literal and standard JSON', () {
      const jsLiteralHtml = '''
<html><body>
<span id='postcontent0' class='postcontent ubbcode'>正文</span>
<script>commonui.postArg.proc(0,\$('postcontainer0'),\$('postsubject0'),\$('postcontent0'),null,null,null,null,null,null,0,0,null,'100',1797086600,'0,0,0','10','','','0 /','',null,0);</script>
<script>ubbcode.attach.load('postattach0','attachment0','postcontent0',[{url:'mon_202612/14/a.jpg',name:'a.jpg',type:'img',size:'12345',dscp:'说明'}]);</script>
</body></html>
''';
      final fromJs = NgaHtmlTopicParser.parseTopicHtml(jsLiteralHtml, tid: 1, page: 1);
      expect(fromJs, isNotNull);
      final jsAttachments = fromJs!.replyList['0']!.attachmentList;
      expect(jsAttachments.length, 1);
      expect(jsAttachments.first.attachUrl, 'mon_202612/14/a.jpg');
      expect(jsAttachments.first.name, 'a.jpg');
      expect(jsAttachments.first.ext, 'jpg');
      expect(jsAttachments.first.size, 12345);
      expect(jsAttachments.first.dscp, '说明');

      const jsonHtml = '''
<html><body>
<span id='postcontent0' class='postcontent ubbcode'>正文</span>
<script>commonui.postArg.proc(0,\$('postcontainer0'),\$('postsubject0'),\$('postcontent0'),null,null,null,null,null,null,0,0,null,'100',1797086600,'0,0,0','10','','','0 /','',null,0);</script>
<script>ubbcode.attach.load('postattach0','attachment0','postcontent0',[{"url":"https://img.nga.cn/attachments/mon_202601/01/a.png","name":"a.png","type":"img","size":"2048","dscp":"图片"}]);</script>
</body></html>
''';
      final fromJson = NgaHtmlTopicParser.parseTopicHtml(jsonHtml, tid: 1, page: 1);
      expect(fromJson, isNotNull);
      final jsonAttachments = fromJson!.replyList['0']!.attachmentList;
      expect(jsonAttachments.length, 1);
      expect(jsonAttachments.first.name, 'a.png');
      expect(jsonAttachments.first.ext, 'png');
      expect(jsonAttachments.first.size, 2048);
      expect(jsonAttachments.first.dscp, '图片');
    });

    test('TopicRepository prefers appSignedHtml and succeeds on first request', () async {
      final db = await databaseFactoryMemory.openDatabase('app_signed_ok.db');
      addTearDown(() => db.close());

      var requests = 0;
      RequestOptions? captured;
      final dio = Dio(BaseOptions(baseUrl: 'https://bbs.nga.cn/'));
      dio.httpClientAdapter = _MemoryDioAdapter((options) async {
        requests++;
        captured = options;
        return ResponseBody.fromBytes(
          utf8.encode(
            json.encode({
              'error_code': 0,
              'template': 'read',
              'html': _appSignedHtmlSample,
            }),
          ),
          200,
        );
      });
      NgaDioConfigurator(
        () async => const CacheUser('39729454', 'cid123', 'T', true),
      ).configure(dio);

      final repo = TopicRepository(
        db,
        dio,
        () async => const CacheUser('39729454', 'cid123', 'T', true),
      );
      final data = await repo.getTopicDetail(48099999, 1);

      expect(requests, 1);
      expect(captured!.method, 'POST');
      expect(captured!.uri.toString(), 'https://ngabbs.com/read.php');
      expect(captured!.headers['X-NGA-CHANNEL'], 'official');
      expect(captured!.data.toString(), contains('app_id=1010'));
      expect(captured!.data.toString(), contains('sign='));
      expect(captured!.data.toString(), contains('__output=17'));
      expect(data.replyList.length, 2);
      expect(data.topic.tid, 48099999);
    });

    test('TopicRepository rethrows std_error without falling back', () async {
      final db = await databaseFactoryMemory.openDatabase('app_signed_err.db');
      addTearDown(() => db.close());

      var requests = 0;
      final dio = Dio(BaseOptions(baseUrl: 'https://bbs.nga.cn/'));
      dio.httpClientAdapter = _MemoryDioAdapter((options) async {
        requests++;
        return ResponseBody.fromBytes(
          utf8.encode(
            json.encode({
              'error_code': 0,
              'template': 'std_error',
              'html':
                  '<html><body><!--msginfostart-->帖子已被删除<!--msginfoend--></body></html>',
            }),
          ),
          200,
        );
      });
      NgaDioConfigurator(() async => const CacheUser('1', 'c', 'T', true))
          .configure(dio);

      final repo = TopicRepository(db, dio);
      await expectLater(
        repo.getTopicDetail(48099999, 1),
        throwsA(
          isA<NgaDioException>().having(
            (e) => e.error?.toString() ?? '',
            'error',
            contains('帖子已被删除'),
          ),
        ),
      );
      expect(requests, 1);
    });

    test('TopicRepository reports deleted floor for pid lookup without fallback', () async {
      final db = await databaseFactoryMemory.openDatabase('app_signed_pid.db');
      addTearDown(() => db.close());

      var requests = 0;
      final dio = Dio(BaseOptions(baseUrl: 'https://bbs.nga.cn/'));
      dio.httpClientAdapter = _MemoryDioAdapter((options) async {
        requests++;
        return ResponseBody.fromBytes(
          utf8.encode(
            json.encode({
              'error_code': 0,
              'template': 'read',
              'html': '<html><body>没有可用楼层</body></html>',
            }),
          ),
          200,
        );
      });
      NgaDioConfigurator(() async => const CacheUser('1', 'c', 'T', true))
          .configure(dio);

      final repo = TopicRepository(db, dio);
      await expectLater(
        repo.getTopicByPid(123456),
        throwsA(
          isA<NgaDioException>().having(
            (e) => e.error?.toString() ?? '',
            'error',
            contains('目标楼层已删除或不可见'),
          ),
        ),
      );
      expect(requests, 1);
    });
  });

  group('NGA render cache & share card export (v1.1.11)', () {
    test('NgaHtmlCache caches hits and builds deterministic distinct keys', () {
      final cache = NgaHtmlCache(capacity: 3);
      var builds = 0;
      String create() {
        builds++;
        return '<p>html-$builds</p>';
      }

      const baseUrl = 'https://bbs.nga.cn/';
      final key = NgaHtmlCache.buildKey(
        isComment: false,
        baseUrl: baseUrl,
        authorId: 1,
        tid: 2,
        pid: 3,
        postDateTimestamp: 4,
        quoteBodyByPid: {10: 'aaa', 11: 'bb'},
        content: '正文',
      );
      expect(cache.fetch(key, create), '<p>html-1</p>');
      expect(cache.fetch(key, create), '<p>html-1</p>');
      expect(builds, 1, reason: '第二次命中缓存，不应再次解析');
      expect(cache.length, 1);

      final otherQuote = NgaHtmlCache.buildKey(
        isComment: false,
        baseUrl: baseUrl,
        authorId: 1,
        tid: 2,
        pid: 3,
        postDateTimestamp: 4,
        quoteBodyByPid: {10: 'aaa', 11: 'bbbb'},
        content: '正文',
      );
      expect(otherQuote, isNot(key), reason: '引用块变化必须换 key，否则串内容');

      final reordered = NgaHtmlCache.buildKey(
        isComment: false,
        baseUrl: baseUrl,
        authorId: 1,
        tid: 2,
        pid: 3,
        postDateTimestamp: 4,
        quoteBodyByPid: {11: 'bb', 10: 'aaa'},
        content: '正文',
      );
      expect(reordered, key, reason: 'Map 插入顺序不应影响缓存键');

      final commentKey = NgaHtmlCache.buildKey(
        isComment: true,
        baseUrl: baseUrl,
        authorId: 1,
        tid: 2,
        pid: 3,
        postDateTimestamp: 4,
        content: '正文',
      );
      expect(commentKey, isNot(key), reason: '贴条与楼层不共用缓存');

      expect(NgaHtmlCache.quoteKey(null), '');
      expect(NgaHtmlCache.quoteKey(const {}), '');
      expect(NgaHtmlCache.quoteKey({5: 'abcdef'}), '5:6');
    });

    test('NgaHtmlCache evicts the least recently used entry', () {
      final cache = NgaHtmlCache(capacity: 2);
      cache.put('a', 'A');
      cache.put('b', 'B');
      expect(cache.get('a'), 'A');
      cache.put('c', 'C');
      expect(cache.length, 2);
      expect(cache.get('a'), 'A');
      expect(cache.get('b'), isNull, reason: 'b 是最久未使用项，应被淘汰');
      expect(cache.get('c'), 'C');

      expect(cache.put('a', 'A2'), 'A2');
      expect(cache.get('a'), 'A2');
      expect(cache.length, 2);

      cache.clear();
      expect(cache.length, 0);
    });

    test('shareCardPixelRatio keeps 3x on short cards and clamps long ones', () {
      expect(shareCardPixelRatio(1200), 3.0);
      expect(shareCardPixelRatio(2400), 3.0);
      expect(shareCardPixelRatio(2401), 2.0);
      expect(shareCardPixelRatio(4500), 2.0);
      expect(shareCardPixelRatio(4501), closeTo(8000 / 4501, 1e-9));
      expect(shareCardPixelRatio(6000), closeTo(8000 / 6000, 1e-9));
      // 超长图不允许低于 1.0，否则文字会糊到不可读
      expect(shareCardPixelRatio(20000), 1.0);
    });
  });

  group('v1.1.13 comments, blocked topics & offline store', () {
    test('formatCommentDate renders YYYY年M月D日 without zero padding', () {
      final ts = DateTime(2025, 3, 8, 9, 30).millisecondsSinceEpoch ~/ 1000;
      expect(code_utils.formatCommentDate(ts), '2025年3月8日');
      expect(code_utils.formatCommentDate(null, '2025-12-01 10:00'), '2025年12月1日');
      expect(code_utils.formatCommentDate(null, '25-07-04 08:00'), '2025年7月4日');
      expect(code_utils.formatCommentDate(null, '2026/2/9'), '2026年2月9日');
      expect(code_utils.formatCommentDate(null, null), '');
      expect(code_utils.formatCommentDate(0, ''), '');
    });

    test('parseComment strips leading blank lines, br and nbsp', () {
      expect(
        NgaContentParser.stripLeadingBlank('\n\n <br/> &nbsp;  你好'),
        '你好',
      );
      expect(
        NgaContentParser.stripLeadingBlank('<BR>\r\n&nbsp;<br />正文'),
        '正文',
      );
      expect(NgaContentParser.stripLeadingBlank('  正文  '), '正文  ');

      final html = NgaContentParser.parseComment('\n\n<br/>贴条正文');
      expect(html.contains('贴条正文'), isTrue);
      expect(html.trimLeft().startsWith('<br'), isFalse);
    });

    test('BlockedTopicRule expiry and JSON round trip', () {
      final now = DateTime(2025, 1, 1, 12).millisecondsSinceEpoch;
      final rule = BlockedTopicRule(
        tid: 42,
        subject: '某个主题',
        mode: BlockedTopicMode.hide,
        expireAtMs: now + 1000,
        createdAtMs: now,
      );
      expect(rule.isActiveAt(now), isTrue);
      expect(rule.isActiveAt(now + 999), isTrue);
      // 到期时刻即失效
      expect(rule.isActiveAt(now + 1000), isFalse);

      final decoded = BlockedTopicRule.fromJson(
        json.decode(json.encode(rule.toJson())) as Map,
      );
      expect(decoded.tid, 42);
      expect(decoded.subject, '某个主题');
      expect(decoded.mode, BlockedTopicMode.hide);
      expect(decoded.expireAtMs, now + 1000);

      final permanent = BlockedTopicRule(
        tid: 43,
        subject: '永久屏蔽',
        mode: BlockedTopicMode.collapse,
        createdAtMs: now,
      );
      expect(permanent.isPermanent, isTrue);
      expect(permanent.isActiveAt(now + 86400000 * 365), isTrue);

      final kept = decodeBlockedTopicRules(
        json.encode([rule.toJson(), permanent.toJson()]),
        nowMs: now + 5000,
      );
      expect(kept.length, 1);
      expect(kept.first.tid, 43);
    });

    test('formatBlockExpiryHint shows today or absolute date', () {
      final now = DateTime(2025, 1, 1, 10);
      expect(formatBlockExpiryHint(null), contains('永久'));
      expect(
        formatBlockExpiryHint(
          DateTime(2025, 1, 1, 18, 5).millisecondsSinceEpoch,
          now: now,
        ),
        '今天 18:05 自动解除',
      );
      expect(
        formatBlockExpiryHint(
          DateTime(2025, 1, 3, 9, 0).millisecondsSinceEpoch,
          now: now,
        ),
        '2025-01-03 09:00 自动解除',
      );
    });

    test('TopicDetailData survives offline serialization round trip', () {
      final source = TopicDetailData.fromJson({
        '__T': {'tid': 456, 'fid': 7, 'subject': '离线帖子', 'authorid': 1},
        '__U': {
          '1': {'uid': 1, 'username': 'Alice', 'regdate': 1600000000},
        },
        '__R': {
          '0': {
            'pid': 100,
            'tid': 456,
            'authorid': 1,
            'lou': 0,
            'content': '主楼正文',
            'postdatetimestamp': 1797086600,
            'comment': [
              {
                'pid': 555,
                'authorid': 1,
                'content': '贴条内容',
                'postdatetimestamp': 1797086700,
              },
            ],
          },
          '1': {
            'pid': 101,
            'tid': 456,
            'authorid': 1,
            'lou': 1,
            'content': '一楼正文',
            'score': 3,
            'score_2': 1,
          },
        },
        '__ROWS': 40,
        '__R__ROWS_PAGE': 20,
      });

      final restored = TopicDetailData.fromJson(source.toJson());
      expect(restored.topic.tid, 456);
      expect(restored.topic.subject, '离线帖子');
      expect(restored.userList['1']?.username, 'Alice');
      expect(restored.replyList.keys.toSet(), source.replyList.keys.toSet());
      expect(restored.replyList['0']?.content, '主楼正文');
      expect(restored.replyList['0']?.commentList.length, 1);
      expect(restored.replyList['0']?.commentList.first.content, '贴条内容');
      expect(restored.replyList['1']?.score, 3);
      expect(restored.replyList['1']?.score2, 1);
      expect(restored.rows, 40);
      expect(restored.replyPageRows, 20);
      expect(restored.maxPage, 2);
    });

    test('SavedTopicStore persists, lists and deletes offline topics', () async {
      final db = await databaseFactoryMemory.openDatabase('saved_topics_test.db');
      addTearDown(() => db.close());
      final store = SavedTopicStore(db);

      final page = TopicDetailData.fromJson({
        '__T': {'tid': 900, 'fid': 7, 'subject': '离线主题'},
        '__U': {'1': {'uid': 1, 'username': 'Bob'}},
        '__R': {
          '0': {'pid': 1, 'tid': 900, 'authorid': 1, 'lou': 0, 'content': '离线'},
        },
        '__ROWS': 1,
      }).toJson();

      await store.save(
        SavedTopicRecord(
          tid: 900,
          fid: 7,
          subject: '离线主题',
          author: 'Bob',
          savedAtMs: 1700000000000,
          totalPages: 3,
          capped: true,
          pages: [page],
        ),
      );

      expect(await store.exists(900), isTrue);
      final loaded = await store.get(900);
      expect(loaded, isNotNull);
      expect(loaded!.subject, '离线主题');
      expect(loaded.savedPages, 1);
      expect(loaded.totalPages, 3);
      expect(loaded.capped, isTrue);
      expect(loaded.toDetailPages().single.replyList['0']?.content, '离线');

      final all = await store.list();
      expect(all.length, 1);
      expect(all.first.tid, 900);

      await store.delete(900);
      expect(await store.exists(900), isFalse);
      expect((await store.list()).isEmpty, isTrue);
    });
  });
}

const _appSignedHtmlSample = '''
<html><head><title>App通道</title></head><body>
<span id='postcontent0' class='postcontent ubbcode'>App一楼</span>
<script>commonui.postArg.proc(0,\$('postcontainer0'),\$('postsubject0'),\$('postcontent0'),null,null,null,null,null,null,0,0,null,'100',1797086600,'1,0,0','10','','','0 /','',null,0);</script>
<span id='postcontent1' class='postcontent ubbcode'>App二楼</span>
<script>commonui.postArg.proc(1,\$('postcontainer1'),\$('postsubject1'),\$('postcontent1'),null,null,null,null,null,null,9001,0,null,'100',1797086700,'0,0,0','10','','','0 /','',null,0);</script>
</body></html>
''';

class _EmptyAccountNotifier extends AccountNotifier {
  @override
  Future<AccountState> build() async => const AccountState();
}

class _TestFavouriteForumsNotifier extends FavouriteForumsNotifier {
  _TestFavouriteForumsNotifier(this._items);

  List<Forum> _items;

  @override
  Future<List<Forum>> build() async => _items;

  @override
  Future<void> reorder(List<Forum> ordered) async {
    _items = List<Forum>.unmodifiable(ordered);
    state = AsyncValue.data(_items);
  }
}

class _TestAppSettingsNotifier extends AppSettingsNotifier {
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
        downloadMirror: DownloadMirror.ghProxy,
      );

  @override
  Future<void> setDownloadMirror(DownloadMirror mirror) async {
    state = state.copyWith(downloadMirror: mirror);
  }

  @override
  Future<bool> setAppIconStyle(AppIconStyle style) async {
    final ok = await AppIconService.setAppIcon(style);
    if (!ok) return false;
    state = state.copyWith(appIconStyle: style);
    return true;
  }
}

class _FakeTopicRepository extends TopicRepository {
  _FakeTopicRepository(Database db) : super(db, Dio());

  Map<String, dynamic> _baseUsers() => {
        '1': {'uid': 1, 'username': 'Alice', 'regdate': 1600000000, 'postnum': 42},
      };

  @override
  Future<TopicDetailData> getTopicDetail(
    int tid,
    int page, {
    int? authorId,
    bool forceRefresh = false,
  }) async {
    if (page == 2) {
      return TopicDetailData.fromJson({
        '__T': {
          'tid': tid,
          'fid': 7,
          'subject': 'Test Jump Thread',
          'authorid': 1,
        },
        '__U': _baseUsers(),
        '__R': [
          {
            'pid': 200,
            'tid': tid,
            'authorid': 1,
            'lou': 20,
            'content':
                '[quote][pid=100,$tid,1]Reply[/pid] [b]Post by [uid=1]Alice[/uid] (2026-01-01):[/b]\nQuote OP[/quote]Page 2 reply',
          },
        ],
        '__ROWS': 40,
        '__R__ROWS_PAGE': 20,
      });
    }
    return TopicDetailData.fromJson({
      '__T': {
        'tid': tid,
        'fid': 7,
        'subject': 'Test Jump Thread',
        'authorid': 1,
      },
      '__U': _baseUsers(),
      '__R': [
        {
          'pid': 100,
          'tid': tid,
          'authorid': 1,
          'lou': 0,
          'content': 'Original Post Body',
        },
      ],
      '__ROWS': 40,
      '__R__ROWS_PAGE': 20,
    });
  }

  @override
  Future<TopicDetailData> getTopicByPid(int pid) async {
    return TopicDetailData.fromJson({
      '__T': {
        'tid': 123,
        'fid': 7,
        'subject': 'Test Jump Thread',
        'authorid': 1,
      },
      '__U': _baseUsers(),
      '__R': [
        {
          'pid': 100,
          'tid': 123,
          'authorid': 1,
          'lou': 0,
          'content': 'Original Post Body',
        },
      ],
      '__ROWS': 1,
      '__R__ROWS_PAGE': 20,
    });
  }
}

class _MultiFloorTopicRepository extends TopicRepository {
  _MultiFloorTopicRepository(Database db) : super(db, Dio());

  Map<String, dynamic> _baseUsers() => {
        '1': {'uid': 1, 'username': 'Alice', 'regdate': 1600000000, 'postnum': 42},
      };

  @override
  Future<TopicDetailData> getTopicDetail(
    int tid,
    int page, {
    int? authorId,
    bool forceRefresh = false,
  }) async {
    final replies = <Map<String, dynamic>>[
      for (var i = 0; i < 20; i++)
        {
          'pid': (page == 1 ? 100 : 200) + i,
          'tid': tid,
          'authorid': 1,
          'lou': (page - 1) * 20 + i,
          'content': page == 2 && i == 10
              ? '[quote][pid=110,$tid,1]Reply[/pid] [b]Post by [uid=1]Alice[/uid] (2026-01-01):[/b]\nQuote #10[/quote]Floor 30 source body'
              : page == 1 && i == 10
                  ? 'Floor 10 target body'
                  : 'Filler reply ${(page - 1) * 20 + i}\nLine 2\nLine 3',
        },
    ];
    return TopicDetailData.fromJson({
      '__T': {
        'tid': tid,
        'fid': 7,
        'subject': 'Center Position Thread',
        'authorid': 1,
      },
      '__U': _baseUsers(),
      '__R': replies,
      '__ROWS': 40,
      '__R__ROWS_PAGE': 20,
    });
  }

  @override
  Future<TopicDetailData> getTopicByPid(int pid) async {
    return TopicDetailData.fromJson({
      '__T': {
        'tid': 456,
        'fid': 7,
        'subject': 'Center Position Thread',
        'authorid': 1,
      },
      '__U': _baseUsers(),
      '__R': [
        {
          'pid': 110,
          'tid': 456,
          'authorid': 1,
          'lou': 10,
          'content': 'Floor 10 target body',
        },
      ],
      '__ROWS': 1,
      '__R__ROWS_PAGE': 20,
    });
  }
}

class _MemoryDioAdapter implements HttpClientAdapter {
  _MemoryDioAdapter(this._responder);

  final Future<ResponseBody> Function(RequestOptions options) _responder;

  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) =>
      _responder(options);
}
