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

/// Escape unescaped control characters inside JSON string literals and fix NGA's legacy `\x`.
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
      if (code == 0x78) {
        replaceCurrent(i, r'\x');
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

String fixUnquotedJsonKeys(String input) {
  final pattern = RegExp(r'([{,]\s*)([a-zA-Z_][a-zA-Z0-9_]*)(\s*:)');
  return input.replaceAllMapped(
    pattern,
    (match) => '${match.group(1)}"${match.group(2)}"${match.group(3)}',
  );
}
