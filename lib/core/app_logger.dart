import 'dart:collection';

import 'package:flutter/foundation.dart';

/// Log severity level for [AppLogger].
enum AppLogLevel {
  info('INFO'),
  warn('WARN'),
  error('ERROR');

  const AppLogLevel(this.label);

  final String label;
}

/// A single bounded diagnostic log entry stored in memory.
class AppLogEntry {
  const AppLogEntry({
    required this.timestamp,
    required this.level,
    required this.tag,
    required this.message,
    this.detail,
  });

  final DateTime timestamp;
  final AppLogLevel level;
  final String tag;
  final String message;
  final String? detail;

  /// Approximate UTF-16 character footprint used for memory budgeting.
  int get charCount =>
      tag.length + message.length + (detail?.length ?? 0) + 32;

  String formatText() {
    final hh = timestamp.hour.toString().padLeft(2, '0');
    final mm = timestamp.minute.toString().padLeft(2, '0');
    final ss = timestamp.second.toString().padLeft(2, '0');
    final ms = timestamp.millisecond.toString().padLeft(3, '0');
    final buf = StringBuffer('[$hh:$mm:$ss.$ms][${level.label}][$tag] $message');
    if (detail != null && detail!.isNotEmpty) {
      buf.write('\n  $detail');
    }
    return buf.toString();
  }
}

/// Bounded in-memory ring-buffer logger so diagnostics never grow unboundedly.
class AppLogger extends ChangeNotifier {
  AppLogger._({
    this.maxEntries = 200,
    this.maxDetailLength = 1500,
    this.maxTotalChars = 160 * 1024,
  });

  /// Shared application logger instance.
  static final AppLogger instance = AppLogger._();

  /// Dedicated test constructor with configurable limits.
  @visibleForTesting
  factory AppLogger.forTest({
    int maxEntries = 200,
    int maxDetailLength = 1500,
    int maxTotalChars = 160 * 1024,
  }) => AppLogger._(
    maxEntries: maxEntries,
    maxDetailLength: maxDetailLength,
    maxTotalChars: maxTotalChars,
  );

  final int maxEntries;
  final int maxDetailLength;
  final int maxTotalChars;

  final ListQueue<AppLogEntry> _entries = ListQueue<AppLogEntry>();
  int _totalChars = 0;

  /// Snapshot of retained log entries from oldest to newest.
  List<AppLogEntry> get entries => List<AppLogEntry>.unmodifiable(_entries);

  /// Current number of retained entries.
  int get length => _entries.length;

  /// Approximate character count currently buffered in memory.
  int get totalChars => _totalChars;

  void info(String tag, String message, {String? detail}) =>
      log(AppLogLevel.info, tag, message, detail: detail);

  void warn(String tag, String message, {String? detail}) =>
      log(AppLogLevel.warn, tag, message, detail: detail);

  void error(String tag, String message, {String? detail}) =>
      log(AppLogLevel.error, tag, message, detail: detail);

  /// Record a log entry, masking credentials and evicting oldest entries if over budget.
  void log(
    AppLogLevel level,
    String tag,
    String message, {
    String? detail,
  }) {
    final cleanMsg = sanitizeSecrets(message);
    String? cleanDetail;
    if (detail != null && detail.isNotEmpty) {
      final sanitized = sanitizeSecrets(detail);
      cleanDetail = sanitized.length > maxDetailLength
          ? '${sanitized.substring(0, maxDetailLength)}…[truncated ${sanitized.length - maxDetailLength} chars]'
          : sanitized;
    }

    final entry = AppLogEntry(
      timestamp: DateTime.now(),
      level: level,
      tag: tag,
      message: cleanMsg,
      detail: cleanDetail,
    );

    _entries.addLast(entry);
    _totalChars += entry.charCount;

    while (_entries.length > maxEntries ||
        (_entries.length > 1 && _totalChars > maxTotalChars)) {
      final removed = _entries.removeFirst();
      _totalChars -= removed.charCount;
    }
    notifyListeners();
  }

  /// Clear all retained entries from memory.
  void clear() {
    if (_entries.isEmpty) return;
    _entries.clear();
    _totalChars = 0;
    notifyListeners();
  }

  /// Format buffered logs as copyable plain text, newest first.
  String formatAll({String? header}) {
    final buf = StringBuffer();
    if (header != null && header.isNotEmpty) {
      buf.writeln(sanitizeSecrets(header));
      buf.writeln('---');
    }
    buf.writeln('Logs (${_entries.length}/$maxEntries, newest first):');
    final list = _entries.toList().reversed;
    for (final entry in list) {
      buf.writeln(entry.formatText());
    }
    return buf.toString().trimRight();
  }

  /// Mask sensitive NGA session cookies and auth headers before storing logs.
  static String sanitizeSecrets(String raw) {
    return raw
        .replaceAllMapped(
          RegExp(r'(ngaPassportCid|ngaPassportUid)=[^;\s&]+'),
          (m) => '${m.group(1)}=***',
        )
        .replaceAllMapped(
          RegExp(r'(Cookie|Authorization)\s*:\s*[^\r\n]+', caseSensitive: false),
          (m) => '${m.group(1)}: ***',
        );
  }
}
