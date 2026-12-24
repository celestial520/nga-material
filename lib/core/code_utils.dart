import 'dart:convert';

import 'package:fast_gbk/fast_gbk.dart';
import 'package:html_unescape/html_unescape.dart';
import 'package:intl/intl.dart';

final _htmlUnescape = HtmlUnescape();
final _dateTimeFormat = DateFormat('yyyy-MM-dd HH:mm:ss');
final _postDateFormat = DateFormat('yyyy-MM-dd');

String unescapeHtml(String? data) {
  if (data == null || data.isEmpty) return '';
  return _htmlUnescape.convert(data);
}

bool isStringEmpty(String? content) => content == null || content.isEmpty;

String formatSize(int size) {
  if (size < 1024) return '${size}B';
  var value = size / 1024;
  if (value < 1024) return '${value.toStringAsFixed(0)}KB';
  value /= 1024;
  if (value < 1024) return '${value.toStringAsFixed(1)}MB';
  value /= 1024;
  return '${value.toStringAsFixed(1)}GB';
}

String formatDate(DateTime dateTime) => _dateTimeFormat.format(dateTime);

String formatPostDate(int millis) {
  if (millis <= 0) return '';
  final date = DateTime.fromMillisecondsSinceEpoch(millis);
  final diff = DateTime.now().difference(date);
  if (diff.inDays > 2) {
    return _postDateFormat.format(date);
  }
  if (diff.isNegative || diff.inMinutes < 1) {
    return '刚刚';
  }
  if (diff.inHours < 1) {
    return '${diff.inMinutes}分钟前';
  }
  if (diff.inDays < 1) {
    return '${diff.inHours}小时前';
  }
  return '${diff.inDays}天前';
}

/// 贴条日期：`YYYY年M月D日`（月日不补零）。
///
/// 优先用秒级时间戳 [seconds]，缺失时回退解析 [fallback] 文本
/// （支持 `2025-03-08 10:00`、`2025/3/8`、`25-03-08` 等常见 NGA 格式）。
String formatCommentDate(int? seconds, [String? fallback]) {
  DateTime? date;
  if (seconds != null && seconds > 0) {
    date = DateTime.fromMillisecondsSinceEpoch(seconds * 1000);
  } else if (fallback != null && fallback.trim().isNotEmpty) {
    final text = fallback.trim();
    final match = RegExp(r'(\d{2,4})\s*[-/.年]\s*(\d{1,2})\s*[-/.月]\s*(\d{1,2})')
        .firstMatch(text);
    if (match != null) {
      var year = int.tryParse(match.group(1) ?? '') ?? 0;
      if (year > 0 && year < 100) year += 2000;
      final month = int.tryParse(match.group(2) ?? '') ?? 0;
      final day = int.tryParse(match.group(3) ?? '') ?? 0;
      if (year > 0 && month > 0 && day > 0) {
        date = DateTime(year, month, day);
      }
    }
    date ??= DateTime.tryParse(text.replaceAll('/', '-'));
  }
  if (date == null) return '';
  return '${date.year}年${date.month}月${date.day}日';
}

String stripLow(String str, [bool keepNewLines = false]) {
  final chars = keepNewLines
      ? '\x00-\x09\x0B\x0C\x0E-\x1F\x7F'
      : '\x00-\x1F\x7F';
  return str.replaceAll(RegExp('[$chars]+'), '');
}

String urlDecodeGbk(String content) {
  return Uri.decodeQueryComponent(
    content,
    encoding: const GbkCodec(allowMalformed: true),
  );
}

final _percentEncodedPattern = RegExp(r'%[0-9A-Fa-f]{2}');

/// 解码 NGA Cookie 中的用户名（兼容单次或双重 URL 编码的 GBK / UTF-8 昵称，
/// 如 `%25D4%25F8...` 或 `%D4%F8...`）。
String decodeNgaUsername(String raw) {
  var current = raw.trim();
  if (current.isEmpty) return current;

  for (var i = 0; i < 3; i++) {
    if (!_percentEncodedPattern.hasMatch(current)) break;
    String? next;
    // 先尝试严格 UTF-8 解码：纯 GBK 字节会抛出 FormatException 自动走下方 GBK 分支，
    // 而双重编码 (%25XX) 和标准 UTF-8 昵称都会无损解开，避免把 UTF-8 误解为 GBK 乱码。
    try {
      final utf8Decoded = Uri.decodeQueryComponent(current);
      if (utf8Decoded != current && !utf8Decoded.contains('\uFFFD')) {
        next = utf8Decoded;
      }
    } catch (_) {}

    if (next == null) {
      try {
        final gbkDecoded = urlDecodeGbk(current);
        if (gbkDecoded != current) {
          next = gbkDecoded;
        }
      } catch (_) {}
    }

    if (next == null || next == current) break;
    current = next;
  }
  return current;
}

String urlEncodeGbk(String content) {
  return Uri.encodeQueryComponent(
    content,
    encoding: const GbkCodec(allowMalformed: true),
  );
}

bool _isHexDigit(int code) =>
    (code >= 0x30 && code <= 0x39) ||
    (code >= 0x41 && code <= 0x46) ||
    (code >= 0x61 && code <= 0x66);

bool _hasFourHexDigits(String input, int start) {
  if (start + 4 > input.length) return false;
  for (var i = 0; i < 4; i++) {
    if (!_isHexDigit(input.codeUnitAt(start + i))) return false;
  }
  return true;
}

/// Escape unescaped control characters and invalid backslash escapes inside JSON strings.
String sanitizeJsonControlChars(String input) {
  StringBuffer? buffer;
  var lastCopyIndex = 0;
  var inString = false;
  var escaped = false;

  void replaceCurrent(int index, String replacement) {
    final out = buffer ??= StringBuffer();
    if (index > lastCopyIndex) {
      out.write(input.substring(lastCopyIndex, index));
    }
    out.write(replacement);
    lastCopyIndex = index + 1;
  }

  for (var i = 0; i < input.length; i++) {
    final code = input.codeUnitAt(i);
    if (!inString) {
      if (code == 0x22) {
        inString = true;
      } else if ((code < 0x20 &&
              code != 0x09 &&
              code != 0x0A &&
              code != 0x0D) ||
          code == 0x7F) {
        replaceCurrent(i, '');
      }
      continue;
    }

    if (escaped) {
      escaped = false;
      final isValidJsonEscape =
          code == 0x22 ||
          code == 0x5C ||
          code == 0x2F ||
          code == 0x62 ||
          code == 0x66 ||
          code == 0x6E ||
          code == 0x72 ||
          code == 0x74 ||
          (code == 0x75 && _hasFourHexDigits(input, i + 1));
      if (isValidJsonEscape) continue;
      if (code == 0x08) {
        replaceCurrent(i, r'\\b');
      } else if (code == 0x09) {
        replaceCurrent(i, r'\\t');
      } else if (code == 0x0A) {
        replaceCurrent(i, r'\\n');
      } else if (code == 0x0C) {
        replaceCurrent(i, r'\\f');
      } else if (code == 0x0D) {
        replaceCurrent(i, r'\\r');
      } else if (code < 0x20) {
        replaceCurrent(
          i,
          '\\\\u${code.toRadixString(16).padLeft(4, '0')}',
        );
      } else if (code == 0x7F) {
        replaceCurrent(i, r'\');
      } else {
        replaceCurrent(i, '\\${input[i]}');
      }
      continue;
    }

    if (code == 0x5C) {
      escaped = true;
    } else if (code == 0x22) {
      inString = false;
    } else if (code == 0x08) {
      replaceCurrent(i, r'\b');
    } else if (code == 0x09) {
      replaceCurrent(i, r'\t');
    } else if (code == 0x0A) {
      replaceCurrent(i, r'\n');
    } else if (code == 0x0C) {
      replaceCurrent(i, r'\f');
    } else if (code == 0x0D) {
      replaceCurrent(i, r'\r');
    } else if (code < 0x20) {
      replaceCurrent(i, '\\u${code.toRadixString(16).padLeft(4, '0')}');
    } else if (code == 0x7F) {
      replaceCurrent(i, '');
    }
  }

  final out = buffer;
  if (out == null) return input;
  if (lastCopyIndex < input.length) {
    out.write(input.substring(lastCopyIndex));
  }
  return out.toString();
}

/// Extract the outermost balanced JSON object `{...}` if wrapped by JS/HTML/PHP noise.
String extractOuterJsonObject(String input) {
  final start = input.indexOf('{');
  if (start < 0) return input;
  var depth = 0;
  var inString = false;
  var escaped = false;
  for (var i = start; i < input.length; i++) {
    final code = input.codeUnitAt(i);
    if (inString) {
      if (escaped) {
        escaped = false;
      } else if (code == 0x5C) {
        escaped = true;
      } else if (code == 0x22) {
        inString = false;
      }
      continue;
    }
    if (code == 0x22) {
      inString = true;
    } else if (code == 0x7B) {
      depth++;
    } else if (code == 0x7D) {
      depth--;
      if (depth == 0) {
        return input.substring(start, i + 1);
      }
    }
  }
  return input.substring(start);
}

/// Remove JS-style trailing commas before `}` or `]` outside JSON strings.
String stripTrailingJsonCommas(String input) {
  final out = StringBuffer();
  var inString = false;
  var escaped = false;
  for (var i = 0; i < input.length; i++) {
    final code = input.codeUnitAt(i);
    if (inString) {
      out.writeCharCode(code);
      if (escaped) {
        escaped = false;
      } else if (code == 0x5C) {
        escaped = true;
      } else if (code == 0x22) {
        inString = false;
      }
      continue;
    }
    if (code == 0x22) {
      inString = true;
      out.writeCharCode(code);
      continue;
    }
    if (code == 0x2C) {
      var next = i + 1;
      while (next < input.length) {
        final nc = input.codeUnitAt(next);
        if (nc == 0x20 || nc == 0x09 || nc == 0x0A || nc == 0x0D) {
          next++;
        } else {
          break;
        }
      }
      if (next < input.length &&
          (input.codeUnitAt(next) == 0x7D || input.codeUnitAt(next) == 0x5D)) {
        continue;
      }
    }
    out.writeCharCode(code);
  }
  return out.toString();
}

/// Quote unquoted JS object keys outside JSON string literals.
String fixUnquotedJsonKeys(String input) {
  final out = StringBuffer();
  final keyPattern = RegExp(r'[a-zA-Z_][a-zA-Z0-9_]*');
  var inString = false;
  var escaped = false;
  var lastNonSpace = 0;
  var i = 0;
  while (i < input.length) {
    final code = input.codeUnitAt(i);
    if (inString) {
      out.writeCharCode(code);
      if (escaped) {
        escaped = false;
      } else if (code == 0x5C) {
        escaped = true;
      } else if (code == 0x22) {
        inString = false;
        lastNonSpace = 0x22;
      }
      i++;
      continue;
    }
    if (code == 0x22) {
      inString = true;
      out.writeCharCode(code);
      i++;
      continue;
    }
    if ((lastNonSpace == 0x7B || lastNonSpace == 0x2C) &&
        ((code >= 0x41 && code <= 0x5A) ||
            (code >= 0x61 && code <= 0x7A) ||
            code == 0x5F)) {
      final match = keyPattern.matchAsPrefix(input, i);
      if (match != null) {
        var after = match.end;
        while (after < input.length) {
          final ac = input.codeUnitAt(after);
          if (ac == 0x20 || ac == 0x09 || ac == 0x0A || ac == 0x0D) {
            after++;
          } else {
            break;
          }
        }
        if (after < input.length && input.codeUnitAt(after) == 0x3A) {
          out.write('"${match.group(0)}"');
          lastNonSpace = 0x22;
          i = match.end;
          continue;
        }
      }
    }
    out.writeCharCode(code);
    if (code != 0x20 && code != 0x09 && code != 0x0A && code != 0x0D) {
      lastNonSpace = code;
    }
    i++;
  }
  return out.toString();
}

class _JsonFrame {
  _JsonFrame({required this.isObject, required this.safeCutLength})
    : phase = isObject ? 0 : 2;

  final bool isObject;
  int phase;
  int safeCutLength;
  String? currentKey;
}

/// Attempt to salvage a complete JSON object prefix when NGA truncates a response mid-stream.
Map<String, dynamic>? recoverTruncatedJsonMap(String input) {
  final sanitized = sanitizeJsonControlChars(extractOuterJsonObject(input)).trimRight();
  if (!sanitized.startsWith('{')) return null;

  final stack = <_JsonFrame>[];
  var inString = false;
  var escaped = false;
  var strStart = -1;
  var valueHasToken = false;

  void closeRemainingAndAdd(StringBuffer buf, int depthLimit) {
    for (var idx = depthLimit - 1; idx >= 0; idx--) {
      buf.write(stack[idx].isObject ? '}' : ']');
    }
  }

  for (var i = 0; i < sanitized.length; i++) {
    final code = sanitized.codeUnitAt(i);
    if (inString) {
      if (escaped) {
        escaped = false;
      } else if (code == 0x5C) {
        escaped = true;
      } else if (code == 0x22) {
        inString = false;
        if (stack.isNotEmpty) {
          final top = stack.last;
          if (top.isObject && top.phase == 0) {
            top.currentKey = sanitized.substring(strStart + 1, i);
            top.phase = 1;
          } else if (top.phase == 2) {
            top.phase = 3;
            valueHasToken = true;
          }
        }
      }
      continue;
    }

    if (code == 0x20 || code == 0x09 || code == 0x0A || code == 0x0D) {
      continue;
    }

    if (code == 0x22) {
      inString = true;
      strStart = i;
      if (stack.isNotEmpty && stack.last.phase == 2) {
        valueHasToken = true;
      }
      continue;
    }

    if (code == 0x7B) {
      stack.add(_JsonFrame(isObject: true, safeCutLength: i + 1));
      valueHasToken = false;
      continue;
    }

    if (code == 0x5B) {
      stack.add(_JsonFrame(isObject: false, safeCutLength: i + 1));
      valueHasToken = false;
      continue;
    }

    if (code == 0x7D || code == 0x5D) {
      if (stack.isEmpty) return null;
      stack.removeLast();
      if (stack.isNotEmpty) {
        stack.last.phase = 3;
        valueHasToken = true;
      }
      continue;
    }

    if (stack.isEmpty) continue;
    final top = stack.last;
    if (code == 0x3A && top.isObject && top.phase == 1) {
      top.phase = 2;
      valueHasToken = false;
    } else if (code == 0x2C) {
      top.safeCutLength = i;
      top.phase = top.isObject ? 0 : 2;
      if (top.isObject) top.currentKey = null;
      valueHasToken = false;
    } else if (top.phase == 2) {
      valueHasToken = true;
    }
  }

  if (stack.isEmpty) return null;

  Map<String, dynamic>? tryDecodeCandidate(String candidate) {
    try {
      final decoded = json.decode(candidate);
      if (decoded is Map<String, dynamic>) {
        final data = decoded['data'];
        final hasNgaShape =
            decoded.containsKey('__R') ||
            decoded.containsKey('__U') ||
            (data is Map &&
                (data.containsKey('__R') || data.containsKey('__U')));
        if (!hasNgaShape) return null;
        if (data is Map<String, dynamic>) {
          data['__nga_partial_truncated'] = true;
        }
        decoded['__nga_partial_truncated'] = true;
        return decoded;
      }
    } catch (_) {}
    return null;
  }

  // 1) If cut inside a string value (not an object key), close the string cleanly.
  if (inString && stack.last.phase == 2) {
    var prefix = sanitized;
    while (prefix.endsWith('\uFFFD')) {
      prefix = prefix.substring(0, prefix.length - 1);
    }
    // Strip dangling backslash or incomplete \uXXXX escape at the very tail.
    prefix = prefix.replaceFirst(RegExp(r'\\(?:u[0-9a-fA-F]{0,3})?$'), '');
    // Handle odd trailing backslash after stripping \u.
    var trailingBackslashes = 0;
    for (var j = prefix.length - 1; j >= 0 && prefix.codeUnitAt(j) == 0x5C; j--) {
      trailingBackslashes++;
    }
    if (trailingBackslashes.isOdd) {
      prefix = prefix.substring(0, prefix.length - 1);
    }
    final buf = StringBuffer(prefix);
    if (stack.last.currentKey == 'content') {
      buf.write(r'\n\n[提示：此处后续内容被 NGA 服务端截断]');
    }
    buf.write('"');
    closeRemainingAndAdd(buf, stack.length);
    final res = tryDecodeCandidate(buf.toString());
    if (res != null) return res;
  }

  // 2) If cut right after a complete primitive value, close remaining containers.
  if (!inString &&
      (stack.last.phase == 3 ||
          (stack.last.phase == 2 && valueHasToken))) {
    final buf = StringBuffer(sanitized);
    closeRemainingAndAdd(buf, stack.length);
    final res = tryDecodeCandidate(buf.toString());
    if (res != null) return res;
  }

  // 3) Rewind to the last safe comma / container start at each depth until valid.
  for (var depth = stack.length; depth >= 1; depth--) {
    final cut = stack[depth - 1].safeCutLength;
    if (cut <= 0 || cut > sanitized.length) continue;
    final buf = StringBuffer(sanitized.substring(0, cut));
    closeRemainingAndAdd(buf, depth);
    final res = tryDecodeCandidate(buf.toString());
    if (res != null) return res;
  }
  return null;
}
