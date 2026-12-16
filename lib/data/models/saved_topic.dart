import '../../core/json_cast.dart';
import 'topic_detail.dart';

/// 一条「整帖离线」记录。
///
/// [pages] 保存的是 [TopicDetailData.toJson] 的结果，读取时可直接还原为
/// 完整的楼层、贴条与用户信息，断网也能翻页阅读。
class SavedTopicRecord {
  const SavedTopicRecord({
    required this.tid,
    required this.subject,
    required this.savedAtMs,
    required this.totalPages,
    required this.pages,
    this.fid,
    this.author,
    this.capped = false,
    this.imageCount = 0,
  });

  final int tid;
  final int? fid;
  final String subject;
  final String? author;
  final int savedAtMs;

  /// 云端真实总页数（可能大于 [savedPages]）。
  final int totalPages;

  /// 是否因页数上限被截断。
  final bool capped;

  /// 已缓存的图片数量。
  final int imageCount;

  /// 每页 [TopicDetailData.toJson] 的结果。
  final List<Map<String, dynamic>> pages;

  int get savedPages => pages.length;

  List<TopicDetailData> toDetailPages() => [
        for (final page in pages)
          TopicDetailData.fromJson(asJsonMap(page, 'SavedTopic.pages')),
      ];

  Map<String, dynamic> toJson() => {
        'tid': tid,
        if (fid != null) 'fid': fid,
        'subject': subject,
        if (author != null) 'author': author,
        'savedAtMs': savedAtMs,
        'totalPages': totalPages,
        'capped': capped,
        if (imageCount > 0) 'imageCount': imageCount,
        'pages': pages,
      };

  factory SavedTopicRecord.fromJson(Map map) {
    final rawPages = map['pages'];
    final pages = <Map<String, dynamic>>[];
    if (rawPages is List) {
      for (final item in rawPages) {
        if (item is! Map) continue;
        pages.add(asJsonMap(item, 'SavedTopic.pages[]'));
      }
    }
    return SavedTopicRecord(
      tid: (map['tid'] as num?)?.toInt() ?? 0,
      fid: (map['fid'] as num?)?.toInt(),
      subject: map['subject']?.toString() ?? '',
      author: map['author']?.toString(),
      savedAtMs: (map['savedAtMs'] as num?)?.toInt() ?? 0,
      totalPages: (map['totalPages'] as num?)?.toInt() ?? pages.length,
      capped: map['capped'] == true,
      imageCount: (map['imageCount'] as num?)?.toInt() ?? 0,
      pages: pages,
    );
  }
}
