import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/models/block.dart';
import '../../data/models/topic.dart';
import '../../providers/app_providers.dart';
import 'block_topic_sheet.dart';
import 'favorite_folder_sheet.dart';
import 'save_topic_dialog.dart';
import 'topic_action_sheet.dart';

/// 帖子长按菜单（收藏 / 保存整帖 / 屏蔽主题）的共享实现。
///
/// 版块列表与搜索结果列表都复用它，保证两处弹出的面板与执行结果完全一致。
mixin TopicActionMixin<T extends ConsumerStatefulWidget> on ConsumerState<T> {
  /// 弹出长按操作面板并执行用户选择的操作。
  Future<void> showTopicActions(Topic topic) async {
    final action = await showTopicActionSheet(context, topic);
    if (!mounted || action == null) return;
    await performTopicAction(action, topic);
  }

  /// 直接执行某个操作（宿主已自行选择 action 时调用）。
  Future<void> performTopicAction(TopicAction action, Topic topic) async {
    switch (action) {
      case TopicAction.favourite:
        await _favouriteTopic(topic);
      case TopicAction.saveOffline:
        await _saveTopicOffline(topic);
      case TopicAction.block:
        await _blockTopic(topic);
      case TopicAction.delete:
        // 删除动作由具体宿主页面（收藏页 / 历史页）按业务语义自行处理。
        break;
    }
  }

  /// 屏蔽成功后的回调，宿主可在此清理临时展开状态。
  void onTopicBlocked(BlockedTopicRule rule) {}

  Future<void> _favouriteTopic(Topic topic) async {
    final tid = topic.tid;
    if (tid == null) return;
    await showFavoriteFolderPicker(context: context, ref: ref, tid: tid);
  }

  Future<void> _saveTopicOffline(Topic topic) async {
    final messenger = ScaffoldMessenger.of(context);
    final result = await showSaveTopicDialog(
      context: context,
      topic: topic,
      repository: ref.read(topicRepositoryProvider),
      store: ref.read(savedTopicStoreProvider),
      baseUrl: ref.read(settingsProvider).baseUrlPreset.url,
    );
    if (!mounted || result == null) return;
    if (result.cancelled) {
      messenger.showSnackBar(const SnackBar(content: Text('已取消保存')));
      return;
    }
    if (result.error != null) {
      messenger.showSnackBar(
        SnackBar(content: Text('保存失败：${result.error}')),
      );
      return;
    }
    ref.invalidate(savedTopicIdsProvider);
    final imgText = result.imageCount > 0 ? ' · ${result.imageCount} 张图片' : '';
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          result.capped
              ? '已保存前 ${result.savedPages} 页$imgText（单次上限 ${result.savedPages} 页）'
              : '整帖已保存到离线列表（共 ${result.savedPages} 页$imgText）',
        ),
      ),
    );
  }

  Future<void> _blockTopic(Topic topic) async {
    final rule = await showBlockTopicSheet(context, topic);
    if (!mounted || rule == null) return;
    await ref.read(settingsProvider.notifier).addBlockedTopic(rule);
    if (!mounted) return;
    onTopicBlocked(rule);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('已${rule.mode.label}该主题')),
    );
  }
}
