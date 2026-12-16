import '../data/models/topic_detail.dart';
import '../data/models/user.dart';
import 'code_utils.dart' as code_utils;
import 'name_utils.dart';
import 'nga_domains.dart';

/// 「查看全部图片」的展示模式（对标 Re:Source：平铺 / 按楼层 / 按作者）。
enum ThreadImagesViewMode {
  grid('平铺'),
  byFloor('按楼层'),
  byAuthor('按作者');

  const ThreadImagesViewMode(this.label);
  final String label;
}

/// 帖子内提取出的单张图片及其所属楼层/作者上下文。
class ThreadImageItem {
  const ThreadImageItem({
    required this.url,
    required this.lou,
    this.pid,
    this.authorId,
    required this.authorName,
    this.postDateTimestamp,
    this.postDate,
    this.dscp,
  });

  final String url;
  final int lou;
  final int? pid;
  final int? authorId;
  final String authorName;
  final int? postDateTimestamp;
  final String? postDate;
  final String? dscp;
}

final _quoteStripRegex = RegExp(
  r'\[quote\][\s\S]*?\[/quote\]',
  caseSensitive: false,
);
final _imgTagRegex = RegExp(
  r'\[img-?\d{0,3}\]([\s\S]*?)\[/img\]',
  caseSensitive: false,
);
final _noImgTagRegex = RegExp(
  r'\[noimg\]([\s\S]*?)\[/noimg\]',
  caseSensitive: false,
);
final _albumTagRegex = RegExp(
  r'\[album(?:=[\s\S]*?)?\]([\s\S]*?)\[/album\]',
  caseSensitive: false,
);
final _albumUrlRegex = RegExp(
  r'\[url\]([\s\S]*?)\[/url\]',
  caseSensitive: false,
);
final _htmlImgRegex = RegExp(
  r'''<img\b[^>]*\bsrc\s*=\s*['"]([^'"]+)['"][^>]*>''',
  caseSensitive: false,
);

const _imageExtensions = <String>{
  'jpg',
  'jpeg',
  'png',
  'gif',
  'webp',
  'bmp',
  'avif',
};

/// 判断附件是否为图片。
bool isImageAttachment(Attachment att) {
  final type = (att.type ?? '').trim().toLowerCase();
  if (type == 'img') return true;
  final ext = (att.ext ?? '').trim().toLowerCase();
  if (_imageExtensions.contains(ext)) return true;
  final raw = (att.attachUrl ?? '').trim().toLowerCase();
  final clean = raw.split('?').first;
  final dot = clean.lastIndexOf('.');
  if (dot >= 0 && dot + 1 < clean.length) {
    return _imageExtensions.contains(clean.substring(dot + 1));
  }
  return false;
}

String _normalizeBaseUrl(String baseUrl) =>
    baseUrl.endsWith('/') ? baseUrl.substring(0, baseUrl.length - 1) : baseUrl;

String normalizeThreadAttachmentUrl(
  String raw, {
  String baseUrl = 'https://bbs.nga.cn/',
}) {
  final v = normalizeNgaImageUrl(raw.trim());
  if (v.isEmpty) return '';
  if (v.startsWith('http://')) return v.replaceFirst('http://', 'https://');
  if (v.startsWith('https://')) return v;
  if (v.startsWith('./mon_')) return '$ngaAttachmentBase${v.substring(1)}';
  if (v.startsWith('mon_')) return '$ngaAttachmentBase/$v';
  if (v.startsWith('/attachments/')) return '$ngaImageOrigin$v';
  if (v.startsWith('/')) return '${_normalizeBaseUrl(baseUrl)}$v';
  return '$ngaAttachmentBase/$v';
}

String normalizeThreadNoImgUrl(
  String raw, {
  int? postDateTimestamp,
  String baseUrl = 'https://bbs.nga.cn/',
}) {
  final v = raw.trim();
  if (v.isEmpty) return '';
  if (v.startsWith('./mon_') || v.startsWith('mon_') || v.contains('/')) {
    return normalizeThreadAttachmentUrl(v, baseUrl: baseUrl);
  }
  if (postDateTimestamp == null || postDateTimestamp <= 0) {
    return normalizeThreadAttachmentUrl(v, baseUrl: baseUrl);
  }
  final ms = postDateTimestamp > 1000000000000
      ? postDateTimestamp
      : postDateTimestamp * 1000;
  final cst = DateTime.fromMillisecondsSinceEpoch(
    ms,
    isUtc: true,
  ).add(const Duration(hours: 8));
  final y = cst.year.toString().padLeft(4, '0');
  final mo = cst.month.toString().padLeft(2, '0');
  final d = cst.day.toString().padLeft(2, '0');
  return '$ngaAttachmentBase/mon_$y$mo/$d/$v';
}

String _stripQuotesForImageScan(String content) {
  var text = code_utils.unescapeHtml(content);
  for (var i = 0; i < 8; i++) {
    final next = text.replaceAll(_quoteStripRegex, '');
    if (next == text) break;
    text = next;
  }
  return text;
}

/// 从一组楼层中提取所有非引用正文的原图（自动去重并保留楼层与作者元数据）。
List<ThreadImageItem> extractImagesFromReplies(
  Iterable<Reply> replies, {
  Map<String, User> users = const {},
  String baseUrl = 'https://bbs.nga.cn/',
}) {
  final items = <ThreadImageItem>[];
  for (final reply in replies) {
    final user = reply.authorId != null ? users['${reply.authorId}'] : null;
    final rawName = user?.username ?? (reply.authorId != null ? 'UID ${reply.authorId}' : '匿名用户');
    final authorName = getShowName(rawName);
    final lou = reply.lou ?? 0;

    // 建好本楼层附件说明索引，既能补全说明也能在同楼去重。
    final attDscpByUrl = <String, String>{};
    final attUrls = <(String url, String? dscp)>[];
    for (final att in reply.attachmentList) {
      if (!isImageAttachment(att)) continue;
      final rawUrl = att.attachUrl ?? '';
      final url = normalizeThreadAttachmentUrl(rawUrl, baseUrl: baseUrl);
      if (url.isEmpty) continue;
      final dscp = att.dscp?.trim();
      if (dscp != null && dscp.isNotEmpty) {
        attDscpByUrl[url] = dscp;
      }
      attUrls.add((url, (dscp != null && dscp.isNotEmpty) ? dscp : null));
    }

    final seenInFloor = <String>{};
    void addImage(String url, {String? dscp}) {
      if (url.isEmpty || !url.startsWith('http')) return;
      if (!seenInFloor.add(url)) return;
      items.add(
        ThreadImageItem(
          url: url,
          lou: lou,
          pid: reply.pid,
          authorId: reply.authorId,
          authorName: authorName,
          postDateTimestamp: reply.postDateTimestamp,
          postDate: reply.postDate,
          dscp: dscp ?? attDscpByUrl[url],
        ),
      );
    }

    final body = _stripQuotesForImageScan(reply.content);
    for (final m in _noImgTagRegex.allMatches(body)) {
      addImage(
        normalizeThreadNoImgUrl(
          m.group(1) ?? '',
          postDateTimestamp: reply.postDateTimestamp,
          baseUrl: baseUrl,
        ),
      );
    }
    for (final m in _imgTagRegex.allMatches(body)) {
      addImage(
        normalizeThreadAttachmentUrl(m.group(1) ?? '', baseUrl: baseUrl),
      );
    }
    for (final album in _albumTagRegex.allMatches(body)) {
      final inner = album.group(1) ?? '';
      for (final u in _albumUrlRegex.allMatches(inner)) {
        addImage(
          normalizeThreadAttachmentUrl(u.group(1) ?? '', baseUrl: baseUrl),
        );
      }
    }
    for (final m in _htmlImgRegex.allMatches(body)) {
      addImage(
        normalizeThreadAttachmentUrl(m.group(1) ?? '', baseUrl: baseUrl),
      );
    }
    for (final (url, dscp) in attUrls) {
      addImage(url, dscp: dscp);
    }
  }
  return items;
}

/// 从整帖多页数据中提取所有需要离线缓存的唯一图片 URL。
List<String> extractAllImageUrlsFromPages(
  Iterable<TopicDetailData> pages, {
  String baseUrl = 'https://bbs.nga.cn/',
}) {
  final seen = <String>{};
  final urls = <String>[];
  for (final page in pages) {
    final pageImages = extractImagesFromReplies(
      page.replyList.values,
      users: page.userList,
      baseUrl: baseUrl,
    );
    for (final item in pageImages) {
      if (seen.add(item.url)) {
        urls.add(item.url);
      }
    }
  }
  return urls;
}
