import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nga_material/core/layout.dart';
import 'package:nga_material/core/name_utils.dart';
import 'package:nga_material/core/nga_crypt.dart';
import 'package:nga_material/core/nga_domains.dart';
import 'package:nga_material/core/theme.dart';
import 'package:nga_material/data/core/nga_dio_configurator.dart';
import 'package:nga_material/data/models/base_url_config.dart';
import 'package:nga_material/data/models/block.dart';
import 'package:nga_material/data/models/topic.dart';
import 'package:nga_material/data/models/topic_detail.dart';
import 'package:nga_material/data/repositories/topic_repository.dart';
import 'package:nga_material/data/repositories/update_repository.dart';
import 'package:nga_material/parser/content_parser.dart';
import 'package:nga_material/providers/app_providers.dart';
import 'package:nga_material/ui/pages/home_shell.dart';
import 'package:nga_material/ui/pages/topic_detail_page.dart';
import 'package:nga_material/ui/widgets/nga_html_view.dart';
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
        DownloadMirror.ghFast.resolveUrl(raw),
        'https://ghfast.top/$raw',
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
        await tester.tap(find.text('Test Jump Thread'));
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
  });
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
      );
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
