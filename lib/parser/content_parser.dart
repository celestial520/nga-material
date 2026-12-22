import 'dart:math';

import '../core/code_utils.dart' as code_utils;
import '../core/dice_roller.dart';
import '../core/name_utils.dart';
import '../core/nga_crypt.dart';
import '../core/nga_domains.dart';
import '../data/repositories/emoticon_repository.dart';

class NgaContentParser {
  static const quoteSnippetMaxLength = 250;

  static final _quoteBlockRegex = RegExp(
    r'\[quote\][\s\S]*?\[/quote\]',
    caseSensitive: false,
  );
  static final _strayQuoteTagRegex = RegExp(
    r'\[/?quote\]',
    caseSensitive: false,
  );
  static final _replyToLineRegex = RegExp(
    r'^(?:\s|<br\s*/?>)*\[b\]Reply to \[(?:pid=\d+,\d+,\d+\](?:Reply|Topic)\[/pid|tid=\d+\]Topic\[/tid)\] Post by .+?\[/b\](?:\s|<br\s*/?>)*',
    caseSensitive: false,
  );
  static final _unclosedPostByHeaderRegex = RegExp(
    r'^(?:\s|<br\s*/?>)*\[(?:pid=\d+,\d+,\d+\](?:Reply|Topic)\[/pid|tid=\d+\]Topic\[/tid)\] \[b\]Post by .+?\[/b\](?:\s|<br\s*/?>)*',
    caseSensitive: false,
  );
  static final _expandReplyToPidRegex = RegExp(
    r'\[b\]Reply to \[pid=(\d+),(\d+)?,(\d+)?\](?:Reply|Topic)\[/pid\] Post by (\[uid(?:=\d+)?\][\s\S]*?\[/uid\](?:\[color=gray\]\([\s\S]*?\)\[/color\])?(?:\s*\([\s\S]*?\))?)\[/b\]',
    caseSensitive: false,
  );
  static final _expandReplyToTidRegex = RegExp(
    r'\[b\]Reply to \[tid=(\d+)\]Topic\[/tid\] Post by (\[uid(?:=\d+)?\][\s\S]*?\[/uid\](?:\[color=gray\]\([\s\S]*?\)\[/color\])?(?:\s*\([\s\S]*?\))?)\[/b\]',
    caseSensitive: false,
  );
  static final _htmlScriptStyleRegex = RegExp(
    r'<(script|style)\b[^>]*>[\s\S]*?</\1>',
    caseSensitive: false,
  );
  static final _htmlCommentRegex = RegExp(r'<!--[\s\S]*?-->');
  static final _htmlBreakRegex = RegExp(
    r'<br\s*/?>|</(?:p|div|li|tr)>',
    caseSensitive: false,
  );
  static final _htmlTagStripRegex = RegExp(r'</?[a-zA-Z][^>]*>');
  static final _dictSnippetRegex = RegExp(
    r'\[dict\]\[[^\]\r\n]+\][\s\S]*?\[/dict\]',
    caseSensitive: false,
  );
  static final _collapseSnippetRegex = RegExp(
    r'\[collapse(?:=([^\]\r\n]*))?\][\s\S]*?\[/collapse\]',
    caseSensitive: false,
  );
  static final _cryptSnippetRegex = RegExp(
    r'\[crypt\][\s\S]*?\[/crypt\]',
    caseSensitive: false,
  );
  static final _diceSnippetRegex = RegExp(
    r'\[dice\][\s\S]*?\[/dice\]',
    caseSensitive: false,
  );
  static final _headlineSnippetRegex = RegExp(
    r'\[headline\][\s\S]*?\[/headline\]',
    caseSensitive: false,
  );
  static final _randomBlockSnippetRegex = RegExp(
    r'\[randomblock\][\s\S]*?\[/randomblock\]',
    caseSensitive: false,
  );
  static final _imgSnippetRegex = RegExp(
    r'\[(?:noimg|img-?\d{0,3})\][\s\S]*?\[/(?:noimg|img)\]',
    caseSensitive: false,
  );
  static final _attachSnippetRegex = RegExp(
    r'\[attach\][\s\S]*?\[/attach\]',
    caseSensitive: false,
  );
  static final _flashSnippetRegex = RegExp(
    r'\[(flash|media)(?:=[a-z]*)?\][\s\S]*?\[/\1\]',
    caseSensitive: false,
  );
  static final _urlWithTitleSnippetRegex = RegExp(
    r'\[url=[^\]]*\]([\s\S]*?)\[/url\]',
    caseSensitive: false,
  );
  static final _urlSnippetRegex = RegExp(
    r'\[url\][\s\S]*?\[/url\]',
    caseSensitive: false,
  );
  static final _uidSnippetRegex = RegExp(
    r'\[uid(?:=[^\]]*)?\]([\s\S]*?)\[/uid\]',
    caseSensitive: false,
  );
  static final _atSnippetRegex = RegExp(r'\[@([^\]\r\n]+)\]');
  static final _redundantBbCodeRegex = RegExp(
    r'\[/?(?:b|i|u|del|sup|sub|h|l|r|list(?:=[^\]]*)?|color(?:=[^\]]*)?|size(?:=[^\]]*)?|font(?:=[^\]]*)?|align(?:=[^\]]*)?|table|tr(?:=[^\]]*)?|td(?:=[^\]]*)?|album(?:=[^\]]*)?)\]|\[\*\]',
    caseSensitive: false,
  );
  static final _signatureSepRegex = RegExp(r'\n?={6,}[\s\S]*$');
  static final _deviceTailRegex = RegExp(
    r'(?:\n|\s)*(?:[-—]{2,}\s*(?:来自|发自|Sent from)[^\n]*|发自我的[^\n]*)$',
    caseSensitive: false,
  );

  static Map<int, String> buildQuoteBodyCache(
    Iterable<({int? pid, String content})> posts,
  ) {
    final map = <int, String>{};
    for (final post in posts) {
      final pid = post.pid;
      if (pid == null) continue;
      final snippet = extractQuoteSnippet(post.content);
      if (snippet.isNotEmpty) map.putIfAbsent(pid, () => snippet);
    }
    return map;
  }

  /// 提取用于「引用回复」与「引用卡片正文」的干净摘要，过滤嵌套引用、
  /// HTML 残留、Reply-to 头部、小尾巴、签名与冗余标签。
  static String extractQuoteSnippet(String content) {
    if (content.isEmpty) return '';
    var text = code_utils.unescapeHtml(content);
    text = text
        .replaceAll(_htmlScriptStyleRegex, '')
        .replaceAll(_htmlCommentRegex, '')
        .replaceAll(_htmlBreakRegex, '\n')
        .replaceAll(_htmlTagStripRegex, '')
        .replaceAll('\u00A0', ' ');

    for (var i = 0; i < 8; i++) {
      final next = text.replaceAll(_quoteBlockRegex, '');
      if (next == text) break;
      text = next;
    }
    text = text
        .replaceAll(_strayQuoteTagRegex, '')
        .replaceFirst(_replyToLineRegex, '')
        .replaceFirst(_unclosedPostByHeaderRegex, '')
        .replaceAll(_LesserNukeParser._tagRegex, '')
        .replaceAll(_dictSnippetRegex, '')
        .replaceAll(_headlineSnippetRegex, '')
        .replaceAll(_randomBlockSnippetRegex, '')
        .replaceAllMapped(_collapseSnippetRegex, (m) {
          final title = (m.group(1) ?? '').trim();
          return title.isEmpty ? '[折叠内容]' : '[折叠: $title]';
        })
        .replaceAll(_cryptSnippetRegex, '[加密内容]')
        .replaceAll(_diceSnippetRegex, '[骰子]')
        .replaceAll(_imgSnippetRegex, '[图片]')
        .replaceAll(_attachSnippetRegex, '[附件]')
        .replaceAll(_flashSnippetRegex, '[音视频]')
        .replaceAllMapped(_urlWithTitleSnippetRegex, (m) => m.group(1) ?? '')
        .replaceAll(_urlSnippetRegex, '[链接]')
        .replaceAllMapped(_uidSnippetRegex, (m) => m.group(1) ?? '')
        .replaceAllMapped(_atSnippetRegex, (m) => '@${m.group(1) ?? ''}')
        .replaceAll(_redundantBbCodeRegex, '');

    text = text
        .replaceAll('\r\n', '\n')
        .replaceFirst(_signatureSepRegex, '')
        .replaceFirst(_deviceTailRegex, '')
        .replaceAll(RegExp(r'[ \t]+\n'), '\n')
        .replaceAll(RegExp(r'\n{3,}'), '\n\n')
        .trim();

    if (text.length > quoteSnippetMaxLength) {
      var cut = quoteSnippetMaxLength;
      // 避免把 `[s:ac:xxx]` 表情标签从中间截断。
      final lastOpen = text.lastIndexOf('[s:', cut);
      if (lastOpen >= 0) {
        final close = text.indexOf(']', lastOpen);
        if (close < 0 || close >= cut) {
          cut = lastOpen;
        }
      }
      text = text.substring(0, cut).trimRight();
    }
    return text;
  }

  /// 提取用于「复制楼层内容」的完整纯文本（保留链接原文与折叠正文，剥离标签）。
  static String extractPlainText(String content) {
    if (content.isEmpty) return '';
    var text = code_utils.unescapeHtml(content);
    text = text
        .replaceAll(_htmlScriptStyleRegex, '')
        .replaceAll(_htmlCommentRegex, '')
        .replaceAll(_htmlBreakRegex, '\n')
        .replaceAll(_htmlTagStripRegex, '')
        .replaceAll('\u00A0', ' ');

    text = text
        .replaceAll(_LesserNukeParser._tagRegex, '')
        .replaceAll(_dictSnippetRegex, '')
        .replaceAll(_headlineSnippetRegex, '')
        .replaceAll(_randomBlockSnippetRegex, '')
        .replaceAllMapped(
          RegExp(r'\[collapse(?:=([^\]]*))?\](.*?)\[/collapse\]',
              caseSensitive: false, dotAll: true),
          (m) {
            final title = (m.group(1) ?? '').trim();
            final body = (m.group(2) ?? '').trim();
            if (title.isEmpty) return body;
            return body.isEmpty ? title : '$title\n$body';
          },
        )
        .replaceAllMapped(
          RegExp(r'\[url=([^\]]+)\](.*?)\[/url\]',
              caseSensitive: false, dotAll: true),
          (m) {
            final href = (m.group(1) ?? '').trim();
            final label = (m.group(2) ?? '').trim();
            if (label.isEmpty || label == href) return href;
            return '$label ($href)';
          },
        )
        .replaceAllMapped(
          RegExp(r'\[url\](.*?)\[/url\]', caseSensitive: false, dotAll: true),
          (m) => (m.group(1) ?? '').trim(),
        )
        .replaceAll(_imgSnippetRegex, '[图片]')
        .replaceAll(_attachSnippetRegex, '[附件]')
        .replaceAll(_flashSnippetRegex, '[音视频]')
        .replaceAllMapped(_uidSnippetRegex, (m) => m.group(1) ?? '')
        .replaceAllMapped(_atSnippetRegex, (m) => '@${m.group(1) ?? ''}')
        .replaceAll(_strayQuoteTagRegex, '')
        .replaceAll(_redundantBbCodeRegex, '')
        .replaceAll(RegExp(r'\[/?[a-zA-Z]+(?:=[^\]]*)?\]'), '');

    return text
        .replaceAll('\r\n', '\n')
        .replaceAll(RegExp(r'[ \t]+\n'), '\n')
        .replaceAll(RegExp(r'\n{3,}'), '\n\n')
        .trim();
  }

  static final _referencedPidRegex = RegExp(
    r'\[pid=(\d+),\d*,\d*\]',
    caseSensitive: false,
  );

  /// 提取正文中引用到的目标 pid（用于生成卡片时补全未加载页的被引用楼层）。
  static Set<int> extractReferencedPids(String content) {
    if (content.isEmpty) return const {};
    final text = code_utils.unescapeHtml(content);
    final pids = <int>{};
    for (final m in _referencedPidRegex.allMatches(text)) {
      final pid = int.tryParse(m.group(1) ?? '');
      if (pid != null && pid > 0) pids.add(pid);
    }
    return pids;
  }

  static String expandReplyToWithCachedBody(
    String content,
    Map<int, String> quoteBodyByPid,
  ) {
    if (content.isEmpty ||
        quoteBodyByPid.isEmpty ||
        !content.contains('Reply to')) {
      return content;
    }
    var out = content.replaceAllMapped(_expandReplyToPidRegex, (m) {
      final pid = int.tryParse(m.group(1) ?? '');
      if (pid == null) return m.group(0)!;
      final body = quoteBodyByPid[pid];
      if (body == null || body.isEmpty) return m.group(0)!;
      final tid = m.group(2) ?? '';
      final flag = m.group(3) ?? '1';
      final postBy = m.group(4) ?? '';
      return '[quote][pid=$pid,$tid,$flag]Reply[/pid] [b]Post by $postBy:[/b]\n\n$body[/quote]';
    });
    final mainBody = quoteBodyByPid[0];
    if (mainBody != null && mainBody.isNotEmpty) {
      out = out.replaceAllMapped(_expandReplyToTidRegex, (m) {
        final tid = m.group(1) ?? '';
        final postBy = m.group(2) ?? '';
        return '[quote][tid=$tid]Topic[/tid] [b]Post by $postBy:[/b]\n\n$mainBody[/quote]';
      });
    }
    return out;
  }

  static String parse(
    String? content, {
    int? authorId,
    int? tid,
    int? pid,
    int? postDateTimestamp,
    Map<int, String>? quoteBodyByPid,
    String baseUrl = 'https://bbs.nga.cn/',
  }) {
    if (content == null || content.isEmpty) return '';

    var text = _LesserNukeParser().parse(code_utils.unescapeHtml(content));
    if (quoteBodyByPid != null && quoteBodyByPid.isNotEmpty) {
      text = expandReplyToWithCachedBody(text, quoteBodyByPid);
    }
    text = _ReplyParser().parse(text);
    if (authorId != null && tid != null && pid != null) {
      text = _DiceParser(authorId: authorId, tid: tid, pid: pid).parse(text);
    }
    text = _CryptParser(
      authorId: authorId,
      tid: tid,
      pid: pid,
      postDateTimestamp: postDateTimestamp,
    ).parse(text);
    text = _RandomBlockParser().parse(text);
    text = _AlbumParser().parse(text);
    text = _TableParser().parse(text);
    text = _HeadlineParser().parse(text);
    text = _ContentParser(
      postDateTimestamp: postDateTimestamp,
      baseUrl: baseUrl,
    ).parse(text);
    text = _EmoticonParser().parse(text);
    text = _DictionaryParser().parse(text);
    text = text.replaceAll('\r\n', '\n').replaceAll('\n', '<br/>');
    return text;
  }

  static final _leadingBlankRegex = RegExp(
    r'^(?:\s|&nbsp;|<br\s*/?>)+',
    caseSensitive: false,
  );

  /// 去掉贴条正文开头连续的空白、`\r\n`、`<br>`、`&nbsp;`，
  /// 避免每条贴条上方出现一大片留白。
  static String stripLeadingBlank(String text) {
    var result = text;
    for (var i = 0; i < 20; i++) {
      final next = result.replaceFirst(_leadingBlankRegex, '');
      if (next == result) break;
      result = next;
    }
    return result;
  }

  static String parseComment(
    String? content, {
    int? authorId,
    int? tid,
    int? pid,
    int? postDateTimestamp,
    String baseUrl = 'https://bbs.nga.cn/',
  }) {
    if (content == null || content.isEmpty) return '';
    var text = _LesserNukeParser().parse(code_utils.unescapeHtml(content));
    text = _CommentParser().parse(text);
    text = stripLeadingBlank(text);
    return parse(
      text,
      authorId: authorId,
      tid: tid,
      pid: pid,
      postDateTimestamp: postDateTimestamp,
      baseUrl: baseUrl,
    );
  }
}

class _RandomBlockParser {
  static final _regex = RegExp(
    r'\[randomblock\]([\s\S]*?)\[/randomblock\]',
    caseSensitive: false,
  );
  static final _random = Random();

  String parse(String content) {
    final matches = _regex.allMatches(content).toList();
    if (matches.isEmpty) return content;
    final selected = matches.length == 1 ? 0 : _random.nextInt(matches.length);
    final out = StringBuffer();
    var cursor = 0;
    for (var i = 0; i < matches.length; i++) {
      final m = matches[i];
      out.write(content.substring(cursor, m.start));
      if (i == selected) out.write(m.group(1) ?? '');
      cursor = m.end;
    }
    out.write(content.substring(cursor));
    return out.toString();
  }
}

class _LesserNukeParser {
  static final _openRegex = RegExp(
    r'^(?:\s|<br\s*/?>)*\[lessernuke(\d)?\]',
    caseSensitive: false,
  );
  static final _closeRegex = RegExp(
    r'\[/lessernuke\d?\](?:\s|<br\s*/?>)*$',
    caseSensitive: false,
  );
  static final _tagRegex = RegExp(r'\[/?lessernuke\d?\]', caseSensitive: false);

  String parse(String content) {
    if (!_tagRegex.hasMatch(content)) return content;
    final open = _openRegex.firstMatch(content);
    if (open == null) return content.replaceAll(_tagRegex, '');
    final body = content
        .substring(open.end)
        .replaceFirst(_closeRegex, '')
        .replaceAll(_tagRegex, '');
    final title = switch (open.group(1)) {
      '2' => '用户在主题中被处罚',
      '3' => '被锁定账号发布的内容无法查看',
      _ => '用户因此帖中的发言被处罚',
    };
    return "<collapse title='$title'>$body</collapse>";
  }
}

class _CryptParser {
  _CryptParser({this.authorId, this.tid, this.pid, this.postDateTimestamp});
  final int? authorId;
  final int? tid;
  final int? pid;
  final int? postDateTimestamp;

  static final _regex = RegExp(
    r'\[crypt\]([\s\S]*?)\[/crypt\]',
    caseSensitive: false,
  );

  String parse(String content) {
    return content.replaceAllMapped(_regex, (m) {
      final cipher = (m.group(1) ?? '').trim();
      if (!NgaCrypt.isValidCipher(cipher)) return '<nga_crypt></nga_crypt>';
      final buf = StringBuffer("<nga_crypt data='${NgaCrypt.toHex(cipher)}'");
      if (authorId != null) buf.write(" author='$authorId'");
      if (tid != null) buf.write(" tid='$tid'");
      if (pid != null) buf.write(" pid='$pid'");
      if (postDateTimestamp != null) buf.write(" date='$postDateTimestamp'");
      buf.write('></nga_crypt>');
      return buf.toString();
    });
  }
}

class _HeadlineParser {
  static final _regex = RegExp(
    r'(?:\s|<br\s*/?>)*\[headline\]([\s\S]*?)\[/headline\](?:\s|<br\s*/?>)*',
    caseSensitive: false,
  );
  static final _hltxt = RegExp(
    r'\[hltxt\]([\s\S]*?)\[/hltxt\]',
    caseSensitive: false,
  );

  String parse(String content) {
    final matches = _regex.allMatches(content).toList();
    if (matches.isEmpty) return content;
    final items = StringBuffer();
    for (final m in matches) {
      final item = (m.group(1) ?? '')
          .replaceAllMapped(_hltxt, (x) => '<b>${x.group(1)}</b>')
          .trim();
      if (item.isNotEmpty) items.write('<div>$item</div>');
    }
    final block = items.isEmpty ? '' : '<nga_headline>$items</nga_headline>';
    final out = StringBuffer();
    var cursor = 0;
    for (var i = 0; i < matches.length; i++) {
      out.write(content.substring(cursor, matches[i].start));
      if (i == 0) out.write(block);
      cursor = matches[i].end;
    }
    out.write(content.substring(cursor));
    return out.toString();
  }
}

class _AlbumParser {
  static final _albumRegex = RegExp(
    r'\[album(=([\s\S]*?)?)?\]([\s\S]*?)?\[/album\]',
    caseSensitive: false,
  );
  static final _urlRegex = RegExp(
    r'\[url\]([\s\S]*?)?\[/url\]',
    caseSensitive: false,
  );

  String parse(String content) {
    return content.replaceAllMapped(_albumRegex, (match) {
      final title = (match.group(2) ?? '').trim();
      final safeTitle = title.isEmpty ? '相册' : title;
      final value = (match.group(3) ?? '').replaceAllMapped(
        _urlRegex,
        (m) => '[img]${m.group(1) ?? ''}[/img]<br/>',
      );
      return "<album title='${_escapeAttr(safeTitle)}'>$value</album>";
    });
  }
}

class _TableParser {
  static final _tokenRegex = RegExp(
    r'\[(/?)(table|tr|td)((?:[\s=\d][^\]\[]*)?)\]',
    caseSensitive: false,
  );
  static final _optionWordRegex = RegExp(r'[a-zA-Z]+');
  static final _tdSpanAttrRegex = RegExp(
    r'(rowspan|colspan)\s*=?\s*(\d{1,2})',
    caseSensitive: false,
  );

  String parse(String content) {
    if (!_tokenRegex.hasMatch(content)) return content;
    final output = StringBuffer();
    final stack = <_TableState>[];
    var cursor = 0;

    void closeCell(_TableState t) {
      if (!t.cellOpen) return;
      output.write('</td>');
      t.cellOpen = false;
    }

    void closeRow(_TableState t) {
      closeCell(t);
      if (!t.rowOpen) return;
      output.write('</tr>');
      t.rowOpen = false;
    }

    void closeTable() {
      closeRow(stack.removeLast());
      output.write('</tbody></table></div>');
    }

    for (final m in _tokenRegex.allMatches(content)) {
      output.write(content.substring(cursor, m.start));
      cursor = m.end;
      final isClose = m.group(1)!.isNotEmpty;
      final tag = m.group(2)!.toLowerCase();
      final opts = m.group(3) ?? '';
      if (tag != 'table' && stack.isEmpty) {
        output.write(m.group(0));
        continue;
      }
      switch ((tag, isClose)) {
        case ('table', false):
          stack.add(_TableState());
          final noBorder = _hasOption(opts, 'noborder');
          output.write(
            noBorder
                ? "<div><table class='noborder'><tbody>"
                : '<div><table><tbody>',
          );
        case ('table', true):
          if (stack.isNotEmpty) closeTable();
        case ('tr', false):
          final t = stack.last;
          closeRow(t);
          output.write(_hasOption(opts, 'th') ? "<tr class='th'>" : '<tr>');
          t.rowOpen = true;
        case ('tr', true):
          closeRow(stack.last);
        case ('td', false):
          final t = stack.last;
          closeCell(t);
          if (!t.rowOpen) {
            output.write('<tr>');
            t.rowOpen = true;
          }
          final buf = StringBuffer('<td');
          for (final sm in _tdSpanAttrRegex.allMatches(opts)) {
            final v = int.tryParse(sm.group(2)!);
            if (v != null && v > 0) {
              buf.write(" ${sm.group(1)!.toLowerCase()}='$v'");
            }
          }
          buf.write('>');
          output.write(buf);
          t.cellOpen = true;
        case ('td', true):
          closeCell(stack.last);
      }
    }
    output.write(content.substring(cursor));
    while (stack.isNotEmpty) {
      closeTable();
    }
    return output.toString();
  }

  static bool _hasOption(String options, String name) => _optionWordRegex
      .allMatches(options)
      .any((m) => m.group(0)!.toLowerCase() == name);
}

class _TableState {
  bool rowOpen = false;
  bool cellOpen = false;
}

class _ReplyParser {
  static final _innermostQuoteRegex = RegExp(
    r'\[quote\]((?:(?!\[quote\])[\s\S])*?)\[/quote\]',
  );
  static final _nestedNgaQuoteRegex = RegExp(
    r'<nga_quote\b[^>]*>[\s\S]*?</nga_quote>',
    caseSensitive: false,
  );
  static final _leadingBreaksRegex = RegExp(r'^(?:\s|<br\s*/?>)*');
  static final _topicRegex = RegExp(
    r'\[tid=(\d+)?\]Topic\[/tid\] \[b\]Post by \[uid=(\d+)?\]([\s\S]*?)\[/uid\](?:\s*\(([\s\S]*?)\))?:?\[/b\]',
  );
  static final _replyRegex = RegExp(
    r'\[pid=(\d+)?,(\d+)?,(\d+)?\](?:Reply|Topic)\[/pid\] \[b\]Post by \[uid=(\d+)?\]([\s\S]*?)\[/uid\](?:\s*\(([\s\S]*?)\))?:?\[/b\]',
  );
  static final _anonyRegex = RegExp(
    r'\[pid=(\d+)?,(\d+)?,(\d+)?\](?:Reply|Topic)\[/pid\] \[b\]Post by \[uid\]#anony_([0-9a-zA-Z]*)\[/uid\]\[color=gray\]\((\d+)?楼\)\[/color\](?:\s*\(([\s\S]*?)\))?:?\[/b\]',
  );
  static final _replyTopicRegex = RegExp(
    r'\[b\]Reply to \[tid=(\d+)?\]Topic\[/tid\] Post by \[uid=(\d+)?\]([\s\S]*?)\[/uid\](?:\s*\(([\s\S]*?)\))?\[/b\]',
  );
  static final _replyPostRegex = RegExp(
    r'\[b\]Reply to \[pid=(\d+)?,(\d+)?,(\d+)?\](?:Reply|Topic)\[/pid\] Post by \[uid=(\d+)?\]([\s\S]*?)\[/uid\](?:\s*\(([\s\S]*?)\))?\[/b\]',
  );
  static final _anonyReplyTopicRegex = RegExp(
    r'\[b\]Reply to \[tid=(\d+)?\]Topic\[/tid\] Post by \[uid\]#anony_([0-9a-zA-Z]*)\[/uid\]\[color=gray\]\((\d+)?楼\)\[/color\](?:\s*\(([\s\S]*?)\))?\[/b\]',
  );
  static final _anonyReplyPostRegex = RegExp(
    r'\[b\]Reply to \[pid=(\d+)?,(\d+)?,(\d+)?\](?:Reply|Topic)\[/pid\] Post by \[uid\]#anony_([0-9a-zA-Z]*)\[/uid\]\[color=gray\]\((\d+)?楼\)\[/color\](?:\s*\(([\s\S]*?)\))?\[/b\]',
  );

  String parse(String content) {
    var result = content;
    for (var i = 0; i < 8; i++) {
      final before = result;
      result = result.replaceAllMapped(_innermostQuoteRegex, (m) {
        final converted = _convertQuoteBlock(m.group(1) ?? '');
        return converted ?? m.group(0)!;
      });
      if (result == before) break;
    }
    return result
        .replaceAllMapped(
          _topicRegex,
          (m) => _buildQuoteTag(
            tid: m.group(1),
            uid: m.group(2),
            author: m.group(3),
            date: m.group(4),
          ),
        )
        .replaceAllMapped(
          _replyRegex,
          (m) => _buildQuoteTag(
            pid: m.group(1),
            uid: m.group(4),
            author: m.group(5),
            date: m.group(6),
          ),
        )
        .replaceAllMapped(
          _anonyRegex,
          (m) => _buildQuoteTag(
            pid: m.group(1),
            author: getShowName('#anony_${m.group(4)}'),
            floor: '${m.group(5)}楼',
            date: m.group(6),
          ),
        )
        .replaceAllMapped(
          _replyTopicRegex,
          (m) => _buildQuoteTag(
            tid: m.group(1),
            uid: m.group(2),
            author: m.group(3),
            date: m.group(4),
          ),
        )
        .replaceAllMapped(
          _replyPostRegex,
          (m) => _buildQuoteTag(
            pid: m.group(1),
            uid: m.group(4),
            author: m.group(5),
            date: m.group(6),
          ),
        )
        .replaceAllMapped(
          _anonyReplyTopicRegex,
          (m) => _buildQuoteTag(
            tid: m.group(1),
            author: getShowName('#anony_${m.group(2)}'),
            floor: '${m.group(3)}楼',
            date: m.group(4),
          ),
        )
        .replaceAllMapped(
          _anonyReplyPostRegex,
          (m) => _buildQuoteTag(
            pid: m.group(1),
            author: getShowName('#anony_${m.group(4)}'),
            floor: '${m.group(5)}楼',
            date: m.group(6),
          ),
        );
  }

  static String? _convertQuoteBlock(String inner) {
    final trimmed = inner.replaceFirst(_leadingBreaksRegex, '');
    Match? m;
    String? pid, tid, uid, author, floor, date;
    if ((m = _replyRegex.matchAsPrefix(trimmed)) != null) {
      pid = m!.group(1);
      uid = m.group(4);
      author = m.group(5);
      date = m.group(6);
    } else if ((m = _anonyRegex.matchAsPrefix(trimmed)) != null) {
      pid = m!.group(1);
      author = getShowName('#anony_${m.group(4)}');
      floor = '${m.group(5)}楼';
      date = m.group(6);
    } else if ((m = _topicRegex.matchAsPrefix(trimmed)) != null) {
      tid = m!.group(1);
      uid = m.group(2);
      author = m.group(3);
      date = m.group(4);
    } else if ((m = _replyPostRegex.matchAsPrefix(trimmed)) != null) {
      pid = m!.group(1);
      uid = m.group(4);
      author = m.group(5);
      date = m.group(6);
    } else if ((m = _replyTopicRegex.matchAsPrefix(trimmed)) != null) {
      tid = m!.group(1);
      uid = m.group(2);
      author = m.group(3);
      date = m.group(4);
    } else if ((m = _anonyReplyPostRegex.matchAsPrefix(trimmed)) != null) {
      pid = m!.group(1);
      author = getShowName('#anony_${m.group(4)}');
      floor = '${m.group(5)}楼';
      date = m.group(6);
    } else if ((m = _anonyReplyTopicRegex.matchAsPrefix(trimmed)) != null) {
      tid = m!.group(1);
      author = getShowName('#anony_${m.group(2)}');
      floor = '${m.group(3)}楼';
      date = m.group(4);
    } else {
      return null;
    }

    var body = trimmed.substring(m.end).replaceFirst(_leadingBreaksRegex, '');
    // 清理多余的嵌套引用，避免引用卡片内层叠展示多层引用。
    for (var i = 0; i < 4; i++) {
      final next = body.replaceAll(_nestedNgaQuoteRegex, '');
      if (next == body) break;
      body = next;
    }
    body = body.replaceFirst(_leadingBreaksRegex, '').trimRight();
    return _buildQuoteTag(
      pid: pid,
      tid: tid,
      uid: uid,
      author: author,
      floor: floor,
      date: date,
      body: body,
    );
  }

  static String _buildQuoteTag({
    String? pid,
    String? tid,
    String? uid,
    String? author,
    String? floor,
    String? date,
    String? body,
  }) {
    final buf = StringBuffer('<nga_quote');
    void attr(String k, String? v) {
      final t = v?.trim();
      if (t != null && t.isNotEmpty) buf.write(" $k='${_escapeAttr(t)}'");
    }

    attr('pid', pid);
    attr('tid', tid);
    attr('uid', uid);
    attr('author', author);
    attr('floor', floor);
    attr('date', date);
    final b = body ?? '';
    if (b.trim().isEmpty) {
      buf.write('></nga_quote>');
    } else {
      buf.write('>$b</nga_quote>');
    }
    return buf.toString();
  }
}

class _CommentParser {
  static final _patterns = [
    RegExp(
      r'\[pid=(\d+)?,(\d+)?,(\d+)?\]Reply\[/pid\] \[b\]Post by \[uid(=\d+)?\]([\s\S]*?)\[/uid\] \(([\s\S]*?)\):\[/b\]',
    ),
    RegExp(
      r'\[b\]Reply to \[pid=(\d+)?,(\d+)?,(\d+)?\]Reply\[/pid\] Post by \[uid=(\d+)?\]([\s\S]*?)\[/uid\] \(([\s\S]*?)\)\[/b\]',
    ),
    RegExp(
      r'\[b\]Reply to \[tid=(\d+)?\]Topic\[/tid\] Post by \[uid(=(\d+)?)?\]([\s\S]*?)\[/uid\] \(([\s\S]*?)\)\[/b\]',
    ),
  ];

  String parse(String content) {
    var result = content.replaceAll('[color=gray](楼)[/color]', '');
    for (final p in _patterns) {
      result = result.replaceAll(p, '');
    }
    return result.trim();
  }
}

class _ContentParser {
  _ContentParser({this.postDateTimestamp, required this.baseUrl});

  final int? postDateTimestamp;
  final String baseUrl;

  static const _simpleTags = {
    '/size': '</span>',
    '/font': '</span>',
    'quote': '<blockquote>',
    '/quote': '</blockquote>',
    'stripbr': '<br/>',
  };
  static final _simpleTagRegex = RegExp(
    r'\[(/size|/font|/?quote|stripbr)\]',
    caseSensitive: false,
  );
  static final _imgRegex = RegExp(
    r'\[img-?\d{0,3}\]([\s\S]*?)\[/img\]',
    caseSensitive: false,
  );
  static final _noImgRegex = RegExp(
    r'\[noimg\]([\s\S]*?)\[/noimg\]',
    caseSensitive: false,
  );
  static final _uidWithIdRegex = RegExp(
    r'\[uid=([^\]]+?)\]([\s\S]*?)\[/uid\]',
    caseSensitive: false,
  );
  static final _uidTextRegex = RegExp(
    r'\[uid\]([\s\S]*?)\[/uid\]',
    caseSensitive: false,
  );
  static final _pidRegex = RegExp(
    r'\[pid=(\d+)?(?:,(\d+)?)?(?:,(\d+)?)?\]([\s\S]*?)\[/pid\]',
    caseSensitive: false,
  );
  static final _tidRegex = RegExp(
    r'\[tid=(\d+)?\]([\s\S]*?)\[/tid\]',
    caseSensitive: false,
  );
  static final _forumLinkRegex = RegExp(
    r'\[(fid|stid)(?:=(-?\d*))?\]([\s\S]*?)\[/\1\]',
    caseSensitive: false,
  );
  static final _atRegex = RegExp(r'\[@([^\]\r\n]+)\]');
  static final _urlWithTitleRegex = RegExp(
    r'\[url=([\s\S]*?)\]([\s\S]*?)\[/url\]',
    caseSensitive: false,
  );
  static final _urlRegex = RegExp(
    r'\[url\]([\s\S]*?)\[/url\]',
    caseSensitive: false,
  );
  static final _attachRegex = RegExp(
    r'\[attach\]([\s\S]*?)\[/attach\]',
    caseSensitive: false,
  );
  static final _flashRegex = RegExp(
    r'\[(flash|media)(?:=([a-z]*))?\]([\s\S]*?)\[/\1\]',
    caseSensitive: false,
  );
  static final _codeRegex = RegExp(
    r'\[code(?:=[^\]]*)?\]([\s\S]*?)\[/code\]',
    caseSensitive: false,
  );
  static final _collapseWithTitleRegex = RegExp(
    r'\[collapse=([\s\S]*?)\]([\s\S]*?)\[/collapse\]',
    caseSensitive: false,
  );
  static final _collapseRegex = RegExp(
    r'\[collapse\]([\s\S]*?)\[/collapse\]',
    caseSensitive: false,
  );
  static final _colorRegex = RegExp(
    r'\[color=([^\]]+?)\]([\s\S]*?)\[/color\]',
    caseSensitive: false,
  );
  static final _alignRegex = RegExp(
    r'\[align=([a-z]+?)\]([\s\S]*?)\[/align\]',
    caseSensitive: false,
  );
  static final _lrRegex = RegExp(
    r'\s*(?:<br\s*/?>)?\s*\[(l|r)\]\s*(?:<br\s*/?>)?'
    r'((?:(?!\[/?[lr]\])[\s\S])*?)'
    r'\s*(?:<br\s*/?>)?\s*\[/\1\](?:\s*<br\s*/?>)?\s*',
    caseSensitive: false,
  );
  static final _hRegex = RegExp(r'\[h\]([\s\S]*?)\[/h\]', caseSensitive: false);
  static final _h2Regex = RegExp(r'===([^\n]*?)===');
  static final _sizeRegex = RegExp(r'\[size=([^\]]+)\]', caseSensitive: false);
  static final _fontRegex = RegExp(
    r'\[font=([^\[\]]+)\]',
    caseSensitive: false,
  );
  static final _formatRegex = RegExp(
    r'\[(/?(?:b|u|i|del|sup|sub))\]',
    caseSensitive: false,
  );
  static final _listTokenRegex = RegExp(
    r'\[list(?:=[^\]]*)?\]|\[/list\]|\[\*\]',
    caseSensitive: false,
  );
  static final _dashRegex = RegExp(r'[-]{6,}');

  String parse(String content) {
    var result = content
        .replaceAll('======', '<br/><hr/>')
        .replaceAllMapped(
          _simpleTagRegex,
          (m) => _simpleTags[m.group(1)!.toLowerCase()]!,
        );
    result = _rewriteListSyntax(result);
    result = result.replaceAllMapped(
      _noImgRegex,
      (m) => _buildMedia(_normalizeNoImgUrl(m.group(1) ?? '')),
    );
    result = result.replaceAllMapped(
      _imgRegex,
      (m) => _buildMedia(_normalizeAttachmentUrl(m.group(1) ?? '')),
    );
    result = result.replaceAllMapped(_uidWithIdRegex, (m) {
      final uid = (m.group(1) ?? '').trim();
      final text = (m.group(2) ?? '').trim();
      return uid.isEmpty ? text : _userLink(uid, text.isEmpty ? uid : text);
    });
    result = result.replaceAllMapped(_uidTextRegex, (m) {
      final v = (m.group(1) ?? '').trim();
      return v.isEmpty ? '' : _userLink(v, v);
    });
    result = result.replaceAllMapped(_pidRegex, (m) {
      final pid = (m.group(1) ?? '').trim();
      if (pid.isEmpty) return m.group(0) ?? '';
      final text = (m.group(4) ?? '').trim();
      final href = _internalUrl('/read.php?searchpost=1&pid=$pid');
      return "<a href='${_escapeAttr(href)}'>${_escapeText(text.isEmpty ? 'Reply' : text)}</a>";
    });
    result = result.replaceAllMapped(_tidRegex, (m) {
      final tid = (m.group(1) ?? '').trim();
      if (tid.isEmpty) return m.group(0) ?? '';
      final text = (m.group(2) ?? '').trim();
      final href = _internalUrl('/read.php?tid=$tid');
      return "<a href='${_escapeAttr(href)}'>${_escapeText(text.isEmpty ? 'Topic' : text)}</a>";
    });
    result = result.replaceAllMapped(_forumLinkRegex, (m) {
      final tag = m.group(1)!.toLowerCase();
      final arg = m.group(2);
      final text = (m.group(3) ?? '').trim();
      final id = (arg != null && arg.isNotEmpty) ? arg : text;
      final title = (arg != null && arg.isNotEmpty)
          ? (text.isEmpty ? id : text)
          : '${tag == 'stid' ? '合集' : '版面'}$text';
      final href = _internalUrl('/thread.php?$tag=$id');
      return "<a href='${_escapeAttr(href)}'>${_escapeText(title)}</a>";
    });
    result = result.replaceAllMapped(_atRegex, (m) {
      final user = (m.group(1) ?? '').trim();
      return user.isEmpty ? '' : _userLink(user, '@$user');
    });
    result = result.replaceAllMapped(_urlWithTitleRegex, (m) {
      final url = _normalizeGeneralUrl(m.group(1)!);
      final text = m.group(2) ?? '';
      return url.isEmpty ? text : "<a href='${_escapeAttr(url)}'>$text</a>";
    });
    result = result.replaceAllMapped(_urlRegex, (m) {
      final raw = m.group(1)!;
      final url = _normalizeGeneralUrl(raw);
      if (url.isEmpty) return raw;
      return "<a href='${_escapeAttr(url)}'>${raw.startsWith('/') ? '[站内链接]' : _escapeText(raw)}</a>";
    });
    result = result.replaceAllMapped(_attachRegex, (m) {
      final url = _normalizeAttachmentUrl(m.group(1) ?? '');
      return url.isEmpty ? '[附件]' : "<a href='${_escapeAttr(url)}'>[附件]</a>";
    });
    result = result.replaceAllMapped(_flashRegex, (m) {
      final raw = (m.group(3) ?? '').trim();
      final isAtt =
          raw.startsWith('./') ||
          raw.startsWith('mon_') ||
          raw.startsWith('/attachments/');
      final url =
          isAtt ? _normalizeAttachmentUrl(raw) : _normalizeGeneralUrl(raw);
      final label = isAtt ? '[音视频附件]' : '[音视频链接]';
      return url.isEmpty ? label : "<a href='${_escapeAttr(url)}'>$label</a>";
    });
    result = result.replaceAllMapped(_codeRegex, (m) {
      final raw = (m.group(1) ?? '').replaceAll('<br/>', '\n');
      return '<pre><code>${_escapeText(raw)}</code></pre>';
    });
    result = result.replaceAllMapped(
      _collapseWithTitleRegex,
      (m) =>
          "<collapse title='${_escapeAttr(m.group(1) ?? '')}'>${m.group(2) ?? ''}</collapse>",
    );
    result = result.replaceAllMapped(
      _collapseRegex,
      (m) => '<collapse>${m.group(1) ?? ''}</collapse>',
    );
    result = result.replaceAllMapped(_colorRegex, (m) {
      final raw = (m.group(1) ?? '').trim().toLowerCase();
      final body = m.group(2) ?? '';
      if (raw.startsWith('bg')) {
        return "<span style='background-color:${raw.substring(2)};color:white;'>$body</span>";
      }
      return "<span style='color:$raw;'>$body</span>";
    });
    result = result.replaceAllMapped(_alignRegex, (m) {
      final align = (m.group(1) ?? '').toLowerCase();
      return "<div style='text-align:$align;'>${m.group(2) ?? ''}</div>";
    });
    for (var i = 0; i < 6; i++) {
      final next = result.replaceAllMapped(_lrRegex, (m) {
        final align = m.group(1)!.toLowerCase() == 'l' ? 'left' : 'right';
        return "<div style='text-align:$align;'>${m.group(2) ?? ''}</div>";
      });
      if (next == result) break;
      result = next;
    }
    result = result.replaceAllMapped(_hRegex, (m) => '<h3>${m.group(1)}</h3>');
    result = result.replaceAllMapped(_h2Regex, (m) => '<h3>${m.group(1)}</h3>');
    result = result.replaceAllMapped(_sizeRegex, (m) {
      final raw = (m.group(1) ?? '').trim().toLowerCase();
      if (raw.endsWith('%')) return "<span style='font-size:$raw;'>";
      final px = int.tryParse(raw.replaceAll('px', ''));
      if (px == null) return '<span>';
      return "<span style='font-size:${px.clamp(10, 48)}px;'>";
    });
    result = result.replaceAllMapped(_fontRegex, (_) => '<span>');
    result = result.replaceAllMapped(
      _formatRegex,
      (m) => '<${m.group(1)!.toLowerCase()}>',
    );
    result = result.replaceAll(_dashRegex, '<hr/>');
    return result;
  }

  String _internalUrl(String path) {
    final clean = baseUrl.endsWith('/')
        ? baseUrl.substring(0, baseUrl.length - 1)
        : baseUrl;
    return '$clean$path';
  }

  String _userLink(String identity, String displayText) {
    final isDigits = RegExp(r'^\d+$').hasMatch(identity);
    final href = isDigits
        ? _internalUrl('/nuke.php?func=ucp&uid=$identity')
        : _internalUrl(
            '/nuke.php?func=ucp&username=${Uri.encodeQueryComponent(identity)}',
          );
    return "<a href='${_escapeAttr(href)}'>${_escapeText(displayText)}</a>";
  }

  String _normalizeGeneralUrl(String raw) {
    final v = normalizeNgaImageUrl(raw.trim());
    if (v.isEmpty) return '';
    if (v.startsWith('http://')) return v.replaceFirst('http://', 'https://');
    if (v.startsWith('https://')) return v;
    if (v.startsWith('/')) return _internalUrl(v);
    return v;
  }

  String _normalizeNoImgUrl(String raw) {
    final v = raw.trim();
    if (v.isEmpty) return '';
    if (v.startsWith('./mon_') || v.startsWith('mon_') || v.contains('/')) {
      return _normalizeAttachmentUrl(v);
    }
    if (postDateTimestamp == null || postDateTimestamp! <= 0) {
      return _normalizeAttachmentUrl(v);
    }
    final ms = postDateTimestamp! > 1000000000000
        ? postDateTimestamp!
        : postDateTimestamp! * 1000;
    final cst = DateTime.fromMillisecondsSinceEpoch(
      ms,
      isUtc: true,
    ).add(const Duration(hours: 8));
    final y = cst.year.toString().padLeft(4, '0');
    final mo = cst.month.toString().padLeft(2, '0');
    final d = cst.day.toString().padLeft(2, '0');
    return '$ngaAttachmentBase/mon_$y$mo/$d/$v';
  }

  String _normalizeAttachmentUrl(String raw) {
    final v = normalizeNgaImageUrl(raw.trim());
    if (v.isEmpty) return '';
    if (v.startsWith('http://')) return v.replaceFirst('http://', 'https://');
    if (v.startsWith('https://')) return v;
    if (v.startsWith('./mon_')) return '$ngaAttachmentBase${v.substring(1)}';
    if (v.startsWith('mon_')) return '$ngaAttachmentBase/$v';
    if (v.startsWith('/attachments/')) return '$ngaImageOrigin$v';
    if (v.startsWith('/')) return _internalUrl(v);
    return '$ngaAttachmentBase/$v';
  }

  static String _buildMedia(String url) {
    if (url.isEmpty) return '';
    return "<img src='${_escapeAttr(url)}' />";
  }

  static String _rewriteListSyntax(String input) {
    final matches = _listTokenRegex.allMatches(input).toList();
    if (matches.isEmpty) return input;
    final out = StringBuffer();
    final stack = <bool>[];
    var cursor = 0;

    void writeSeg(String s) {
      if (s.isEmpty) return;
      if (stack.isNotEmpty && !stack.last && s.trim().isNotEmpty) {
        out.write('<li>');
        stack[stack.length - 1] = true;
      }
      out.write(s);
    }

    for (final m in matches) {
      writeSeg(input.substring(cursor, m.start));
      final token = (m.group(0) ?? '').toLowerCase();
      if (token.startsWith('[list')) {
        out.write('<ul>');
        stack.add(false);
      } else if (token == '[*]') {
        if (stack.isEmpty) {
          out.write('[*]');
        } else {
          if (stack.last) out.write('</li>');
          out.write('<li>');
          stack[stack.length - 1] = true;
        }
      } else {
        if (stack.isEmpty) {
          out.write('[/list]');
        } else {
          if (stack.last) out.write('</li>');
          out.write('</ul>');
          stack.removeLast();
        }
      }
      cursor = m.end;
    }
    writeSeg(input.substring(cursor));
    while (stack.isNotEmpty) {
      if (stack.last) out.write('</li>');
      out.write('</ul>');
      stack.removeLast();
    }
    return out.toString();
  }
}

class _DiceParser {
  _DiceParser({required this.authorId, required this.tid, required this.pid});
  final int authorId;
  final int tid;
  final int pid;
  static final _regex = RegExp(r'\[dice\](.*?)\[/dice\]', caseSensitive: false);

  String parse(String content) {
    final ctx = DiceContext(authorId: authorId, topicId: tid, postId: pid);
    return content.replaceAllMapped(_regex, (m) {
      final res = DiceRoller.roll(m.group(1) ?? '', ctx);
      return "<span style='background-color:rgba(100,120,255,0.16);padding:2px 6px;border-radius:4px;font-family:monospace;'>🎲 ${res.original} → ${res.total}</span>";
    });
  }
}

class _EmoticonParser {
  static final _map = <String, String>{
    for (final g in EmoticonRepository.groups)
      for (final e in g.expressionList)
        _keyOf(e.content):
            "<nga_emoticon src='${e.url}' height='${e.height.round()}' descent='${e.descent.round()}'></nga_emoticon>",
  };
  static final _tagRegex = RegExp(r'\[s:(.{1,10}?)\]');

  static String _keyOf(String content) {
    final inner = content.substring(3, content.length - 1);
    return inner.contains(':') ? inner : ':$inner';
  }

  String parse(String content) {
    return content.replaceAllMapped(_tagRegex, (m) {
      final raw = m.group(1)!;
      final key = raw.contains(':') ? raw : ':$raw';
      return _map[key] ?? m.group(0)!;
    });
  }
}

class _DictionaryParser {
  static final _regex = RegExp(
    r'\[dict\]\[([^\]\r\n]+)\]([\s\S]*?)\[/dict\]',
    caseSensitive: false,
  );

  String parse(String content) {
    final matches = _regex.allMatches(content).toList();
    if (matches.isEmpty) return content;
    final defs = <String, String>{};
    for (final m in matches) {
      final term = (m.group(1) ?? '').trim();
      final def = (m.group(2) ?? '').trim();
      if (term.isNotEmpty && def.isNotEmpty) defs.putIfAbsent(term, () => def);
    }
    var out = content.replaceAll(_regex, '');
    for (final e in defs.entries) {
      out = out.replaceAll(
        e.key,
        "<nga_dict term='${_escapeAttr(e.key)}' definition='${_escapeAttr(e.value)}'>${_escapeText(e.key)}</nga_dict>",
      );
    }
    return out;
  }
}

String _escapeAttr(String s) => s
    .replaceAll('&', '&amp;')
    .replaceAll("'", '&#39;')
    .replaceAll('"', '&quot;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;');

String _escapeText(String s) => s
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;');
