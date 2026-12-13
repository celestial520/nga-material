import 'dart:convert';

import 'package:html/parser.dart' as html_parser;

import '../../core/code_utils.dart' as code_utils;
import '../models/topic.dart';
import '../models/topic_detail.dart';

/// Fallback parser extracting [TopicDetailData] from desktop NGA HTML pages (`read.php`).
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

  /// Parse a desktop NGA `read.php` HTML document into [TopicDetailData], or null if invalid.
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

    final replyMap = <String, Reply>{};
    for (final args in _extractPostArgCalls(html)) {
      if (args.length < 15) continue;
      final lou = int.tryParse(_stripQuotes(args[0])) ?? 0;
      final contentRef = args[3];
      final idxMatch = _domIdIndexRegex.firstMatch(contentRef);
      final idx = idxMatch != null ? int.tryParse(idxMatch.group(1)!) : lou;
      final content = (idx != null ? contentByIdx[idx] : null) ?? '';
      final pid = int.tryParse(_stripQuotes(args[10])) ?? (lou == 0 ? 0 : null);
      final type = int.tryParse(_stripQuotes(args[11]));
      final authorId = int.tryParse(_stripQuotes(args[13]));
      final timestamp = int.tryParse(_stripQuotes(args[14]));
      final scoreParts = _stripQuotes(args[15]).split(',');
      final score = scoreParts.isNotEmpty
          ? (int.tryParse(scoreParts[0]) ?? 0)
          : 0;
      final recommend = scoreParts.length > 1
          ? int.tryParse(scoreParts[1])
          : null;
      final score2 = scoreParts.length > 2
          ? int.tryParse(scoreParts[2])
          : null;
      final alterInfo = args.length > 18 ? _stripQuotes(args[18]) : null;
      final replySubject = idx != null ? (subjectByIdx[idx] ?? '') : '';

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
        attachmentList: const [],
      );
      replyMap['$lou'] = reply;
    }

    if (replyMap.isEmpty) return null;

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
      hotReplies: const [],
    );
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
