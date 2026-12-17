import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sembast/sembast_memory.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:nga_material/core/bbcode_editor_utils.dart';
import 'package:nga_material/core/thread_read_mode.dart';
import 'package:nga_material/data/core/app_database.dart';
import 'package:nga_material/data/models/vote.dart';
import 'package:nga_material/providers/app_providers.dart';
import 'package:nga_material/ui/pages/topic_detail_page.dart';
import 'package:nga_material/ui/pages/topic_route_helper.dart';

void main() {
  group('buildCollapseOpenTag 标题注入清理', () {
    test('移除标题中的 ] 防止 UBB 提前闭合', () {
      expect(buildCollapseOpenTag('剧透[1]'), '[collapse=剧透[1]');
      expect(buildCollapseOpenTag(']]]'), '[collapse]');
    });
  });

  group('VoteParser.mergeVotes 边界', () {
    test('为原本 0 票无 _id 段的选项补上统计段', () {
      final merged = VoteParser.mergeVotes(
        '1~A~2~B~max_select~1',
        ['1'],
      );
      final data = VoteParser.parse(merged)!;
      final optA = data.options.firstWhere((o) => o.id == '1');
      expect(optA.votes, 1);
      expect(optA.voterCount, 1);
      expect(data.totalVoters, 1);
    });

    test('已有统计段投票时票数与参与人数同步递增', () {
      final merged = VoteParser.mergeVotes(
        '1~甲~_1~2,0,5~max_select~1',
        ['1'],
      );
      final data = VoteParser.parse(merged)!;
      final optA = data.options.firstWhere((o) => o.id == '1');
      expect(optA.votes, 3);
      expect(optA.voterCount, 6);
      expect(data.totalVoters, 6);
    });
  });

  group('AppSettingsNotifier.importSettingsMap', () {
    test('越界缩放值被 clamp 到 Slider 范围', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final db = await databaseFactoryMemory.openDatabase('v120_clamp.db');
      addTearDown(() => db.close());
      final storage = AppStorage.forTesting(database: db, prefs: prefs);
      final container = ProviderContainer(
        overrides: [appStorageProvider.overrideWithValue(storage)],
      );
      addTearDown(container.dispose);

      await container.read(
        settingsProvider.notifier).importSettingsMap({
              'fontScale': 2.5,
              'listFontScale': 0.5,
              'lineHeight': 3.0,
            });

      final state = container.read(settingsProvider);
      expect(state.fontScale, 1.45);
      expect(state.listFontScale, 0.85);
      expect(state.lineHeight, 1.9);
    });

    test('集合字段类型错误时保留当前值不被清空', () async {
      SharedPreferences.setMockInitialValues({
        'settings_block_users': ['keep-user'],
        'settings_followed_users': '{"7":"老友"}',
      });
      final prefs = await SharedPreferences.getInstance();
      final db = await databaseFactoryMemory.openDatabase('v120_keep.db');
      addTearDown(() => db.close());
      final storage = AppStorage.forTesting(database: db, prefs: prefs);
      final container = ProviderContainer(
        overrides: [appStorageProvider.overrideWithValue(storage)],
      );
      addTearDown(container.dispose);

      await container.read(settingsProvider.notifier).importSettingsMap({
        'blockUsers': null,
        'followedUsers': 'bad',
      });

      final state = container.read(settingsProvider);
      expect(state.blockUsers, ['keep-user']);
      expect(state.followedUsers, {'7': '老友'});
    });
  });

  group('buildTopicPage 阅读样式路由', () {
    test('tree 与 list 均返回 TopicDetailPage 并设置 initialTreeMode', () {
      final treePage = buildTopicPage(mode: ThreadReadMode.tree, tid: 1);
      final listPage = buildTopicPage(mode: ThreadReadMode.list, tid: 1);
      expect(treePage, isA<TopicDetailPage>());
      expect((treePage as TopicDetailPage).initialTreeMode, isTrue);
      expect(listPage, isA<TopicDetailPage>());
      expect((listPage as TopicDetailPage).initialTreeMode, isFalse);
    });
  });
}
