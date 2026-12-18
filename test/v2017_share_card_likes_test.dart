import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nga_material/data/core/app_database.dart';
import 'package:nga_material/data/models/topic_detail.dart';
import 'package:nga_material/providers/app_providers.dart';
import 'package:nga_material/ui/pages/share_card_page.dart';
import 'package:nga_material/ui/pages/topic_detail_page.dart';
import 'package:sembast/sembast_memory.dart';
import 'package:shared_preferences/shared_preferences.dart';

Reply _reply({required int pid, required int lou, int score = 0}) => Reply(
  pid: pid,
  lou: lou,
  score: score,
  content: '内容 #$lou',
  attachmentList: const [],
  commentList: const [],
);

void main() {
  testWidgets(
    'ShareCardPage displays likeCount only when > 0 and renders hot badge when isHot',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final db = await databaseFactoryMemory.openDatabase(
        'v2017_share_card_likes.db',
      );
      addTearDown(() => db.close());
      final storage = AppStorage.forTesting(database: db, prefs: prefs);

      // 单楼层：likeCount > 0 时显示点赞图标与数量
      await tester.pumpWidget(
        ProviderScope(
          overrides: [appStorageProvider.overrideWithValue(storage)],
          child: const MaterialApp(
            home: ShareCardPage(
              subject: '点赞展示测试',
              entries: [
                ShareCardEntry(
                  author: '测试用户',
                  lou: 3,
                  timeText: '5分钟前',
                  content: '这是一条高赞回复',
                  likeCount: 42,
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.thumb_up_outlined), findsOneWidget);
      expect(find.text('42'), findsOneWidget);
      expect(find.text('热评'), findsNothing);

      // 单楼层：likeCount == 0 时不显示
      await tester.pumpWidget(
        ProviderScope(
          overrides: [appStorageProvider.overrideWithValue(storage)],
          child: const MaterialApp(
            home: ShareCardPage(
              subject: '零赞隐藏测试',
              entries: [
                ShareCardEntry(
                  author: '普通用户',
                  lou: 4,
                  timeText: '2分钟前',
                  content: '这是一条零赞回复',
                  likeCount: 0,
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.thumb_up_outlined), findsNothing);

      // 多楼层（主楼 + 热评）：主楼不带热评标签，热评带「热评」标签且显示点赞数
      await tester.pumpWidget(
        ProviderScope(
          overrides: [appStorageProvider.overrideWithValue(storage)],
          child: const MaterialApp(
            home: ShareCardPage(
              subject: '主楼加热评测试',
              entries: [
                ShareCardEntry(
                  author: '楼主',
                  lou: 0,
                  timeText: '10分钟前',
                  content: '主楼内容',
                  likeCount: 0,
                  isHot: false,
                ),
                ShareCardEntry(
                  author: '热评网友',
                  lou: 18,
                  timeText: '8分钟前',
                  content: '热评内容',
                  likeCount: 15,
                  isHot: true,
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.thumb_up_outlined), findsOneWidget);
      expect(find.text('15'), findsOneWidget);
      expect(find.text('热评'), findsOneWidget);
    },
  );

  test(
    'selectShareCardHotReplies prioritizes official hot replies (including cross-page), sorts by score, caps at 5',
    () {
      final loaded = [
        _reply(pid: 100, lou: 0, score: 999), // 主楼应排除
        _reply(pid: 101, lou: 1, score: 50), // 普通高赞
        _reply(pid: 102, lou: 2, score: 20), // 官方热评（已加载）
        _reply(pid: 103, lou: 3, score: 35), // 官方热评（已加载）
      ];
      final fetched = {
        201: _reply(pid: 201, lou: 40, score: 80),
        202: _reply(pid: 202, lou: 55, score: 35),
        203: _reply(pid: 203, lou: 60, score: 10),
        204: _reply(pid: 204, lou: 70, score: 5),
      };

      final selected = selectShareCardHotReplies(
        loadedReplies: loaded,
        officialHotPids: const {100, 102, 103, 201, 202, 203, 204},
        mainPostPid: 100,
        fetchedOfficialReplies: fetched,
        maxCount: 5,
      );

      expect(selected.map((r) => r.pid).toList(), [201, 103, 202, 102, 203]);
    },
  );

  test(
    'selectShareCardHotReplies falls back to top liked non-main replies when no official hot replies exist',
    () {
      final loaded = [
        _reply(pid: 100, lou: 0, score: 100), // 主楼排除
        _reply(pid: 101, lou: 1, score: 0), // 0赞排除
        _reply(pid: 102, lou: 2, score: 12),
        _reply(pid: 103, lou: 3, score: 45),
        _reply(pid: 104, lou: 4, score: 12),
        _reply(pid: 105, lou: 5, score: 8),
        _reply(pid: 106, lou: 6, score: 30),
        _reply(pid: 107, lou: 7, score: 3),
      ];

      final selected = selectShareCardHotReplies(
        loadedReplies: loaded,
        officialHotPids: const {},
        mainPostPid: 100,
        maxCount: 5,
      );

      expect(selected.map((r) => r.pid).toList(), [103, 106, 102, 104, 105]);
    },
  );
}
