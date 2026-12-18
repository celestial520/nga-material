import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nga_material/data/core/app_database.dart';
import 'package:nga_material/data/models/topic.dart';
import 'package:nga_material/data/models/topic_detail.dart';
import 'package:nga_material/data/models/user.dart';
import 'package:nga_material/providers/app_providers.dart';
import 'package:nga_material/ui/pages/topic_detail_page.dart';
import 'package:nga_material/ui/widgets/reply_card.dart';
import 'package:nga_material/ui/widgets/threaded_tree_tile.dart';
import 'package:sembast/sembast_memory.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets(
    'TopicDetailPage toggles inline tree mode with full ReplyCard actions and no blank gaps',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final db = await databaseFactoryMemory.openDatabase(
        'v2014_inline_tree_test.db',
      );
      addTearDown(() => db.close());
      final storage = AppStorage.forTesting(database: db, prefs: prefs);

      final offlinePage = TopicDetailData(
        topic: Topic(tid: 100, fid: 7, subject: '测试递进树整合', authorId: 1),
        rows: 3,
        replyPageRows: 20,
        currentRows: 3,
        hotReplies: const [],
        groupList: const {},
        medalList: const {},
        userList: {
          '1': User(uid: 1, username: '楼主'),
          '2': User(uid: 2, username: '甲'),
          '3': User(uid: 3, username: '乙'),
        },
        replyList: {
          '0': Reply(
            pid: 0,
            tid: 100,
            lou: 0,
            authorId: 1,
            content: '主楼内容',
            commentList: const [],
            attachmentList: const [],
          ),
          '1': Reply(
            pid: 10,
            tid: 100,
            lou: 1,
            authorId: 2,
            content: '一楼观点：江南不可能变沙漠',
            commentList: const [],
            attachmentList: const [],
          ),
          '2': Reply(
            pid: 11,
            tid: 100,
            lou: 2,
            authorId: 3,
            content:
                '[quote][pid=10,100,1]Reply[/pid][b]Post by 甲[/b]一楼观点[/quote]大陆季风气候沿海不会是沙漠',
            commentList: const [],
            attachmentList: const [],
          ),
        },
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [appStorageProvider.overrideWithValue(storage)],
          child: MaterialApp(
            home: TopicDetailPage(
              tid: 100,
              fid: 7,
              subject: '测试递进树整合',
              offlinePages: [offlinePage],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 默认常规列表模式：顶部有切换为递进树的按钮
      expect(find.byTooltip('切换为递进树阅读'), findsOneWidget);
      expect(find.byType(ReplyCard), findsNWidgets(3));
      expect(find.byType(ThreadedTreeBanner), findsNothing);

      // 点击顶部按钮一键切换为脉络视图（不跳转新页面）
      await tester.tap(find.byTooltip('切换为递进树阅读'));
      await tester.pumpAndSettle();

      expect(find.byTooltip('切换为常规列表阅读'), findsOneWidget);
      expect(find.byType(ThreadedTreeBanner), findsOneWidget);
      expect(find.byType(ThreadedTreeTile), findsNWidgets(2));
      // 全部 3 个楼层均复用完整的 ReplyCard（支持回帖、点赞等全部功能）
      expect(find.byType(ReplyCard), findsNWidgets(3));
      // 验证无异常大面积空白：子回复卡片高度紧凑合理
      final childCardSize = tester.getSize(find.byType(ReplyCard).last);
      expect(childCardSize.height, lessThan(400));

      // 再次点击切换回常规列表模式
      await tester.tap(find.byTooltip('切换为常规列表阅读'));
      await tester.pumpAndSettle();

      expect(find.byTooltip('切换为递进树阅读'), findsOneWidget);
      expect(find.byType(ThreadedTreeBanner), findsNothing);
    },
  );
}
