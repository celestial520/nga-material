import 'package:material_ui/material_ui.dart';

import '../../core/page_transitions.dart';
import '../../core/thread_read_mode.dart';
import '../../data/models/topic_detail.dart';
import 'topic_detail_page.dart';

/// 根据用户默认阅读样式构建帖子详情页。
///
/// 递进树模式已整合进 [TopicDetailPage]，保留全部回复/点赞/跳转/沉浸式隐藏功能，
/// 并支持在顶部标题栏一键切换。
Widget buildTopicPage({
  required ThreadReadMode mode,
  required int tid,
  int? fid,
  String? subject,
  int? authorId,
  List<TopicDetailData>? offlinePages,
}) {
  return TopicDetailPage(
    tid: tid,
    fid: fid,
    subject: subject,
    authorId: authorId,
    offlinePages: offlinePages,
    initialTreeMode: mode == ThreadReadMode.tree,
  );
}

/// 构建带「从哪来，回哪去」容器展开转场的帖子路由。
Route<T> buildTopicRoute<T>({
  required ThreadReadMode mode,
  required int tid,
  int? fid,
  String? subject,
  int? authorId,
  List<TopicDetailData>? offlinePages,
  Rect? sourceRect,
  double sourceBorderRadius = 16.0,
}) {
  return SourceContainerPageRoute<T>(
    sourceRect: sourceRect,
    sourceBorderRadius: sourceBorderRadius,
    builder: (_) => buildTopicPage(
      mode: mode,
      tid: tid,
      fid: fid,
      subject: subject,
      authorId: authorId,
      offlinePages: offlinePages,
    ),
  );
}
