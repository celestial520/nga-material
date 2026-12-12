import 'package:fast_gbk/fast_gbk.dart';
import 'package:html_unescape/html_unescape.dart';
import 'package:intl/intl.dart';
import 'package:timeago/timeago.dart' as time_ago;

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
  if (DateTime.now().difference(date).inDays > 2) {
    return _postDateFormat.format(date);
  }
  return time_ago.format(date, locale: 'zh');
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
