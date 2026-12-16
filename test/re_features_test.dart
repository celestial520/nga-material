import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nga_material/core/thread_images.dart';
import 'package:nga_material/data/core/app_database.dart';
import 'package:nga_material/data/models/saved_topic.dart';
import 'package:nga_material/data/models/topic_detail.dart';
import 'package:nga_material/data/models/user.dart';
import 'package:nga_material/parser/content_parser.dart';
import 'package:nga_material/providers/app_providers.dart';
import 'package:nga_material/ui/pages/share_card_page.dart';
import 'package:nga_material/ui/pages/topic_images_page.dart';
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
}
