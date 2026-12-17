import 'dart:async';
import 'dart:convert';
import 'dart:isolate';
import 'dart:typed_data';

import '../models/topic_detail.dart';
import 'nga_html_topic_parser.dart';

/// 后台常驻解析结果：把官方 App 签名通道的 UTF-8 解码、JSON 反序列化、
/// 错误页判定与 HTML DOM 解析全部放到常驻 Worker Isolate 执行，
/// 避免在 120Hz 开帖转场动画期间阻塞主线程或频繁创建/销毁 Isolate。
class AppSignedParseOutcome {
  const AppSignedParseOutcome({
    this.data,
    this.serverErrorMessage,
    this.formatErrorMessage,
  });

  final TopicDetailData? data;
  final String? serverErrorMessage;
  final String? formatErrorMessage;
}

class _WorkerRequest {
  const _WorkerRequest({
    required this.id,
    required this.kind,
    this.rawBytes,
    this.html,
    this.tid,
    required this.page,
    this.pid,
    this.statusCode = 200,
  });

  final int id;
  final String kind; // 'appSigned' | 'desktopHtml'
  final TransferableTypedData? rawBytes;
  final String? html;
  final int? tid;
  final int page;
  final int? pid;
  final int statusCode;
}

class _WorkerResponse {
  const _WorkerResponse({
    required this.id,
    this.appOutcome,
    this.detailData,
    this.error,
  });

  final int id;
  final AppSignedParseOutcome? appOutcome;
  final TopicDetailData? detailData;
  final Object? error;
}

/// 常驻后台帖子解析 Isolate 单例。
///
/// 相比 `compute()` 每次开帖都冷启动新 Isolate 并触发 GC 抖动，
/// 常驻 Worker 只初始化一次，所有后续开帖零启动开销、主线程零阻塞。
class TopicParseWorker {
  TopicParseWorker._();

  static final TopicParseWorker instance = TopicParseWorker._();

  SendPort? _sendPort;
  Future<SendPort>? _starting;
  int _nextId = 1;
  final Map<int, Completer<_WorkerResponse>> _pending = {};

  /// 后台提前预热常驻 Worker，避免首次点进帖子时才触发 Isolate 启动。
  Future<void> warmUp() async {
    try {
      await _ensureStarted();
    } catch (_) {
      // 预热失败不阻断前台，实际调用时会优雅回退。
    }
  }

  Future<SendPort> _ensureStarted() {
    final port = _sendPort;
    if (port != null) return Future.value(port);
    return _starting ??= _start();
  }

  Future<SendPort> _start() async {
    final ready = Completer<SendPort>();
    final receivePort = ReceivePort();

    receivePort.listen((message) {
      if (message is SendPort) {
        _sendPort = message;
        if (!ready.isCompleted) ready.complete(message);
        return;
      }
      if (message is _WorkerResponse) {
        final completer = _pending.remove(message.id);
        completer?.complete(message);
      }
    });

    try {
      await Isolate.spawn(
        _workerMain,
        receivePort.sendPort,
        debugName: 'NgaTopicParseWorker',
      );
      return await ready.future;
    } catch (e) {
      _starting = null;
      receivePort.close();
      rethrow;
    }
  }

  /// 在后台常驻 Isolate 中完成官方 App 签名通道的字节解码、JSON 解析与 HTML DOM 解析。
  Future<AppSignedParseOutcome> parseAppSignedBytes(
    List<int> rawBytes, {
    required int? tid,
    required int page,
    int? pid,
    int statusCode = 200,
  }) async {
    final bytes = rawBytes is Uint8List ? rawBytes : Uint8List.fromList(rawBytes);
    try {
      final sendPort = await _ensureStarted();
      final id = _nextId++;
      final completer = Completer<_WorkerResponse>();
      _pending[id] = completer;
      sendPort.send(
        _WorkerRequest(
          id: id,
          kind: 'appSigned',
          rawBytes: TransferableTypedData.fromList([bytes]),
          tid: tid,
          page: page,
          pid: pid,
          statusCode: statusCode,
        ),
      );
      final resp = await completer.future;
      if (resp.error != null) {
        throw resp.error!;
      }
      return resp.appOutcome ?? const AppSignedParseOutcome();
    } catch (_) {
      // Isolate 不可用时安全回退同步解析
      return parseAppSignedBytesSync(
        bytes,
        tid: tid,
        page: page,
        pid: pid,
        statusCode: statusCode,
      );
    }
  }

  /// 在后台常驻 Isolate 中解析桌面网页 HTML。
  Future<TopicDetailData?> parseDesktopHtml(
    String html, {
    required int? tid,
    required int page,
  }) async {
    if (html.length <= 4096) {
      return NgaHtmlTopicParser.parseTopicHtml(html, tid: tid, page: page);
    }
    try {
      final sendPort = await _ensureStarted();
      final id = _nextId++;
      final completer = Completer<_WorkerResponse>();
      _pending[id] = completer;
      sendPort.send(
        _WorkerRequest(
          id: id,
          kind: 'desktopHtml',
          html: html,
          tid: tid,
          page: page,
        ),
      );
      final resp = await completer.future;
      if (resp.error != null) {
        throw resp.error!;
      }
      return resp.detailData;
    } catch (_) {
      return NgaHtmlTopicParser.parseTopicHtml(html, tid: tid, page: page);
    }
  }

  /// 同步解析实现（供常驻 Worker 与回退路径共用，保证行为 100% 一致）。
  static AppSignedParseOutcome parseAppSignedBytesSync(
    Uint8List rawBytes, {
    required int? tid,
    required int page,
    int? pid,
    int statusCode = 200,
  }) {
    final body = utf8.decode(rawBytes, allowMalformed: true);
    dynamic decoded;
    try {
      decoded = json.decode(body);
    } catch (_) {
      return AppSignedParseOutcome(
        formatErrorMessage: '官方 App 通道返回非 JSON（HTTP $statusCode）',
      );
    }
    if (decoded is! Map) {
      return const AppSignedParseOutcome(
        formatErrorMessage: '官方 App 通道返回结构异常',
      );
    }
    final map = Map<String, dynamic>.from(decoded);
    if (map['error_code']?.toString() == '15') {
      return const AppSignedParseOutcome(
        serverErrorMessage: '访问过于频繁，请稍后再试',
      );
    }

    final html = map['html']?.toString() ?? '';
    final template = map['template']?.toString() ?? '';
    final msg = map['msg']?.toString() ?? '';

    if (html.isNotEmpty) {
      final looksLikeError = template == 'std_error' ||
          (html.contains('<!--msginfostart-->') &&
              !html.contains('commonui.postArg.proc('));
      if (looksLikeError) {
        final text =
            _extractMsgInfo(html) ?? (msg.isEmpty ? 'NGA 返回错误页面' : msg);
        return AppSignedParseOutcome(serverErrorMessage: text);
      }
      final parsed = NgaHtmlTopicParser.parseTopicHtml(
        html,
        tid: tid,
        page: page,
      );
      if (parsed != null) {
        return AppSignedParseOutcome(data: parsed);
      }
      if (pid != null && template == 'read') {
        return const AppSignedParseOutcome(serverErrorMessage: '目标楼层已删除或不可见');
      }
      return const AppSignedParseOutcome(
        formatErrorMessage: '官方 App 通道 HTML 未提取到有效楼层',
      );
    }

    if (msg.isNotEmpty) {
      return AppSignedParseOutcome(serverErrorMessage: msg);
    }
    return const AppSignedParseOutcome(formatErrorMessage: '官方 App 通道返回空内容');
  }

  static String? _extractMsgInfo(String html) {
    final match = RegExp(
      r'<!--msginfostart-->(.*?)<!--msginfoend-->',
      dotAll: true,
    ).firstMatch(html);
    if (match == null) return null;
    final plain = match
        .group(1)!
        .replaceAll(RegExp(r'<[^>]+>'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    return plain.isEmpty ? null : plain;
  }

  static void _workerMain(SendPort mainSendPort) {
    final port = ReceivePort();
    mainSendPort.send(port.sendPort);

    port.listen((message) {
      if (message is! _WorkerRequest) return;
      try {
        if (message.kind == 'appSigned') {
          final bytes =
              message.rawBytes?.materialize().asUint8List() ?? Uint8List(0);
          final outcome = parseAppSignedBytesSync(
            bytes,
            tid: message.tid,
            page: message.page,
            pid: message.pid,
            statusCode: message.statusCode,
          );
          mainSendPort.send(
            _WorkerResponse(id: message.id, appOutcome: outcome),
          );
        } else {
          final detail = NgaHtmlTopicParser.parseTopicHtml(
            message.html ?? '',
            tid: message.tid,
            page: message.page,
          );
          mainSendPort.send(
            _WorkerResponse(id: message.id, detailData: detail),
          );
        }
      } catch (e) {
        mainSendPort.send(_WorkerResponse(id: message.id, error: e));
      }
    });
  }
}
