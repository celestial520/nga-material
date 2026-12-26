import 'dart:convert';

import 'package:html/dom.dart' as html_dom;
import 'package:html/parser.dart' as html_parser;
import 'package:html_unescape/html_unescape.dart';

import '../../core/code_utils.dart' as code_utils;
import '../models/topic.dart';
import '../models/topic_detail.dart';

/// Parser extracting [TopicDetailData] from NGA HTML pages (`read.php`).
///
/// 同时服务于桌面网页 HTML 回退与官方 App 签名通道（`__output=17`）返回的
/// UTF-8 HTML 包装。
class NgaHtmlTopicParser {
  static final _userInfoRegex = RegExp(
    r'commonui\.userInfo\.setAll\s*\(',
    caseSensitive: false,
  );
  static final _pageVarRegex = RegExp(
    r'var\s+__PAGE\s*=\s*(\{[^}]+\})',
    caseSensitive: false,
  );
  static final _fidRegex = RegExp(
    r"__CURRENT_FID\s*=\s*(?:parseInt\(\s*'(-?\d+)'|(-?\d+))",
  );
  static final _tidRegex = RegExp(
    r"__CURRENT_TID\s*=\s*(?:parseInt\(\s*'(\d+)'|(\d+))",
  );
  static final _postArgStartRegex = RegExp(r'commonui\.postArg\.proc\s*\(');
  static final _postContentIdRegex = RegExp(r'^postcontent(\d+)$');
  static final _postSubjectIdRegex = RegExp(r'^postsubject(\d+)$');
  static final _domIdIndexRegex = RegExp(r"postcontent(\d+)");
  static final _commentPosterRegex = RegExp(
    r"""id=['"]commentposterinfo_(\d+)['"]""",
  );
  static final _hotCommentPosterRegex = RegExp(
    r"""id=['"]commentposterinfo__(\d+)['"]""",
  );
  static final _replyTimeRegex = RegExp(
    r"""title=['"]reply time['"][^>]*>([^<]*)<""",
    caseSensitive: false,
  );

  // 投票数据：`__INFO.vote = '...'` / `vote = '...'` 或 `#votec0` 容器内的 data 属性。
  static final _voteJsVarRegex = RegExp(
    r"""(?:__INFO\s*\.\s*vote|pollvote|voteinfo)\s*=\s*['"]([^'"]+)['"]""",
    caseSensitive: false,
  );
  static final _voteContainerRegex = RegExp(
    r"""id=['"]votec0['"][^>]*?(?:data-vote|data)['"]?\s*[:=]\s*['"]([^'"]+)['"]""",
    caseSensitive: false,
  );

  // 附件对象键值：兼容单引号 / 双引号 / 无引号键名的 JS 字面量与标准 JSON。
  static final _attachUrlKeyRegex = RegExp(
    r"""(?:['"]?(?:attachurl|url)['"]?)\s*:\s*['"]([^'"]*)['"]""",
    caseSensitive: false,
  );
  static final _attachNameKeyRegex = RegExp(
    r"""(?:['"]?name['"]?)\s*:\s*['"]([^'"]*)['"]""",
    caseSensitive: false,
  );
  static final _attachTypeKeyRegex = RegExp(
    r"""(?:['"]?type['"]?)\s*:\s*['"]([^'"]*)['"]""",
    caseSensitive: false,
  );
  static final _attachSizeKeyRegex = RegExp(
    r"""(?:['"]?size['"]?)\s*:\s*['"]?(\d+)['"]?""",
    caseSensitive: false,
  );
  static final _attachDscpKeyRegex = RegExp(
    r"""(?:['"]?dscp['"]?)\s*:\s*['"]([^'"]*)['"]""",
    caseSensitive: false,
  );
  static final _unescape = HtmlUnescape();

  /// Parse an NGA `read.php` HTML document into [TopicDetailData], or null if invalid.
  static TopicDetailData? parseTopicHtml(
    String html, {
    int? tid,
    int page = 1,
  }) {
    if (html.isEmpty || !html.contains('postcontent')) return null;

    final document = html_parser.parse(html);
    final contentByIdx = <int, String>{};
    final subjectByIdx = <int, String>{};

    for (final el in document.querySelectorAll('[id^="postcontent"]')) {
      final m = _postContentIdRegex.firstMatch(el.id);
      if (m != null) {
        final idx = int.tryParse(m.group(1)!);
        if (idx != null) {
          for (final noise in el.querySelectorAll('script, style')) {
            noise.remove();
          }
          contentByIdx[idx] = el.innerHtml.trim();
        }
      }
    }
    for (final el in document.querySelectorAll('[id^="postsubject"]')) {
      final m = _postSubjectIdRegex.firstMatch(el.id);
      if (m != null) {
        final idx = int.tryParse(m.group(1)!);
        if (idx != null) {
          subjectByIdx[idx] = el.text.trim();
        }
      }
    }

    final usersPayload = _parseUsersPayload(html);
    final pageInfo = _parsePageInfo(html);
    final fid = _parseFirstInt(_fidRegex, html);
    final parsedTid = _parseFirstInt(_tidRegex, html) ?? tid;

    final navLinks = document
        .querySelectorAll('a.nav_link')
        .map((e) => e.text.trim())
        .where((s) => s.isNotEmpty)
        .toList();
    final subject = (subjectByIdx[0]?.isNotEmpty ?? false)
        ? subjectByIdx[0]!
        : (navLinks.isNotEmpty ? navLinks.last : '');
    final forumName = navLinks.length >= 2 ? navLinks[navLinks.length - 2] : null;

    final allPostArgs = _extractPostArgCalls(html);
    final replyMap = <String, Reply>{};
    final domIdxByLou = <int, int>{};

    for (final args in allPostArgs) {
      if (args.length < 16) continue;
      // 贴条/热评的 postArg 首参形如 `_123456`，解析失败必须跳过，
      // 否则会被当成 0 楼覆盖主楼层。
      final lou = int.tryParse(_stripQuotes(args[0]));
      if (lou == null) continue;
      final contentRef = args[3];
      final idxMatch = _domIdIndexRegex.firstMatch(contentRef);
      final idx = idxMatch != null ? int.tryParse(idxMatch.group(1)!) : lou;
      final domIdx = idx ?? lou;
      domIdxByLou[lou] = domIdx;
      final content = contentByIdx[domIdx] ?? '';
      final pid = int.tryParse(_stripQuotes(args[10])) ?? (lou == 0 ? 0 : null);
      final type = int.tryParse(_stripQuotes(args[11]));
      final authorId = int.tryParse(_stripQuotes(args[13]));
      final timestamp = int.tryParse(_stripQuotes(args[14]));
      // args[15] 的真实顺序为 recommend, score, score_2。
      final scoreParts = _stripQuotes(args[15]).split(',');
      final recommend =
          scoreParts.isNotEmpty ? int.tryParse(scoreParts[0]) : null;
      final score =
          scoreParts.length > 1 ? (int.tryParse(scoreParts[1]) ?? 0) : 0;
      final score2 =
          scoreParts.length > 2 ? int.tryParse(scoreParts[2]) : null;
      final alterInfo = args.length > 18 ? _stripQuotes(args[18]) : null;
      final replySubject = subjectByIdx[domIdx] ?? '';

      final reply = Reply(
        content: content,
        alterInfo: (alterInfo != null && alterInfo.isNotEmpty) ? alterInfo : null,
        tid: parsedTid,
        score: score,
        score2: score2,
        authorId: authorId,
        subject: replySubject,
        type: type,
        fid: fid,
        pid: pid,
        recommend: recommend,
        lou: lou,
        postDateTimestamp: timestamp,
        commentList: const [],
        attachmentList: _parseAttachments(html, domIdx),
      );
      replyMap['$lou'] = reply;
    }

    // 主楼投票：把解析出的投票串挂到 0 楼，供 PollCard 展示。
    final voteRaw = _parseVoteRaw(html);
    if (voteRaw != null) {
      final main = replyMap['0'];
      if (main != null) main.voteRaw = voteRaw;
    }

    if (replyMap.isEmpty) return null;

    for (final reply in replyMap.values) {
      final parentPid = reply.pid;
      if (parentPid == null) continue;
      final replyLou = reply.lou ?? 0;
      final comments = _parseComments(
        html,
        allPostArgs,
        document: document,
        parentPid: parentPid,
        lou: replyLou,
        domIdx: domIdxByLou[replyLou] ?? replyLou,
        tid: parsedTid,
        fid: fid,
      );
      if (comments.isNotEmpty) reply.commentList = comments;
    }

    final maxPage = pageInfo.maxPage;
    final perPage = pageInfo.perPage;
    final rows = maxPage * perPage;
    final firstAuthor = replyMap.values.firstOrNull?.authorId;
    final topic = Topic(
      tid: parsedTid,
      fid: fid,
      subject: subject,
      authorId: firstAuthor,
      parent: forumName != null ? TopicParent(forumName) : null,
    );

    return TopicDetailData(
      userList: usersPayload.users,
      replyList: replyMap,
      groupList: usersPayload.groups,
      medalList: usersPayload.medals,
      rows: rows < replyMap.length ? replyMap.length : rows,
      currentRows: replyMap.length,
      replyPageRows: perPage,
      topic: topic,
      hotReplies: _parseHotReplies(html),
    );
  }

  /// 从 HTML 提取主楼投票原始串。
  static String? _parseVoteRaw(String html) {
    var match = _voteJsVarRegex.firstMatch(html);
    match ??= _voteContainerRegex.firstMatch(html);
    final raw = match?.group(1);
    return (raw == null || raw.isEmpty) ? null : raw;
  }

  /// 解析 `ubbcode.attach.load('postattach$lou', ..., 'postcontent$lou', [...])` 附件数组。
  ///
  /// 真实 NGA 页面里的数组是 **JS 对象字面量**（单引号、键名无引号）：
  /// `[{url:'mon_202612/14/a.jpg', name:'a.jpg', type:'img', size:'123', dscp:''}]`，
  /// 严格 `json.decode` 必然失败，因此改为逐个 `{...}` 对象块做键值正则提取，
  /// 同时兼容标准双引号 JSON。
  static List<Attachment> _parseAttachments(String html, int lou) {
    final startToken = "ubbcode.attach.load('postattach$lou'";
    var start = html.indexOf(startToken);
    if (start < 0) {
      start = html.indexOf('ubbcode.attach.load("postattach$lou"');
    }
    if (start < 0) return const [];
    final contentToken = "postcontent$lou";
    final contentIdx = html.indexOf(contentToken, start);
    final arrayStart = contentIdx >= 0 ? contentIdx : start;
    final rawArray = _extractBalancedArray(html, arrayStart);
    if (rawArray == null || rawArray.isEmpty) return const [];

    final result = <Attachment>[];
    for (final block in _extractObjectBlocks(rawArray)) {
      final url = _matchJsString(block, _attachUrlKeyRegex);
      if (url == null || url.isEmpty) continue;
      result.add(
        Attachment(
          attachUrl: url,
          name: _matchJsString(block, _attachNameKeyRegex),
          type: _matchJsString(block, _attachTypeKeyRegex),
          size: int.tryParse(_matchJsString(block, _attachSizeKeyRegex) ?? ''),
          dscp: _matchJsString(block, _attachDscpKeyRegex),
          ext: _extensionFromUrl(url),
        ),
      );
    }
    return result;
  }

  /// 从 JS 数组字面量中逐个提取 `{...}` 对象块，字符串内的括号与转义符跳过。
  static List<String> _extractObjectBlocks(String raw) {
    final blocks = <String>[];
    var depth = 0;
    var start = -1;
    var inSingle = false;
    var inDouble = false;
    var escaped = false;
    for (var i = 0; i < raw.length; i++) {
      final c = raw.codeUnitAt(i);
      if (inSingle || inDouble) {
        if (escaped) {
          escaped = false;
        } else if (c == 0x5C) {
          escaped = true;
        } else if (inSingle && c == 0x27) {
          inSingle = false;
        } else if (inDouble && c == 0x22) {
          inDouble = false;
        }
        continue;
      }
      if (c == 0x27) {
        inSingle = true;
      } else if (c == 0x22) {
        inDouble = true;
      } else if (c == 0x7B) {
        if (depth == 0) start = i;
        depth++;
      } else if (c == 0x7D) {
        if (depth > 0) {
          depth--;
          if (depth == 0 && start >= 0) {
            blocks.add(raw.substring(start, i + 1));
            start = -1;
          }
        }
      }
    }
    return blocks;
  }

  static String? _matchJsString(String block, RegExp pattern) {
    final m = pattern.firstMatch(block);
    final value = m?.group(1);
    return (value == null || value.isEmpty) ? null : value;
  }

  /// 从 `[` 起提取括号平衡的数组字面量，字符串内的括号不参与计数。
  static String? _extractBalancedArray(String html, int start) {
    final begin = html.indexOf('[', start);
    if (begin < 0) return null;
    var depth = 0;
    var inSingle = false;
    var inDouble = false;
    var escaped = false;
    for (var i = begin; i < html.length; i++) {
      final c = html.codeUnitAt(i);
      if (inSingle || inDouble) {
        if (escaped) {
          escaped = false;
        } else if (c == 0x5C) {
          escaped = true;
        } else if (inSingle && c == 0x27) {
          inSingle = false;
        } else if (inDouble && c == 0x22) {
          inDouble = false;
        }
        continue;
      }
      if (c == 0x27) {
        inSingle = true;
      } else if (c == 0x22) {
        inDouble = true;
      } else if (c == 0x5B) {
        depth++;
      } else if (c == 0x5D) {
        depth--;
        if (depth == 0) return html.substring(begin, i + 1);
      }
    }
    return null;
  }

  static String? _extensionFromUrl(String url) {
    var path = url;
    final query = path.indexOf('?');
    if (query >= 0) path = path.substring(0, query);
    final slash = path.lastIndexOf('/');
    final name = slash >= 0 ? path.substring(slash + 1) : path;
    final dot = name.lastIndexOf('.');
    if (dot <= 0 || dot + 1 >= name.length) return null;
    return name.substring(dot + 1);
  }

  /// 解析某一楼层下方的贴条（楼中楼评论）。
  static List<Reply> _parseComments(
    String html,
    List<List<String>> allPostArgs, {
    required html_dom.Document document,
    required int parentPid,
    required int lou,
    required int domIdx,
    int? tid,
    int? fid,
  }) {
    final domContainer = document.getElementById('comment_for_$parentPid');
    final String segment;
    if (domContainer != null) {
      segment = domContainer.innerHtml;
    } else {
      final startIdx = html.indexOf('comment_for_$parentPid');
      if (startIdx < 0) return const [];
      // 兜底边界：取最近的 postsign / 下一个 comment_for_ / 下一个 postcontent，避免跨楼串入贴条。
      var endIdx = html.length;
      for (final marker in [
        "id='postsign$domIdx'",
        'id="postsign$domIdx"',
        "id='postsign$lou'",
        'id="postsign$lou"',
        'comment_for_',
        'id=\'postcontent',
        'id="postcontent',
      ]) {
        final searchFrom = marker == 'comment_for_' ? startIdx + 12 : startIdx;
        final pos = html.indexOf(marker, searchFrom);
        if (pos >= 0 && pos < endIdx) endIdx = pos;
      }
      segment = html.substring(startIdx, endIdx);
    }

    final cpids = <int>[];
    for (final m in _commentPosterRegex.allMatches(segment)) {
      final cpid = int.tryParse(m.group(1)!);
      if (cpid != null && !cpids.contains(cpid)) cpids.add(cpid);
    }
    if (cpids.isEmpty) return const [];

    final result = <Reply>[];
    for (final cpid in cpids) {
      final domComment = document.getElementById('postcomment_$cpid');
      final content = domComment != null
          ? _unescape.convert(domComment.innerHtml).trim()
          : _extractCommentContent(segment, cpid);
      if (content.isEmpty) continue;
      final replyTime = _extractCommentTime(segment, cpid);

      List<String>? arg;
      for (final candidate in allPostArgs) {
        if (candidate.isNotEmpty &&
            _stripQuotes(candidate[0]) == '_$cpid') {
          arg = candidate;
          break;
        }
      }

      int? authorId;
      int? timestamp;
      int? recommend;
      var score = 0;
      int? score2;
      if (arg != null && arg.length > 15) {
        authorId = int.tryParse(_stripQuotes(arg[13]));
        timestamp = int.tryParse(_stripQuotes(arg[14]));
        final parts = _stripQuotes(arg[15]).split(',');
        recommend = parts.isNotEmpty ? int.tryParse(parts[0]) : null;
        score = parts.length > 1 ? (int.tryParse(parts[1]) ?? 0) : 0;
        score2 = parts.length > 2 ? int.tryParse(parts[2]) : null;
      }

      result.add(
        Reply(
          content: content,
          tid: tid,
          score: score,
          score2: score2,
          postDate: replyTime,
          authorId: authorId,
          type: 1,
          fid: fid,
          pid: cpid,
          recommend: recommend,
          postDateTimestamp: timestamp,
          commentList: const [],
          attachmentList: const [],
        ),
      );
    }
    return result;
  }

  static String _extractCommentContent(String segment, int cpid) {
    var idx = segment.indexOf("id='postcomment_$cpid'");
    if (idx < 0) idx = segment.indexOf('id="postcomment_$cpid"');
    if (idx < 0) return '';
    final gt = segment.indexOf('>', idx);
    if (gt < 0) return '';
    final closeSpan = segment.indexOf('</span>', gt);
    final closeDiv = segment.indexOf('</div>', gt);
    int end;
    if (closeSpan < 0) {
      end = closeDiv;
    } else if (closeDiv < 0) {
      end = closeSpan;
    } else {
      end = closeSpan < closeDiv ? closeSpan : closeDiv;
    }
    if (end < 0) {
      end = (gt + 400).clamp(0, segment.length);
    }
    final raw = segment.substring(gt + 1, end);
    return _unescape.convert(raw).trim();
  }

  static String? _extractCommentTime(String segment, int cpid) {
    final idx = segment.indexOf('commentInfo_$cpid');
    if (idx < 0) return null;
    final end = (idx + 400).clamp(0, segment.length);
    final chunk = segment.substring(idx, end);
    final match = _replyTimeRegex.firstMatch(chunk);
    final text = match?.group(1)?.trim();
    return (text == null || text.isEmpty) ? null : text;
  }

  /// 提取页面顶部热评的 pid 列表（去重）。
  static List<int> _parseHotReplies(String html) {
    final result = <int>[];
    for (final m in _hotCommentPosterRegex.allMatches(html)) {
      final pid = int.tryParse(m.group(1)!);
      if (pid != null && !result.contains(pid)) result.add(pid);
    }
    return result;
  }

  static TopicUsersPayload _parseUsersPayload(String html) {
    final m = _userInfoRegex.firstMatch(html);
    if (m == null) return const TopicUsersPayload();
    final rawObj = code_utils.extractOuterJsonObject(html.substring(m.end));
    final sanitized = code_utils.fixUnquotedJsonKeys(
      code_utils.stripTrailingJsonCommas(
        code_utils.sanitizeJsonControlChars(rawObj),
      ),
    );
    try {
      final decoded = json.decode(sanitized);
      if (decoded is Map) {
        return TopicUsersPayload.fromJson(
          Map<String, dynamic>.from(decoded),
          lenient: true,
        );
      }
    } catch (_) {}
    return const TopicUsersPayload();
  }

  static ({int maxPage, int currentPage, int perPage}) _parsePageInfo(
    String html,
  ) {
    final m = _pageVarRegex.firstMatch(html);
    if (m == null) return (maxPage: 1, currentPage: 1, perPage: 20);
    final raw = m.group(1)!;
    final maxM = RegExp(r'\b1\s*:\s*(\d+)').firstMatch(raw);
    final curM = RegExp(r'\b2\s*:\s*(\d+)').firstMatch(raw);
    final perM = RegExp(r'\b3\s*:\s*(\d+)').firstMatch(raw);
    return (
      maxPage: (int.tryParse(maxM?.group(1) ?? '') ?? 1).clamp(1, 9999),
      currentPage: (int.tryParse(curM?.group(1) ?? '') ?? 1).clamp(1, 9999),
      perPage: (int.tryParse(perM?.group(1) ?? '') ?? 20).clamp(1, 100),
    );
  }

  static int? _parseFirstInt(RegExp pattern, String html) {
    final m = pattern.firstMatch(html);
    if (m == null) return null;
    return int.tryParse(m.group(1) ?? m.group(2) ?? '');
  }

  static List<List<String>> _extractPostArgCalls(String html) {
    final result = <List<String>>[];
    for (final m in _postArgStartRegex.allMatches(html)) {
      var i = m.end;
      var depth = 1;
      var inSingle = false;
      var inDouble = false;
      var escaped = false;
      final args = <String>[];
      var argStart = i;

      while (i < html.length && depth > 0) {
        final c = html.codeUnitAt(i);
        if (inSingle || inDouble) {
          if (escaped) {
            escaped = false;
          } else if (c == 0x5C) {
            escaped = true;
          } else if (inSingle && c == 0x27) {
            inSingle = false;
          } else if (inDouble && c == 0x22) {
            inDouble = false;
          }
          i++;
          continue;
        }
        if (c == 0x27) {
          inSingle = true;
        } else if (c == 0x22) {
          inDouble = true;
        } else if (c == 0x28 || c == 0x7B || c == 0x5B) {
          depth++;
        } else if (c == 0x29 || c == 0x7D || c == 0x5D) {
          depth--;
          if (depth == 0) {
            args.add(html.substring(argStart, i).trim());
            break;
          }
        } else if (c == 0x2C && depth == 1) {
          args.add(html.substring(argStart, i).trim());
          argStart = i + 1;
        }
        i++;
      }
      if (args.isNotEmpty) result.add(args);
    }
    return result;
  }

  static String _stripQuotes(String raw) {
    final t = raw.trim();
    if (t.length >= 2 &&
        ((t.startsWith("'") && t.endsWith("'")) ||
            (t.startsWith('"') && t.endsWith('"')))) {
      return t.substring(1, t.length - 1);
    }
    return t;
  }
}
