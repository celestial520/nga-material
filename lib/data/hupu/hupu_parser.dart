import 'dart:convert';

import 'package:html/parser.dart' as html_parser;
import 'package:html_unescape/html_unescape.dart';

import 'hupu_models.dart';

/// 虎扑公开接口与 SSR 页面解析器。
///
/// 兼容三层数据提取策略，避免虎扑某一路 SSR 结构调整时直接失效：
/// 1. Next.js `<script id="__NEXT_DATA__">` JSON（`m.hupu.com` / 移动端 UA）
/// 2. `window.$$data = {...}` 桌面端 SSR JSON（`bbs.hupu.com`）
/// 3. 标准 HTML DOM 兜底提取
class HupuParser {
  HupuParser._();

  static final HtmlUnescape _unescape = HtmlUnescape();

  static final RegExp _nextDataRe = RegExp(
    r'<script[^>]*id=["\x27]__NEXT_DATA__["\x27][^>]*>([\s\S]*?)</script>',
    caseSensitive: false,
  );
  static final RegExp _tidFromUrlRe = RegExp(r'/(\d+)(?:-\d+)?\.html');
  static final RegExp _htmlTagRe = RegExp(r'<[^>]+>');
  static final RegExp _scriptStyleRe = RegExp(
    r'<(script|style)\b[^>]*>[\s\S]*?</\1>',
    caseSensitive: false,
  );
  static final RegExp _imgTagRe = RegExp(r'<img\b[^>]*>', caseSensitive: false);
  static final RegExp _lazyAttrRe = RegExp(
    r'''(?<![\w-])(?:data-original|data-origin|data-src)\s*=\s*(?:"([^"]+)"|'([^']+)')''',
    caseSensitive: false,
  );
  static final RegExp _srcAttrRe = RegExp(
    r'''(?<![\w-])src\s*=\s*(?:"[^"]*"|'[^']*')''',
    caseSensitive: false,
  );
  static final RegExp _protoRelSrcRe = RegExp(
    r'''(src|href)=(["'])//''',
    caseSensitive: false,
  );

  /// 提取页面内 `<script id="__NEXT_DATA__">` JSON 对象。
  static Map<String, dynamic>? extractNextData(String html) {
    final match = _nextDataRe.firstMatch(html);
    if (match == null) return null;
    final raw = match.group(1)?.trim();
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      return decoded is Map<String, dynamic> ? decoded : null;
    } catch (_) {
      return null;
    }
  }

  /// 提取页面内 `window.$$data = {...}` JSON 对象（使用大括号平衡扫描，避免正则误截断）。
  static Map<String, dynamic>? extractWindowData(String html) {
    const marker = r'window.$$data';
    final markerIdx = html.indexOf(marker);
    if (markerIdx < 0) return null;
    final braceStart = html.indexOf('{', markerIdx);
    if (braceStart < 0) return null;

    var depth = 0;
    var inString = false;
    var quoteChar = 0;
    var escaped = false;

    for (var i = braceStart; i < html.length; i++) {
      final c = html.codeUnitAt(i);
      if (inString) {
        if (escaped) {
          escaped = false;
        } else if (c == 92) {
          // '\'
          escaped = true;
        } else if (c == quoteChar) {
          inString = false;
        }
        continue;
      }
      if (c == 34 || c == 39) {
        inString = true;
        quoteChar = c;
      } else if (c == 123) {
        // '{'
        depth++;
      } else if (c == 125) {
        // '}'
        depth--;
        if (depth == 0) {
          final slice = html.substring(braceStart, i + 1);
          try {
            final decoded = jsonDecode(slice);
            return decoded is Map<String, dynamic> ? decoded : null;
          } catch (_) {
            return null;
          }
        }
      }
    }
    return null;
  }

  /// 解析虎扑版块帖子列表页面。
  static HupuTopicListPage parseBoardTopics(
    String html, {
    required String boardSlug,
    String? boardName,
    int page = 1,
  }) {
    final nextData = extractNextData(html);
    if (nextData != null) {
      final rawList = _findThreadListInJson(nextData);
      if (rawList.isNotEmpty) {
        final topics = _mapThreadList(
          rawList,
          defaultBoardSlug: boardSlug,
          defaultBoardName: boardName,
        );
        if (topics.isNotEmpty) {
          return HupuTopicListPage(
            topics: topics,
            page: page,
            hasMore: topics.length >= 10,
          );
        }
      }
    }

    final winData = extractWindowData(html);
    if (winData != null) {
      final rawList = _findThreadListInJson(winData);
      if (rawList.isNotEmpty) {
        final topics = _mapThreadList(
          rawList,
          defaultBoardSlug: boardSlug,
          defaultBoardName: boardName,
        );
        if (topics.isNotEmpty) {
          return HupuTopicListPage(
            topics: topics,
            page: page,
            hasMore: topics.length >= 10,
          );
        }
      }
    }

    // HTML DOM 兜底解析
    final domTopics = _parseTopicsFromDom(
      html,
      defaultBoardSlug: boardSlug,
      defaultBoardName: boardName,
    );
    return HupuTopicListPage(
      topics: domTopics,
      page: page,
      hasMore: domTopics.length >= 10,
    );
  }

  /// 解析虎扑搜索页面（`bbs.hupu.com/search?q=...` 或 `m.hupu.com/search?q=...`）。
  static HupuTopicListPage parseSearchHtml(
    String html, {
    int page = 1,
  }) {
    final nextData = extractNextData(html);
    if (nextData != null) {
      final rawList = _findThreadListInJson(nextData);
      if (rawList.isNotEmpty) {
        final topics = _mapThreadList(rawList);
        if (topics.isNotEmpty) {
          return HupuTopicListPage(
            topics: topics,
            page: page,
            hasMore: topics.length >= 10,
          );
        }
      }
    }

    final winData = extractWindowData(html);
    if (winData != null) {
      final rawList = _findThreadListInJson(winData);
      if (rawList.isNotEmpty) {
        final topics = _mapThreadList(rawList);
        if (topics.isNotEmpty) {
          return HupuTopicListPage(
            topics: topics,
            page: page,
            hasMore: topics.length >= 10,
          );
        }
      }
    }

    final domTopics = _parseTopicsFromDom(html);
    return HupuTopicListPage(
      topics: domTopics,
      page: page,
      hasMore: domTopics.length >= 10,
    );
  }

  /// 解析 `GET https://bbs.hupu.com/api/v2/threads?tid=...` JSON 响应。
  static HupuTopicDetail? parseThreadApiJson(
    Map<String, dynamic> json, {
    required String tid,
    int page = 1,
  }) {
    final data = _asMap(json['data']) ?? json;
    final threadMap =
        _asMap(data['thread']) ??
        _asMap(data['detail']) ??
        _asMap(data['topic']) ??
        (data.containsKey('title') || data.containsKey('content') ? data : null);

    if (threadMap == null) return null;

    final title = _cleanPlainTitle(
      _readString(threadMap, const ['title', 'subject', 'threadTitle']),
    );
    final contentRaw = _readString(
      threadMap,
      const ['content', 'body', 'html', 'contentHtml'],
    );
    final videos = _extractVideos(data, threadMap, contentRaw);
    if (title.isEmpty && contentRaw.isEmpty && videos.isEmpty) return null;

    final authorObj =
        _asMap(threadMap['author']) ??
        _asMap(threadMap['user']) ??
        _asMap(threadMap['userInfo']) ??
        _asMap(threadMap['user_info']);
    final author = _readString(
      threadMap,
      const [
        'puname',
        'username',
        'userName',
        'authorName',
        'author_name',
        'user_name',
        'nickname',
        'nickName',
        'uname',
      ],
    ).ifEmpty(
      () => _readString(
        authorObj,
        const [
          'puname',
          'username',
          'userName',
          'nickname',
          'nickName',
          'name',
          'uname',
        ],
      ),
    );
    final authorAvatar = _normalizeUrl(
      _readString(threadMap, const ['userImg', 'avatar', 'header']).ifEmpty(
        () => _readString(authorObj, const ['header', 'avatar', 'userImg']),
      ),
    );
    final opUid = _readString(
      threadMap,
      const ['puid', 'uid', 'authorId', 'euid'],
    ).ifEmpty(
      () => _readString(authorObj, const ['puid', 'uid', 'id', 'euid']),
    );

    final lightsObj = _asMap(data['lights']) ?? _asMap(data['lightReplies']);
    final repliesObj = _asMap(data['replies']) ?? _asMap(data['reply']);
    final lightsRaw =
        _asList(data['lights']) ??
        _asList(lightsObj?['list']) ??
        _asList(data['lightReplies']) ??
        _asList(threadMap['lights']) ??
        const [];
    final repliesRaw =
        _asList(data['replies']) ??
        _asList(repliesObj?['list']) ??
        _asList(data['list']) ??
        _asList(data['posts']) ??
        _asList(threadMap['replies']) ??
        const [];

    final lights = _mapReplies(
      lightsRaw,
      opUid: opUid,
      opName: author,
      page: page,
    );
    final replies = _mapReplies(
      repliesRaw,
      opUid: opUid,
      opName: author,
      page: page,
    );

    final repliesCount = _readInt(
      threadMap,
      const ['replies', 'replyNum', 'replyCount', 'repliesCount'],
    );
    final totalPage = _readInt(
      data,
      const ['totalPage', 'allPage', 'pageCount', 'maxPage'],
    );
    final repliesTotalPage = _readInt(
      repliesObj,
      const ['total', 'totalPage', 'allPage', 'pageCount', 'maxPage'],
    );
    final resolvedTotalPage = totalPage > 0 ? totalPage : repliesTotalPage;
    final computedMaxPage = resolvedTotalPage > 0
        ? resolvedTotalPage
        : (repliesCount > 0 ? ((repliesCount + 19) ~/ 20).clamp(1, 9999) : 1);

    final normalizedContent = normalizeHupuHtml(contentRaw);
    final topicInfo = _asMap(threadMap['topic']) ?? _asMap(data['topic']);

    return HupuTopicDetail(
      tid: _readString(threadMap, const ['tid', 'id']).ifEmpty(() => tid),
      title: title.isNotEmpty ? title : '虎扑帖子 #$tid',
      author: author.isNotEmpty ? author : '虎扑JRs',
      authorAvatar: authorAvatar.isEmpty ? null : authorAvatar,
      ipLocation: _sanitizeIpLocation(
        _readString(
          threadMap,
          const ['ipLocation', 'ip_location', 'location'],
        ),
      ),
      boardSlug: _readString(
        topicInfo,
        const ['slug', 'url', 'topicId'],
      ).nullIfEmpty,
      boardName: _readString(
        threadMap,
        const ['topicName', 'forumName', 'boardName'],
      ).ifEmpty(() => _readString(topicInfo, const ['name', 'title'])).nullIfEmpty,
      timeText: _formatTimeField(
        threadMap,
        const ['createTimeFormat', 'createdAtFormat', 'createTime', 'createdAt', 'time'],
      ),
      contentHtml: normalizedContent,
      plainText: extractPlainText(normalizedContent),
      imageUrls: extractImageUrls(normalizedContent),
      repliesCount: repliesCount > 0 ? repliesCount : replies.length,
      lightsCount: _readInt(
        threadMap,
        const ['allLightCount', 'all_light_count', 'lights', 'lightCount', 'recommendNum', 'recs'],
      ),
      page: page,
      maxPage: computedMaxPage,
      lights: lights,
      replies: replies,
      videos: videos,
    );
  }

  /// 解析 `m.hupu.com/bbs/{tid}.html` 或 `bbs.hupu.com/{tid}.html` SSR 页面。
  static HupuTopicDetail? parseThreadHtml(
    String html, {
    required String tid,
    int page = 1,
  }) {
    final nextData = extractNextData(html);
    if (nextData != null) {
      final pageProps = _asMap(_asMap(nextData['props'])?['pageProps']);
      if (pageProps != null) {
        final detail = _asMap(pageProps['detail']) ?? pageProps;
        final combined = <String, dynamic>{
          ...pageProps,
          ...detail,
        };
        final parsed = parseThreadApiJson(combined, tid: tid, page: page);
        if (parsed != null) return parsed;
      }
    }

    final winData = extractWindowData(html);
    if (winData != null) {
      final parsed = parseThreadApiJson(winData, tid: tid, page: page);
      if (parsed != null) return parsed;
    }

    return null;
  }

  /// 规范化虎扑 HTML，确保图片懒加载、`//` 协议相对链接和 `<center class="hupu-img">`
  /// 能被 `NgaHtml` 正常渲染并支持点击全屏缩放与长按复制。
  static String normalizeHupuHtml(String rawHtml) {
    if (rawHtml.trim().isEmpty) return '';
    var out = rawHtml.replaceAll(_scriptStyleRe, '');
    // 把懒加载的 data-original / data-origin / data-src 补为 src（避免误伤 data-thumb-src 等属性）
    out = out.replaceAllMapped(_imgTagRe, (m) {
      final tag = m.group(0) ?? '';
      final lazyMatch = _lazyAttrRe.firstMatch(tag);
      if (lazyMatch == null) return tag;
      final url = (lazyMatch.group(1) ?? lazyMatch.group(2) ?? '').trim();
      if (url.isEmpty) return tag;
      final safeUrl = _normalizeUrl(url).replaceAll('"', '%22');
      final normalized = 'src="$safeUrl"';
      if (_srcAttrRe.hasMatch(tag)) {
        return tag.replaceFirst(_srcAttrRe, normalized);
      }
      if (tag.endsWith('/>')) {
        return '${tag.substring(0, tag.length - 2)} $normalized />';
      }
      return '${tag.substring(0, tag.length - 1)} $normalized>';
    });
    out = out.replaceAllMapped(_protoRelSrcRe, (m) {
      final attr = m.group(1) ?? 'src';
      final quote = m.group(2) ?? '"';
      return '$attr=${quote}https://';
    });
    return out.trim();
  }

  /// 提取虎扑 HTML 正文/回复的纯文本，用于一键复制到剪贴板。
  static String extractPlainText(String html) {
    if (html.trim().isEmpty) return '';
    var text = html.replaceAll(_scriptStyleRe, '');
    text = text.replaceAll(
      RegExp(r'<(?:br|BR)\s*/?>|</p>|</div>|</li>'),
      '\n',
    );
    text = text.replaceAll(_htmlTagRe, '');
    text = _unescape.convert(text);
    text = text.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    text = text.replaceAll(RegExp(r'\n{3,}'), '\n\n');
    return text.trim();
  }

  // ---------------------------------------------------------------------------
  // 内部辅助函数
  // ---------------------------------------------------------------------------

  static List<dynamic> _findThreadListInJson(Map<String, dynamic> root) {
    final candidates = <List<dynamic>?>[
      _asList(_getPath(root, const ['props', 'pageProps', 'threads'])),
      _asList(_getPath(root, const ['props', 'pageProps', 'list'])),
      _asList(_getPath(root, const ['props', 'pageProps', 'data', 'list'])),
      _asList(_getPath(root, const ['props', 'pageProps', 'data', 'threads'])),
      _asList(_getPath(root, const ['props', 'pageProps', 'topic', 'threads'])),
      _asList(_getPath(root, const ['props', 'pageProps', 'searchResult', 'list'])),
      _asList(_getPath(root, const ['props', 'pageProps', 'result', 'list'])),
      _asList(_getPath(root, const ['topic', 'threads'])),
      _asList(_getPath(root, const ['pageData', 'threads'])),
      _asList(_getPath(root, const ['data', 'list'])),
      _asList(_getPath(root, const ['threads'])),
      _asList(_getPath(root, const ['list'])),
    ];

    for (final list in candidates) {
      if (list != null && list.isNotEmpty && _looksLikeThreadList(list)) {
        return list;
      }
    }

    // 兜底广度优先查找第一个像帖子数组的列表
    final queue = <dynamic>[root];
    var visited = 0;
    while (queue.isNotEmpty && visited < 80) {
      visited++;
      final current = queue.removeAt(0);
      if (current is List) {
        if (current.isNotEmpty && _looksLikeThreadList(current)) {
          return current;
        }
      } else if (current is Map) {
        for (final value in current.values) {
          if (value is Map || value is List) {
            queue.add(value);
          }
        }
      }
    }
    return const [];
  }

  static bool _looksLikeThreadList(List<dynamic> list) {
    for (final item in list.take(3)) {
      if (item is Map) {
        final hasTitle =
            item.containsKey('title') || item.containsKey('subject');
        final hasId =
            item.containsKey('tid') ||
            item.containsKey('id') ||
            item.containsKey('url');
        if (hasTitle && hasId) return true;
      }
    }
    return false;
  }

  static List<HupuTopic> _mapThreadList(
    List<dynamic> rawList, {
    String? defaultBoardSlug,
    String? defaultBoardName,
  }) {
    final result = <HupuTopic>[];
    final seenTids = <String>{};

    for (final item in rawList) {
      final map = _asMap(item);
      if (map == null) continue;
      final url = _normalizeUrl(_readString(map, const ['url', 'link']));
      var tid = _readString(map, const ['tid', 'threadId', 'id']);
      if (tid.isEmpty && url.isNotEmpty) {
        tid = _tidFromUrlRe.firstMatch(url)?.group(1) ?? '';
      }
      if (tid.isEmpty || !seenTids.add(tid)) continue;

      final title = _cleanPlainTitle(
        _readString(map, const ['title', 'subject', 'threadTitle']),
      );
      if (title.isEmpty) continue;

      final authorObj = _asMap(map['author']) ?? _asMap(map['user']);
      final author = _readString(
        map,
        const ['puname', 'username', 'userName', 'authorName', 'author', 'nickname'],
      ).ifEmpty(
        () => _readString(
          authorObj,
          const ['puname', 'username', 'userName', 'nickname', 'name'],
        ),
      );

      final topicObj = _asMap(map['topic']);
      final boardName = _readString(
        map,
        const ['topicName', 'forumName', 'boardName', 'zoneName'],
      )
          .ifEmpty(() => _readString(topicObj, const ['name', 'title']))
          .ifEmpty(() => defaultBoardName ?? '');

      final replies = _readInt(
        map,
        const ['replies', 'replyNum', 'replyCount', 'repliesCount'],
      );
      final lights = _readInt(
        map,
        const ['allLightCount', 'all_light_count', 'lights', 'lightCount', 'recommendNum', 'recs'],
      );
      final ts = _readTimestampSeconds(
        map,
        const ['lastReplyTime', 'postTime', 'createTime', 'createdAt', 'time'],
      );
      final timeText = _formatTimeField(
        map,
        const ['time', 'createTimeFormat', 'lastReplyTimeFormat', 'createdAt'],
      );
      final pics = _asList(map['pics']) ?? _asList(map['images']);
      final hasImage =
          (pics != null && pics.isNotEmpty) ||
          _readInt(map, const ['hasPic', 'picNum', 'imageCount']) > 0;

      result.add(
        HupuTopic(
          tid: tid,
          title: title,
          author: author.isNotEmpty ? author : '虎扑JRs',
          boardSlug: defaultBoardSlug,
          boardName: boardName.isEmpty ? null : boardName,
          replies: replies,
          lights: lights,
          timeText: timeText,
          postTimestamp: ts,
          hasImage: hasImage,
          isTop: map['isTop'] == true || map['is_top'] == 1,
          url: url.isNotEmpty ? url : 'https://bbs.hupu.com/$tid.html',
        ),
      );
    }
    return result;
  }

  static List<HupuTopic> _parseTopicsFromDom(
    String html, {
    String? defaultBoardSlug,
    String? defaultBoardName,
  }) {
    final doc = html_parser.parse(html);
    final anchors = doc.querySelectorAll('a[href]');
    final result = <HupuTopic>[];
    final seenTids = <String>{};

    for (final a in anchors) {
      final href = a.attributes['href']?.trim() ?? '';
      final match = _tidFromUrlRe.firstMatch(href);
      if (match == null) continue;
      final tid = match.group(1)!;
      if (!seenTids.add(tid)) continue;

      final title = _cleanPlainTitle(a.text);
      if (title.length < 2) continue;

      final container = a.parent?.parent ?? a.parent;
      final row = container?.parent ?? container;
      final containerText = row?.text ?? container?.text ?? '';
      final authEl = row?.querySelector('.post-auth') ??
          container?.querySelector('.post-auth');
      final authorText = _cleanPlainTitle(authEl?.text ?? '');
      final timeEl = row?.querySelector('.post-time') ??
          container?.querySelector('.post-time');
      final timeText = _cleanPlainTitle(timeEl?.text ?? '');
      final datumEl = row?.querySelector('.post-datum') ??
          container?.querySelector('.post-datum');

      var replies = 0;
      if (datumEl != null) {
        final slashMatch = RegExp(r'(\d+)\s*/\s*\d+').firstMatch(
          datumEl.text,
        );
        if (slashMatch != null) {
          replies = int.tryParse(slashMatch.group(1) ?? '') ?? 0;
        }
      }
      if (replies == 0) {
        final repliesMatch = RegExp(r'(\d+)\s*(?:回复|评论)').firstMatch(
          containerText,
        );
        replies = int.tryParse(repliesMatch?.group(1) ?? '') ?? 0;
      }

      result.add(
        HupuTopic(
          tid: tid,
          title: title,
          author: authorText.isNotEmpty ? authorText : '虎扑JRs',
          boardSlug: defaultBoardSlug,
          boardName: defaultBoardName,
          replies: replies,
          timeText: timeText.isNotEmpty ? timeText : null,
          url: href.startsWith('http') ? href : 'https://bbs.hupu.com/$tid.html',
        ),
      );
    }
    return result;
  }

  static List<HupuReply> _mapReplies(
    List<dynamic> rawList, {
    required String opUid,
    required String opName,
    int page = 1,
  }) {
    final list = <HupuReply>[];
    for (var i = 0; i < rawList.length; i++) {
      final map = _asMap(rawList[i]);
      if (map == null) continue;
      final pid = _readString(
        map,
        const ['pid', 'id', 'replyId', 'reply_id', 'post_id'],
      ).ifEmpty(() => 'r_${page}_$i');
      final authorObj =
          _asMap(map['author']) ??
          _asMap(map['user']) ??
          _asMap(map['userInfo']) ??
          _asMap(map['user_info']);
      final author = _readString(
        map,
        const [
          'puname',
          'username',
          'userName',
          'authorName',
          'author_name',
          'user_name',
          'nickname',
          'nickName',
          'uname',
        ],
      ).ifEmpty(
        () => _readString(
          authorObj,
          const [
            'puname',
            'username',
            'userName',
            'nickname',
            'nickName',
            'name',
            'uname',
          ],
        ),
      );
      final uid = _readString(
        map,
        const ['puid', 'uid', 'authorId', 'euid'],
      ).ifEmpty(
        () => _readString(authorObj, const ['puid', 'uid', 'id', 'euid']),
      );
      final avatar = _normalizeUrl(
        _readString(map, const ['userImg', 'avatar', 'header']).ifEmpty(
          () => _readString(authorObj, const ['header', 'avatar', 'userImg']),
        ),
      );
      final contentRaw = _readString(
        map,
        const ['content', 'body', 'html', 'contentHtml'],
      );
      if (contentRaw.trim().isEmpty) continue;

      final quoteList = _asList(map['quote']) ?? _asList(map['quote_data']);
      final quoteMap =
          _asMap(map['quote']) ??
          _asMap(map['quote_data']) ??
          _asMap(map['quoteInfo']) ??
          _asMap(map['quote_info']) ??
          _asMap(map['quoteReply']) ??
          _asMap(map['parentReply']) ??
          (quoteList != null && quoteList.isNotEmpty
              ? _asMap(quoteList.first)
              : null);
      final quoteUserObj =
          _asMap(quoteMap?['userInfo']) ??
          _asMap(quoteMap?['user_info']) ??
          _asMap(quoteMap?['author']) ??
          _asMap(quoteMap?['user']);
      final quotePid = _readString(
        quoteMap,
        const ['pid', 'id', 'replyId', 'reply_id', 'quotePid', 'quote_pid'],
      ).ifEmpty(
        () => _readString(
          map,
          const [
            'quotePid',
            'quote_pid',
            'quoteId',
            'quote_id',
            'parentId',
            'parent_id',
            'parent_pid',
            'replyPid',
            'reply_pid',
          ],
        ),
      ).nullIfEmpty;
      final quoteFloorVal = _readInt(
        quoteMap,
        const ['floor', 'lou', 'quoteFloor', 'quote_floor'],
      );
      final quoteAuthorRaw = _readString(
        quoteMap,
        const [
          'puname',
          'username',
          'userName',
          'author',
          'author_name',
          'user_name',
          'nickname',
          'nickName',
        ],
      ).ifEmpty(
        () => _readString(
          quoteUserObj,
          const ['puname', 'username', 'userName', 'nickname', 'nickName', 'name'],
        ),
      );
      final quoteAuthorCandidate = quoteAuthorRaw.ifEmpty(() {
        final hdr = _readString(quoteMap, const ['header']);
        final lower = hdr.toLowerCase();
        if (lower.startsWith('http://') ||
            lower.startsWith('https://') ||
            lower.startsWith('//')) {
          return '';
        }
        return hdr;
      });
      final quoteAuthor = quoteAuthorCandidate.nullIfEmpty;
      final quoteContent = normalizeHupuHtml(
        _readString(quoteMap, const ['content', 'body', 'html', 'text']),
      ).nullIfEmpty;

      final floorVal = _readInt(map, const ['floor', 'lou']);
      final isOp =
          map['isOp'] == true ||
          map['isAuthor'] == true ||
          (opUid.isNotEmpty && uid == opUid) ||
          (opName.isNotEmpty && author == opName);

      final normalizedReplyHtml = normalizeHupuHtml(contentRaw);
      list.add(
        HupuReply(
          pid: pid,
          floor: floorVal > 0 ? floorVal : null,
          author: author.isNotEmpty ? author : '虎扑JRs',
          authorAvatar: avatar.isEmpty ? null : avatar,
          ipLocation: _sanitizeIpLocation(
            _readString(
              map,
              const ['ipLocation', 'ip_location', 'location'],
            ),
          ),
          timeText: _formatTimeField(
            map,
            const ['createTimeFormat', 'createdAtFormat', 'time', 'createTime', 'createdAt'],
          ),
          contentHtml: normalizedReplyHtml,
          plainText: extractPlainText(normalizedReplyHtml),
          imageUrls: extractImageUrls(normalizedReplyHtml),
          lights: _readInt(
            map,
            const [
              'allLightCount',
              'all_light_count',
              'lightCount',
              'lights',
              'light_count',
              'praiseNum',
              'recommendNum',
              'recs',
            ],
          ),
          isOp: isOp,
          quotePid: quotePid,
          quoteFloor: quoteFloorVal > 0 ? quoteFloorVal : null,
          quoteAuthor: quoteAuthor,
          quoteContentHtml: quoteContent,
        ),
      );
    }
    return list;
  }

  /// 过滤掉虎扑 `attr` 等 PHP 序列化串或异常长串，只保留干净的地域名称。
  static String? _sanitizeIpLocation(String raw) {
    final s = raw.trim();
    if (s.isEmpty || s.length > 16) return null;
    if (s.contains('{') ||
        s.contains('}') ||
        s.contains(';') ||
        s.contains(':') ||
        s.contains('"')) {
      return null;
    }
    return s;
  }

  /// 解析虎扑登录态接口或 SSR 页面中用户已关注的版块（专区）列表。
  static List<HupuBoard> parseFollowedBoards(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return const [];

    Map<String, dynamic>? root;
    if (trimmed.startsWith('{')) {
      try {
        final decoded = jsonDecode(trimmed);
        if (decoded is Map<String, dynamic>) root = decoded;
      } catch (_) {}
    } else {
      root = extractNextData(trimmed) ?? extractWindowData(trimmed);
    }
    if (root == null) return const [];

    const followKeys = {
      'mytopic',
      'mytopics',
      'followtopic',
      'followtopics',
      'myfollow',
      'myfollows',
      'followlist',
      'userfollows',
      'collectedtopics',
      'myboards',
      'myforums',
      'followforums',
      'subscribe',
      'subscribelist',
    };

    final foundLists = <List<dynamic>>[];
    final queue = <dynamic>[root];
    var visited = 0;
    while (queue.isNotEmpty && visited < 120) {
      visited++;
      final current = queue.removeAt(0);
      if (current is Map) {
        for (final entry in current.entries) {
          final k = '${entry.key}'.toLowerCase();
          final v = entry.value;
          if (v is List && v.isNotEmpty && followKeys.contains(k)) {
            foundLists.add(v);
          } else if (v is Map || v is List) {
            queue.add(v);
          }
        }
      } else if (current is List) {
        for (final item in current.take(20)) {
          if (item is Map || item is List) {
            queue.add(item);
          }
        }
      }
    }

    final presetBySlug = {for (final b in kHupuDefaultBoards) b.slug: b};
    final seen = <String>{};
    final result = <HupuBoard>[];

    for (final list in foundLists) {
      for (final item in list) {
        final map = _asMap(item);
        if (map == null) continue;
        final rawUrl = _readString(map, const ['url', 'link', 'href', 'path']);
        var slug = _readString(map, const ['slug', 'ename', 'enName', 'boardSlug']);
        if (slug.isEmpty && rawUrl.isNotEmpty) {
          final uri = Uri.tryParse(rawUrl);
          final segs = (uri?.pathSegments ?? rawUrl.split('/'))
              .where((s) => s.trim().isNotEmpty)
              .toList();
          if (segs.isNotEmpty) {
            final last = segs.last;
            if (!last.endsWith('.html')) {
              slug = last;
            }
          }
        }
        if (slug.isEmpty) {
          slug = _readString(map, const ['topicId', 'fid', 'id']);
        }
        slug = normalizeHupuBoardSlug(slug);
        if (slug.isEmpty || !seen.add(slug)) continue;

        final name = _cleanPlainTitle(
          _readString(map, const ['name', 'topicName', 'title', 'forumName']),
        );
        final preset = presetBySlug[slug];
        if (preset != null) {
          result.add(preset);
        } else if (name.isNotEmpty) {
          result.add(
            HupuBoard(
              slug: slug,
              name: name,
              category: '我的关注',
              description: 'bbs.hupu.com/$slug',
            ),
          );
        }
      }
    }
    return dedupeHupuBoards(result);
  }

  /// 解析虎扑全站导航接口（`api/v2/nav`）或社区首页 SSR/DOM 中的完整版块目录。
  static List<HupuBoard> parseBoardDirectory(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return const [];

    const reservedSlugs = {
      'search',
      'my',
      'login',
      'logout',
      'register',
      'user',
      'users',
      'api',
      'app',
      'download',
      'static',
      'passport',
      'news',
      'about',
      'help',
      'feedback',
      'protocol',
      'privacy',
      'bbs',
      'home',
      'index',
    };

    final presetBySlug = {for (final b in kHupuDefaultBoards) b.slug: b};
    final seen = <String>{};
    final result = <HupuBoard>[];

    void tryAdd({
      required String rawSlug,
      required String rawName,
      required String category,
    }) {
      final cleanSlug = normalizeHupuBoardSlug(rawSlug);
      if (cleanSlug.isEmpty ||
          cleanSlug.length > 36 ||
          cleanSlug.endsWith('.html') ||
          reservedSlugs.contains(cleanSlug) ||
          !RegExp(r'^[a-z0-9][a-z0-9_-]*$').hasMatch(cleanSlug)) {
        return;
      }
      final name = _cleanPlainTitle(rawName);
      if (name.length < 2 || name.length > 18) return;
      if (!seen.add(cleanSlug)) return;

      final preset = presetBySlug[cleanSlug];
      if (preset != null) {
        result.add(preset);
        return;
      }
      final cleanCat = normalizeHupuBoardCategory(_cleanPlainTitle(category));
      result.add(
        HupuBoard(
          slug: cleanSlug,
          name: name,
          category: cleanCat,
          description: 'bbs.hupu.com/$cleanSlug',
        ),
      );
    }

    String extractSlugFromMap(Map<String, dynamic> map) {
      final direct = _readString(map, const ['slug', 'ename', 'enName', 'boardSlug']);
      if (direct.isNotEmpty) return direct;
      final url = _readString(map, const ['url', 'link', 'href', 'path']);
      if (url.isNotEmpty) {
        final uri = Uri.tryParse(url);
        if (uri != null &&
            (uri.host.isEmpty || isHupuHost(uri.host)) &&
            uri.pathSegments.isNotEmpty) {
          final segs = uri.pathSegments.where((s) => s.trim().isNotEmpty).toList();
          if (segs.length == 1 && !segs.first.endsWith('.html')) {
            return segs.first;
          }
          if (segs.length == 2 && segs.first == 'bbs' && !segs.last.endsWith('.html')) {
            return segs.last;
          }
        }
      }
      return '';
    }

    Map<String, dynamic>? root;
    if (trimmed.startsWith('{')) {
      try {
        final decoded = jsonDecode(trimmed);
        if (decoded is Map<String, dynamic>) root = decoded;
      } catch (_) {}
    } else {
      root = extractNextData(trimmed) ?? extractWindowData(trimmed);
    }

    if (root != null) {
      void walk(dynamic node, String currentCat, int depth) {
        if (depth > 8) return;
        if (node is List) {
          for (final item in node) {
            walk(item, currentCat, depth + 1);
          }
          return;
        }
        if (node is Map) {
          final map = _asMap(node);
          if (map == null) return;
          final nodeName = _readString(
            map,
            const ['name', 'title', 'topicName', 'forumName', 'categoryName'],
          );
          final childLists = <dynamic>[
            map['children'],
            map['subList'],
            map['list'],
            map['topics'],
            map['forums'],
            map['boards'],
            map['items'],
            map['nav'],
            map['data'],
          ];
          final hasChildList = childLists.any((c) => c is List && c.isNotEmpty);

          final slug = extractSlugFromMap(map);
          if (slug.isNotEmpty && nodeName.isNotEmpty) {
            tryAdd(rawSlug: slug, rawName: nodeName, category: currentCat);
          }

          final nextCat =
              (hasChildList && nodeName.length >= 2 && nodeName.length <= 12)
              ? nodeName
              : currentCat;
          for (final entry in map.entries) {
            final v = entry.value;
            if (v is Map || v is List) {
              walk(v, nextCat, depth + 1);
            }
          }
        }
      }

      walk(root, '更多版块', 0);
    }

    // HTML DOM 导航兜底（抓取 bbs.hupu.com 顶栏/侧边栏版块链接）
    if (!trimmed.startsWith('{')) {
      final doc = html_parser.parse(trimmed);
      for (final a in doc.querySelectorAll('a[href]')) {
        final href = a.attributes['href']?.trim() ?? '';
        if (href.isEmpty || href.contains('.html') || href.startsWith('#')) {
          continue;
        }
        final uri = Uri.tryParse(href);
        if (uri == null) continue;
        if (uri.host.isNotEmpty && !isHupuHost(uri.host)) continue;
        final segs = uri.pathSegments.where((s) => s.trim().isNotEmpty).toList();
        String slug = '';
        if (segs.length == 1) {
          slug = segs.first;
        } else if (segs.length == 2 && segs.first == 'bbs') {
          slug = segs.last;
        }
        if (slug.isEmpty) continue;
        tryAdd(rawSlug: slug, rawName: a.text, category: '更多版块');
      }
    }

    return dedupeHupuBoards(result, normalizeCategory: true);
  }

  /// 从虎扑接口 JSON 与正文 `<video>` / `<source>` 标签提取去重后的视频信息。
  static List<HupuVideoInfo> _extractVideos(
    Map<String, dynamic> data,
    Map<String, dynamic> threadMap,
    String rawHtml,
  ) {
    final videos = <HupuVideoInfo>[];
    final seen = <String>{};

    bool isValidHttp(String url) =>
        url.startsWith('http://') || url.startsWith('https://');

    int? parseDuration(dynamic raw) {
      if (raw is num) {
        final secs = raw.round();
        return secs > 0 ? secs : null;
      }
      final text = raw?.toString().trim() ?? '';
      if (text.isEmpty) return null;
      final direct = int.tryParse(text);
      if (direct != null) return direct > 0 ? direct : null;
      final parts = text.split(':');
      if (parts.length == 2 || parts.length == 3) {
        var total = 0;
        for (final p in parts) {
          final v = int.tryParse(p.trim());
          if (v == null || v < 0) return null;
          total = total * 60 + v;
        }
        return total > 0 ? total : null;
      }
      return null;
    }

    void addVideo({
      required String rawUrl,
      String? rawCover,
      String? title,
      int? durationSeconds,
    }) {
      final url = _normalizeUrl(rawUrl);
      if (!isValidHttp(url) || !seen.add(url)) return;
      final cover = rawCover != null ? _normalizeUrl(rawCover) : '';
      final cleanTitle = title?.trim() ?? '';
      videos.add(
        HupuVideoInfo(
          url: url,
          coverUrl: isValidHttp(cover) ? cover : null,
          title: cleanTitle.isNotEmpty ? cleanTitle : null,
          durationSeconds: durationSeconds,
        ),
      );
    }

    void inspect(dynamic node) {
      if (node == null) return;
      if (node is String) {
        addVideo(rawUrl: node);
        return;
      }
      if (node is List) {
        for (final item in node) {
          inspect(item);
        }
        return;
      }
      final map = _asMap(node);
      if (map == null) return;
      final url = _readString(map, const [
        'url',
        'playUrl',
        'play_url',
        'videoUrl',
        'video_url',
        'src',
        'mp4',
        'hdUrl',
        'sdUrl',
        'streamUrl',
        'link',
      ]);
      final cover = _readString(map, const [
        'cover',
        'coverUrl',
        'cover_url',
        'img',
        'image',
        'poster',
        'pic',
        'thumb',
        'thumbnail',
      ]);
      final title = _readString(map, const ['title', 'name', 'desc']);
      final duration = parseDuration(
        map['duration'] ??
            map['videoDuration'] ??
            map['timeLength'] ??
            map['length'],
      );
      if (url.isNotEmpty) {
        addVideo(
          rawUrl: url,
          rawCover: cover.isNotEmpty ? cover : null,
          title: title.isNotEmpty ? title : null,
          durationSeconds: duration,
        );
      }
      // 兼容嵌套数组（例如 video.list / video.playList）
      inspect(map['list']);
      inspect(map['playList']);
    }

    const keys = [
      'video',
      'videoInfo',
      'video_info',
      'videoData',
      'videos',
    ];
    for (final k in keys) {
      inspect(threadMap[k]);
      inspect(data[k]);
    }

    if (rawHtml.toLowerCase().contains('<video')) {
      final doc = html_parser.parseFragment(rawHtml);
      for (final videoEl in doc.querySelectorAll('video')) {
        final poster = videoEl.attributes['poster'];
        final directSrc =
            videoEl.attributes['src'] ?? videoEl.attributes['data-src'] ?? '';
        if (directSrc.isNotEmpty) {
          addVideo(rawUrl: directSrc, rawCover: poster);
        }
        for (final sourceEl in videoEl.querySelectorAll('source')) {
          final src =
              sourceEl.attributes['src'] ??
              sourceEl.attributes['data-src'] ??
              '';
          if (src.isNotEmpty) {
            addVideo(rawUrl: src, rawCover: poster);
          }
        }
      }
    }

    return videos;
  }

  /// 从虎扑 HTML 正文中提取去重后的图片链接列表（供全贴图集与大图预览使用）。
  static List<String> extractImageUrls(String html) {
    if (html.trim().isEmpty) return const [];
    final doc = html_parser.parseFragment(html);
    final seen = <String>{};
    final urls = <String>[];
    for (final img in doc.querySelectorAll('img')) {
      final raw =
          img.attributes['src'] ??
          img.attributes['data-original'] ??
          img.attributes['data-origin'] ??
          img.attributes['data-src'] ??
          '';
      final normalized = _normalizeUrl(raw);
      if (normalized.isEmpty) continue;
      if (!normalized.startsWith('http://') && !normalized.startsWith('https://')) {
        continue;
      }
      if (seen.add(normalized)) {
        urls.add(normalized);
      }
    }
    return urls;
  }

  static String _cleanPlainTitle(String raw) {
    if (raw.isEmpty) return '';
    return _unescape
        .convert(raw.replaceAll(_htmlTagRe, ''))
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  static String _normalizeUrl(String url) {
    final trimmed = url.trim();
    if (trimmed.isEmpty) return '';
    if (trimmed.startsWith('//')) return 'https:$trimmed';
    return trimmed;
  }

  static dynamic _getPath(Map<String, dynamic> root, List<String> path) {
    dynamic current = root;
    for (final segment in path) {
      if (current is Map<String, dynamic>) {
        current = current[segment];
      } else if (current is Map) {
        current = current[segment];
      } else {
        return null;
      }
      if (current == null) return null;
    }
    return current;
  }

  static Map<String, dynamic>? _asMap(dynamic value) {
    if (value is Map<String, dynamic>) return value;
    if (value is Map) {
      return value.map((k, v) => MapEntry('$k', v));
    }
    return null;
  }

  static List<dynamic>? _asList(dynamic value) {
    return value is List ? value : null;
  }

  static String _readString(Map<String, dynamic>? map, List<String> keys) {
    if (map == null) return '';
    for (final key in keys) {
      final value = map[key];
      if (value is String && value.trim().isNotEmpty) {
        return value.trim();
      }
      if (value is num) {
        return '$value';
      }
    }
    return '';
  }

  static int _readInt(Map<String, dynamic>? map, List<String> keys) {
    if (map == null) return 0;
    for (final key in keys) {
      final value = map[key];
      if (value is int) return value;
      if (value is num) return value.toInt();
      if (value is String) {
        final parsed = int.tryParse(value.trim());
        if (parsed != null) return parsed;
      }
    }
    return 0;
  }

  static int? _readTimestampSeconds(
    Map<String, dynamic>? map,
    List<String> keys,
  ) {
    if (map == null) return null;
    for (final key in keys) {
      final value = map[key];
      if (value is num && value > 1000000000) {
        final v = value.toInt();
        return v > 1000000000000 ? v ~/ 1000 : v;
      }
      if (value is String) {
        final trimmed = value.trim();
        final numeric = int.tryParse(trimmed);
        if (numeric != null && numeric > 1000000000) {
          return numeric > 1000000000000 ? numeric ~/ 1000 : numeric;
        }
        final dt = DateTime.tryParse(trimmed.replaceAll('/', '-'));
        if (dt != null) {
          return dt.millisecondsSinceEpoch ~/ 1000;
        }
      }
    }
    return null;
  }

  static String? _formatTimeField(
    Map<String, dynamic>? map,
    List<String> keys,
  ) {
    if (map == null) return null;
    for (final key in keys) {
      final value = map[key];
      if (value is String && value.trim().isNotEmpty) {
        final trimmed = value.trim();
        final numeric = int.tryParse(trimmed);
        if (numeric != null && numeric > 1000000000) {
          return _formatEpoch(numeric);
        }
        return trimmed;
      }
      if (value is num && value > 1000000000) {
        return _formatEpoch(value.toInt());
      }
    }
    return null;
  }

  static String _formatEpoch(int raw) {
    final ms = raw > 1000000000000 ? raw : raw * 1000;
    final dt = DateTime.fromMillisecondsSinceEpoch(ms);
    String two(int n) => n < 10 ? '0$n' : '$n';
    return '${dt.year}-${two(dt.month)}-${two(dt.day)} ${two(dt.hour)}:${two(dt.minute)}';
  }
}

extension on String {
  String ifEmpty(String Function() fallback) => isEmpty ? fallback() : this;
  String? get nullIfEmpty => isEmpty ? null : this;
}
