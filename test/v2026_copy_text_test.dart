import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nga_material/data/models/topic_detail.dart';
import 'package:nga_material/data/models/user.dart';
import 'package:nga_material/data/core/app_database.dart';
import 'package:nga_material/parser/content_parser.dart';
import 'package:nga_material/providers/app_providers.dart';
import 'package:nga_material/ui/widgets/nga_html_view.dart';
import 'package:nga_material/ui/widgets/reply_card.dart';
import 'package:sembast/sembast_memory.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('NgaContentParser.extractPlainText preserves URLs and collapse text', () {
    const raw =
        '第一行<br/>[b]加粗[/b] [url=https://example.com]点这里[/url] '
        '[collapse=攻略]隐藏正文&amp;细节[/collapse]';
    final plain = NgaContentParser.extractPlainText(raw);
    expect(plain, contains('第一行'));
    expect(plain, contains('加粗'));
    expect(plain, contains('点这里 (https://example.com)'));
    expect(plain, contains('攻略\n隐藏正文&细节'));
    expect(plain, isNot(contains('[b]')));
    expect(plain, isNot(contains('<br')));
  });

  testWidgets('NgaHtml enables SelectionArea for normal view and skips shareCard', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              NgaHtml('<p>可以长按选中的正文</p>'),
            ],
          ),
        ),
      ),
    );
    expect(find.byType(SelectionArea), findsOneWidget);

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: NgaHtml('<p>分享图正文</p>', isShareCard: true),
        ),
      ),
    );
    expect(find.byType(SelectionArea), findsNothing);
  });

  testWidgets('ReplyCard copy menu copies plain text to clipboard', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final db = await databaseFactoryMemory.openDatabase('copy_card_test.db');
    addTearDown(() async => db.close());
    final storage = AppStorage.forTesting(database: db, prefs: prefs);

    String? copiedText;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        copiedText = (call.arguments as Map)['text'] as String?;
      }
      return null;
    });
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null);
    });

    final reply = Reply(
      content: '这是[b]测试正文[/b]<br/>https://nga.178.com',
      authorId: 101,
      lou: 1,
      pid: 2001,
      commentList: const [],
      attachmentList: const [],
    );
    final user = User(uid: 101, username: 'Tester', postNum: 5);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [appStorageProvider.overrideWithValue(storage)],
        child: MaterialApp(
          home: Scaffold(
            body: ReplyCard(
              reply: reply,
              user: user,
              onReply: () {},
              onLike: () {},
              onDislike: () {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(SelectionArea), findsOneWidget);

    await tester.tap(find.byTooltip('更多操作'));
    await tester.pumpAndSettle();
    expect(find.text('复制内容'), findsOneWidget);

    await tester.tap(find.text('复制内容'));
    await tester.pumpAndSettle();

    expect(copiedText, '这是测试正文\nhttps://nga.178.com');
    expect(find.text('已复制楼层内容'), findsOneWidget);
  });
}
