import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nga_material/core/thread_images.dart';
import 'package:nga_material/data/core/app_database.dart';
import 'package:nga_material/data/models/saved_topic.dart';
import 'package:nga_material/data/models/topic_detail.dart';
import 'package:nga_material/data/models/user.dart';
import 'package:nga_material/data/repositories/topic_repository.dart';
import 'package:nga_material/data/repositories/update_repository.dart';
import 'package:nga_material/parser/content_parser.dart';
import 'package:nga_material/providers/app_providers.dart';
import 'package:nga_material/ui/pages/share_card_page.dart';
import 'package:nga_material/ui/pages/topic_images_page.dart';
import 'package:nga_material/ui/widgets/reply_composer_sheet.dart';
import 'package:sembast/sembast_memory.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  group('Quote cleanup & share card quote rendering', () {
    test('extractQuoteSnippet strips HTML, nested quotes, tails, and noise', () {
      const raw =
          '<br/>&nbsp;[quote][pid=1,10,1]Reply[/pid] [b]Post by [uid=1]Old[/uid]:[/b]\n'
          'Nested old quote[/quote]'
          '[b]Reply to [pid=2,10,1]Reply[/pid] Post by [uid=2]Bob[/uid] (2026-12-15 10:00)[/b]<br/>'
          '[b]核心回复[/b]&amp;测试[s:ac:喘][img]./mon_202612/16/a.jpg[/img]'
          '[dict][术语]解释内容[/dict]'
          '[collapse=隐藏]很长的折叠[/collapse]\n'
          '---来自 NGA Android 客户端\n'
          '======\n个人签名档';
      final cleaned = NgaContentParser.extractQuoteSnippet(raw);
      expect(cleaned, contains('核心回复&测试[s:ac:喘][图片][折叠: 隐藏]'));
      expect(cleaned, isNot(contains('<br')));
      expect(cleaned, isNot(contains('Nested old quote')));
      expect(cleaned, isNot(contains('Reply to')));
      expect(cleaned, isNot(contains('解释内容')));
      expect(cleaned, isNot(contains('NGA Android')));
      expect(cleaned, isNot(contains('个人签名档')));
      expect(cleaned, isNot(contains('[b]')));
    });

    test('extractQuoteSnippet avoids cutting inside emoticon tag', () {
      final prefix = 'a' * (NgaContentParser.quoteSnippetMaxLength - 3);
      final input = '$prefix[s:ac:喘]tail';
      final snippet = NgaContentParser.extractQuoteSnippet(input);
      expect(snippet, prefix);
      expect(snippet, isNot(contains('[s:')));
    });

    test('buildQuoteBodyCache caches pid=0 and expands Reply-to Topic/Post', () {
      final cache = NgaContentParser.buildQuoteBodyCache([
        (pid: 0, content: '主楼正文内容'),
        (pid: 100, content: '百楼正文<br/>第二行'),
      ]);
      expect(cache[0], '主楼正文内容');
      expect(cache[100], '百楼正文\n第二行');

      final expandedPid = NgaContentParser.expandReplyToWithCachedBody(
        '[b]Reply to [pid=100,999,1]Reply[/pid] Post by [uid=1]Alice[/uid] (2026-12-16)[/b]\n我同意',
        cache,
      );
      expect(expandedPid, contains('[quote]'));
      expect(expandedPid, contains('百楼正文\n第二行'));

      final html = NgaContentParser.parse(
        '[b]Reply to [tid=999]Topic[/tid] Post by [uid=1]OP[/uid] (2026-12-16)[/b]\n赞同主楼',
        quoteBodyByPid: cache,
      );
      expect(html, contains('<nga_quote'));
      expect(html, contains('主楼正文内容'));
    });

    test('parses app-generated quote without date and strips nested nga_quote', () {
      final html = NgaContentParser.parse(
        '[quote][pid=50,999,1]Reply[/pid] [b]Post by [uid=2]Bob[/uid]:[/b]\n'
        '[quote][pid=10,999,1]Reply[/pid] [b]Post by [uid=1]Alice[/uid]:[/b]\n最内层[/quote]'
        '外层引用正文[/quote]\n本楼回复',
      );
      expect(html, contains('<nga_quote'));
      expect(html, contains('外层引用正文'));
      expect(html, isNot(contains('最内层')));
    });

    testWidgets('ShareCardPage renders full expanded quote without collapse button', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final db = await databaseFactoryMemory.openDatabase('share_card_quote_test.db');
      addTearDown(() async => db.close());
      final storage = AppStorage.forTesting(database: db, prefs: prefs);

      const longQuoteLine = '这是一段很长的引用正文用于验证分享卡片不会在三行处被折叠截断，必须完整显示出来。';
      final longQuote = List.filled(6, longQuoteLine).join('\n');

      await tester.pumpWidget(
        ProviderScope(
          overrides: [appStorageProvider.overrideWithValue(storage)],
          child: MaterialApp(
            home: ShareCardPage(
              subject: '卡片引用测试',
              entries: [
                ShareCardEntry(
                  author: 'Bob',
                  lou: 5,
                  timeText: '1分钟前',
                  content:
                      '[b]Reply to [pid=100,999,1]Reply[/pid] Post by [uid=1]Alice[/uid] (2026-12-16)[/b]\n这是本楼正文',
                  tid: 999,
                  pid: 105,
                  quoteBodyByPid: {100: longQuote},
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.textContaining('回复 Alice'), findsOneWidget);
      expect(find.textContaining('这是本楼正文', findRichText: true), findsOneWidget);
      expect(find.text('展开'), findsNothing);
      expect(find.byIcon(Icons.chevron_right), findsNothing);
      expect(
        find.textContaining('这是一段很长的引用正文', findRichText: true),
        findsWidgets,
      );
    });
  });

  group('Thread images extraction & gallery', () {
    test('extractImagesFromReplies handles img, noimg, album, attachments & quote exclusion', () {
      final ts = DateTime.utc(2026, 12, 16, 4, 0).millisecondsSinceEpoch ~/ 1000;
      final replies = [
        Reply(
          lou: 0,
          pid: 100,
          authorId: 1,
          postDateTimestamp: ts,
          content:
              '[quote][img]./mon_202612/15/quoted.jpg[/img][/quote]'
              '[img]./mon_202612/16/a.jpg[/img]'
              '[noimg]b.png[/noimg]'
              '[album=图集][url]./mon_202612/16/c.webp[/url][/album]',
          commentList: const [],
          attachmentList: const [
            Attachment(
              attachUrl: 'mon_202612/16/a.jpg',
              type: 'img',
              dscp: '首图说明',
            ),
            Attachment(
              attachUrl: 'mon_202612/16/d.gif',
              type: 'img',
              dscp: '动图',
            ),
            Attachment(
              attachUrl: 'mon_202612/16/file.zip',
              type: 'zip',
              name: 'file.zip',
            ),
          ],
        ),
      ];
      final users = {'1': User(uid: 1, username: 'Alice')};
      final images = extractImagesFromReplies(replies, users: users);

      expect(images.map((e) => e.url).toList(), [
        'https://img.nga.cn/attachments/mon_202612/16/b.png',
        'https://img.nga.cn/attachments/mon_202612/16/a.jpg',
        'https://img.nga.cn/attachments/mon_202612/16/c.webp',
        'https://img.nga.cn/attachments/mon_202612/16/d.gif',
      ]);
      expect(images[1].dscp, '首图说明');
      expect(images[3].dscp, '动图');
      expect(images.every((e) => e.authorName == 'Alice'), isTrue);
    });

    test('SavedTopicRecord preserves imageCount and tolerates missing field', () {
      final record = SavedTopicRecord(
        tid: 42,
        subject: '测试贴',
        savedAtMs: 1700000000000,
        totalPages: 2,
        imageCount: 9,
        pages: const [],
      );
      final restored = SavedTopicRecord.fromJson(record.toJson());
      expect(restored.imageCount, 9);

      final legacy = SavedTopicRecord.fromJson({
        'tid': 43,
        'subject': '旧记录',
        'savedAtMs': 1700000000000,
        'totalPages': 1,
        'pages': const [],
      });
      expect(legacy.imageCount, 0);
    });

    testWidgets('TopicImagesPage switches modes, filters author, and returns jump pid', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final db = await databaseFactoryMemory.openDatabase('topic_images_page_test.db');
      addTearDown(() async => db.close());
      final storage = AppStorage.forTesting(database: db, prefs: prefs);

      final page1 = TopicDetailData.fromJson({
        '__T': {'tid': 888, 'fid': 7, 'subject': '图片帖', 'authorid': 1},
        '__U': {
          '1': {'uid': 1, 'username': 'Alice'},
          '2': {'uid': 2, 'username': 'Bob'},
        },
        '__R': {
          '0': {
            'pid': 100,
            'tid': 888,
            'authorid': 1,
            'lou': 0,
            'content': '[img]./mon_202612/16/op1.jpg[/img][img]./mon_202612/16/op2.jpg[/img]',
          },
          '1': {
            'pid': 101,
            'tid': 888,
            'authorid': 2,
            'lou': 1,
            'content': '[img]./mon_202612/16/bob1.jpg[/img]',
          },
        },
        '__ROWS': 2,
        '__R__ROWS_PAGE': 20,
      });

      int? poppedPid;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [appStorageProvider.overrideWithValue(storage)],
          child: MaterialApp(
            home: Builder(
              builder: (context) => Scaffold(
                body: Center(
                  child: FilledButton(
                    onPressed: () async {
                      poppedPid = await Navigator.of(context).push<int>(
                        MaterialPageRoute<int>(
                          builder: (_) => TopicImagesPage(
                            tid: 888,
                            subject: '图片帖',
                            initialPages: {1: page1},
                            maxPage: 1,
                            opAuthorId: 1,
                          ),
                        ),
                      );
                    },
                    child: const Text('open'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('open'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(find.text('全部图片 (3)'), findsOneWidget);
      expect(find.text('全部 (3)'), findsOneWidget);
      expect(find.text('楼主·Alice (2)'), findsOneWidget);
      expect(find.text('Bob (1)'), findsOneWidget);

      // 按作者筛选
      await tester.tap(find.text('Bob (1)'));
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('全部图片 (1)'), findsOneWidget);

      // 切换为「按楼层」模式并点击「定位楼层」
      await tester.tap(find.text('按楼层'));
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('定位楼层'), findsOneWidget);
      await tester.tap(find.text('定位楼层'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(poppedPid, 101);
    });
  });

  group('DownloadMirror & lightweight ReplyComposerSheet', () {
    test('DownloadMirror includes all 11 verified routes and defaults to ghProxyEdgeOneOrg', () {
      expect(DownloadMirror.values.length, 11);
      expect(DownloadMirror.fromName(null), DownloadMirror.ghProxyEdgeOneOrg);
      expect(DownloadMirror.fromName('invalid'), DownloadMirror.ghProxyEdgeOneOrg);
      expect(DownloadMirror.fromName('ghFast'), DownloadMirror.ghProxyEdgeOneOrg);

      const apk =
          'https://github.com/celestial520/nga-material/releases/download/v2.0.8/app.apk';
      for (final m in DownloadMirror.values) {
        expect(DownloadMirror.fromName(m.name), m);
        final resolved = m.resolveUrl(apk);
        if (m == DownloadMirror.direct) {
          expect(resolved, apk);
        } else {
          expect(resolved, '${m.prefix}$apk');
        }
        expect(m.resolveUrl('https://example.com/a.apk'), 'https://example.com/a.apk');
      }
    });

    test('ReplyQuoteContext formats summaryLine and buildQuotePrefix', () {
      const normal = ReplyQuoteContext(
        pid: 891094396,
        tid: 48118143,
        authorName: 'frey338',
        rawAuthorName: 'frey338',
        authorId: 63091061,
        lou: 12,
        snippet: '第一行\n第二行',
      );
      expect(normal.summaryLine, '回复 #12 frey338：第一行 第二行');
      expect(
        normal.buildQuotePrefix(includeBody: true),
        '[quote][pid=891094396,48118143,1]Reply[/pid] [b]Post by [uid=63091061]frey338[/uid]:[/b]\n第一行\n第二行[/quote]\n',
      );
      expect(
        normal.buildQuotePrefix(includeBody: false),
        '[b]Reply to [pid=891094396,48118143,1]Reply[/pid] Post by [uid=63091061]frey338[/uid][/b]\n',
      );

      const anony = ReplyQuoteContext(
        pid: 100,
        tid: 200,
        authorName: '匿名路人',
        rawAuthorName: '#anony_abc123',
        lou: 7,
        snippet: '匿名内容',
      );
      expect(
        anony.buildQuotePrefix(),
        '[quote][pid=100,200,1]Reply[/pid] [b]Post by [uid]#anony_abc123[/uid][color=gray](7楼)[/color]:[/b]\n匿名内容[/quote]\n',
      );
    });

    testWidgets(
      'ReplyComposerSheet opens clean, hides advanced fields, and submits combined quote',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        final prefs = await SharedPreferences.getInstance();
        final db = await databaseFactoryMemory.openDatabase('reply_sheet_test.db');
        addTearDown(() async => db.close());
        final storage = AppStorage.forTesting(database: db, prefs: prefs);
        final fakeRepo = _RecordingTopicRepository(db);

        const quote = ReplyQuoteContext(
          pid: 891094396,
          tid: 48118143,
          authorName: 'frey338',
          rawAuthorName: 'frey338',
          authorId: 63091061,
          lou: 12,
          snippet: '你淋浴的时候有没有对洗发水LOL过',
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              appStorageProvider.overrideWithValue(storage),
              topicRepositoryProvider.overrideWithValue(fakeRepo),
              accountProvider.overrideWith(_LoggedInAccountNotifier.new),
            ],
            child: MaterialApp(
              home: Builder(
                builder: (context) => Scaffold(
                  body: Center(
                    child: FilledButton(
                      onPressed: () {
                        showReplyComposerSheet(
                          context: context,
                          fid: 7,
                          tid: 48118143,
                          quote: quote,
                        );
                      },
                      child: const Text('reply'),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('reply'));
        await tester.pumpAndSettle();

        // 1) 主输入框默认留白，绝不预填 [quote] 或 [pid=] 源码
        final editable = tester.widget<EditableText>(find.byType(EditableText));
        expect(editable.controller.text, isEmpty);
        expect(
          find.text('回复 #12 frey338：你淋浴的时候有没有对洗发水LOL过'),
          findsOneWidget,
        );

        // 2) 回复标题与匿名发布默认收纳
        expect(find.text('回复标题（可选）'), findsNothing);
        expect(find.text('匿名发布'), findsNothing);

        // 3) 展开更多选项后可见并可切换
        await tester.tap(find.byTooltip('标题与更多选项'));
        await tester.pumpAndSettle();
        expect(find.text('回复标题（可选）'), findsOneWidget);
        expect(find.text('匿名发布'), findsOneWidget);

        await tester.enterText(
          find.widgetWithText(TextField, '回复标题（可选）'),
          '小标题',
        );
        await tester.tap(find.text('匿名发布'));
        await tester.pump();

        // 输入正文并发送
        await tester.enterText(
          find.widgetWithText(TextField, '回复 frey338...'),
          '哈哈确实没有',
        );
        await tester.tap(find.text('发送'));
        await tester.pumpAndSettle();

        expect(fakeRepo.calls.length, 1);
        final call = fakeRepo.calls.single;
        expect(call.tid, 48118143);
        expect(call.fid, 7);
        expect(call.subject, '小标题');
        expect(call.isAnonymous, isTrue);
        expect(
          call.content,
          '[quote][pid=891094396,48118143,1]Reply[/pid] [b]Post by [uid=63091061]frey338[/uid]:[/b]\n你淋浴的时候有没有对洗发水LOL过[/quote]\n哈哈确实没有',
        );

        // 4) 再次打开后点 × 取消引用，应只发送纯回复正文
        await tester.tap(find.text('reply'));
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('取消引用'));
        await tester.pump();
        expect(
          find.text('回复 #12 frey338：你淋浴的时候有没有对洗发水LOL过'),
          findsNothing,
        );
        await tester.enterText(
          find.widgetWithText(TextField, '写下你的回复...'),
          '纯回复正文',
        );
        await tester.tap(find.text('发送'));
        await tester.pumpAndSettle();

        expect(fakeRepo.calls.length, 2);
        expect(fakeRepo.calls.last.content, '纯回复正文');
        expect(fakeRepo.calls.last.isAnonymous, isFalse);
      },
    );
  });
}

class _LoggedInAccountNotifier extends AccountNotifier {
  @override
  Future<AccountState> build() async => const AccountState(
        activeUser: CacheUser('1001', 'cid_token', 'Tester', true),
      );
}

class _RecordingTopicRepository extends TopicRepository {
  _RecordingTopicRepository(Database db) : super(db, Dio());

  final List<({int tid, int fid, String subject, String content, bool isAnonymous})>
  calls = [];

  @override
  Future<String> createReply({
    required int tid,
    required int fid,
    String subject = '',
    required String content,
    bool isAnonymous = false,
    String attachments = '',
    String attachmentsCheck = '',
  }) async {
    calls.add((
      tid: tid,
      fid: fid,
      subject: subject,
      content: content,
      isAnonymous: isAnonymous,
    ));
    return '回复成功';
  }
}
