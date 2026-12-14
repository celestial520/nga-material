import 'package:material_ui/material_ui.dart';

import '../../core/thread_read_mode.dart';
import '../../data/models/topic_detail.dart';
import 'thread_tree_page.dart';
import 'topic_detail_page.dart';

/// 根据用户默认阅读样式构建帖子详情页。
///
/// 仅用于各列表页的「单栏 push」入口；平板嵌入式详情、通知带楼层跳转
/// 仍由各页面按原逻辑打开 [TopicDetailPage]。
Widget buildTopicPage({
  required ThreadReadMode mode,
  required int tid,
  int? fid,
  String? subject,
  int? authorId,
  List<TopicDetailData>? offlinePages,
}) {
  if (mode == ThreadReadMode.tree) {
    return ThreadTreePage(
      tid: tid,
      fid: fid,
      subject: subject,
      authorId: authorId,
      offlinePages: offlinePages,
    );
  }
  return TopicDetailPage(
    tid: tid,
    fid: fid,
    subject: subject,
    authorId: authorId,
    offlinePages: offlinePages,
  );
}
