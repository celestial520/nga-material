import 'dart:async';
import 'dart:convert';
import 'dart:isolate';
import 'dart:typed_data';

import '../../core/app_logger.dart';
import '../hupu/hupu_models.dart';
import '../hupu/hupu_parser.dart';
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
    this.hupuTid,
    this.boardSlug,
    this.boardName,
    required this.page,
    this.pid,
    this.statusCode = 200,
  });

  final int id;
  // 'appSigned' | 'desktopHtml' | 'hupuThreadApi' | 'hupuThreadHtml' | 'hupuBoardHtml' | 'hupuSearchHtml'
  final String kind;
  final TransferableTypedData? rawBytes;
  final String? html;
  final int? tid;
  final String? hupuTid;
  final String? boardSlug;
  final String? boardName;
  final int page;
  final int? pid;
  final int statusCode;
}

class _WorkerResponse {
  const _WorkerResponse({
    required this.id,
    this.appOutcome,
    this.detailData,
    this.hupuDetail,
    this.hupuListPage,
    this.error,
  });

  final int id;
  final AppSignedParseOutcome? appOutcome;
  final TopicDetailData? detailData;
  final HupuTopicDetail? hupuDetail;
  final HupuTopicListPage? hupuListPage;
  final Object? error;
}

/// 常驻后台帖子解析 Isolate 单例。
///
/// 相比 `compute()` 每次开帖都冷启动新 Isolate 并触发 GC 抖动，
/// 常驻 Worker 只初始化一次，所有后续开帖零启动开销、主线程零阻塞。
class TopicParseWorker {
  TopicParseWorker._();

  static final TopicParseWorker instance = TopicParseWorker._();

  static const Duration _requestTimeout = Duration(seconds: 10);

  SendPort? _sendPort;
  Future<SendPort>? _starting;
  ReceivePort? _receivePort;
  ReceivePort? _exitPort;
  ReceivePort? _errorPort;
  Isolate? _isolate;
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

  void _resetWorker(Object reason, {Completer<SendPort>? ready}) {
    _sendPort = null;
    _starting = null;
    _isolate = null;
    _receivePort?.close();
    _receivePort = null;
    _exitPort?.close();
    _exitPort = null;
    _errorPort?.close();
    _errorPort = null;

    if (ready != null && !ready.isCompleted) {
      ready.completeError(reason);
    }

    if (_pending.isNotEmpty) {
      final pendingCopy = List<Completer<_WorkerResponse>>.from(_pending.values);
      _pending.clear();
      for (final completer in pendingCopy) {
        if (!completer.isCompleted) {
          completer.completeError(reason);
        }
      }
    }
  }

  Future<SendPort> _start() async {
    final ready = Completer<SendPort>();
    final receivePort = ReceivePort();
    final exitPort = ReceivePort();
    final errorPort = ReceivePort();
    _receivePort = receivePort;
    _exitPort = exitPort;
    _errorPort = errorPort;

    receivePort.listen((message) {
      if (message is SendPort) {
        _sendPort = message;
        if (!ready.isCompleted) ready.complete(message);
        return;
      }
      if (message is _WorkerResponse) {
        final completer = _pending.remove(message.id);
        if (completer != null && !completer.isCompleted) {
          completer.complete(message);
        }
      }
    });

    exitPort.listen((_) {
      if (identical(_exitPort, exitPort)) {
        _resetWorker(StateError('TopicParseWorker exited'), ready: ready);
      }
    });

    errorPort.listen((err) {
      if (identical(_errorPort, errorPort)) {
        _resetWorker(StateError('TopicParseWorker error: $err'), ready: ready);
      }
    });

    try {
      _isolate = await Isolate.spawn(
        _workerMain,
        receivePort.sendPort,
        onExit: exitPort.sendPort,
        onError: errorPort.sendPort,
        debugName: 'NgaTopicParseWorker',
      );
      return await ready.future.timeout(_requestTimeout);
    } catch (e) {
      _isolate?.kill(priority: Isolate.immediate);
      _resetWorker(e, ready: ready);
      rethrow;
    }
  }

  /// 仅用于测试验证 Worker 意外退出后的自愈重启能力。
  void debugTerminateForTest() {
    _isolate?.kill(priority: Isolate.immediate);
  }

  Future<_WorkerResponse> _dispatch(_WorkerRequest request) async {
    final sendPort = await _ensureStarted();
    final completer = Completer<_WorkerResponse>();
    _pending[request.id] = completer;
    try {
      sendPort.send(request);
      return await completer.future.timeout(_requestTimeout);
    } finally {
      _pending.remove(request.id);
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
      final resp = await _dispatch(
        _WorkerRequest(
          id: _nextId++,
          kind: 'appSigned',
          rawBytes: TransferableTypedData.fromList([bytes]),
          tid: tid,
          page: page,
          pid: pid,
          statusCode: statusCode,
        ),
      );
      if (resp.error != null) {
        throw resp.error!;
      }
      return resp.appOutcome ?? const AppSignedParseOutcome();
    } catch (_) {
      // Isolate 不可用或超时时安全回退同步解析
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
      final resp = await _dispatch(
        _WorkerRequest(
          id: _nextId++,
          kind: 'desktopHtml',
          html: html,
          tid: tid,
          page: page,
        ),
      );
      if (resp.error != null) {
        throw resp.error!;
      }
      return resp.detailData;
    } catch (_) {
      return NgaHtmlTopicParser.parseTopicHtml(html, tid: tid, page: page);
    }
  }

  Future<T> _dispatchHupuBytes<T>({
    required List<int> rawBytes,
    required int syncThreshold,
    required _WorkerRequest Function(int id, TransferableTypedData data)
    buildRequest,
    required T Function(_WorkerResponse resp) extractResult,
    required T Function(Uint8List bytes) fallbackSync,
    required String label,
  }) async {
    final bytes = rawBytes is Uint8List ? rawBytes : Uint8List.fromList(rawBytes);
    if (bytes.length <= syncThreshold) {
      return fallbackSync(bytes);
    }
    try {
      final resp = await _dispatch(
        buildRequest(_nextId++, TransferableTypedData.fromList([bytes])),
      );
      if (resp.error != null) throw resp.error!;
      return extractResult(resp);
    } catch (e) {
      AppLogger.instance.warn(
        'TopicParseWorker',
        '$label Isolate 解析失败，回退主线程: $e',
      );
      return fallbackSync(bytes);
    }
  }

  /// 在后台常驻 Isolate 中解码并解析虎扑 v2 API JSON 字节流。
  Future<HupuTopicDetail?> parseHupuThreadApiBytes(
    List<int> rawBytes, {
    required String tid,
    required int page,
  }) => _dispatchHupuBytes<HupuTopicDetail?>(
    rawBytes: rawBytes,
    syncThreshold: 2048,
    label: 'hupuThreadApi',
    buildRequest: (id, data) => _WorkerRequest(
      id: id,
      kind: 'hupuThreadApi',
      rawBytes: data,
      hupuTid: tid,
      page: page,
    ),
    extractResult: (resp) => resp.hupuDetail,
    fallbackSync: (bytes) =>
        parseHupuThreadApiBytesSync(bytes, tid: tid, page: page),
  );

  /// 在后台常驻 Isolate 中解码并解析虎扑帖子 SSR HTML 字节流。
  Future<HupuTopicDetail?> parseHupuThreadHtmlBytes(
    List<int> rawBytes, {
    required String tid,
    required int page,
  }) => _dispatchHupuBytes<HupuTopicDetail?>(
    rawBytes: rawBytes,
    syncThreshold: 4096,
    label: 'hupuThreadHtml',
    buildRequest: (id, data) => _WorkerRequest(
      id: id,
      kind: 'hupuThreadHtml',
      rawBytes: data,
      hupuTid: tid,
      page: page,
    ),
    extractResult: (resp) => resp.hupuDetail,
    fallbackSync: (bytes) =>
        parseHupuThreadHtmlBytesSync(bytes, tid: tid, page: page),
  );

  /// 在后台常驻 Isolate 中解码并解析虎扑版块帖子列表 SSR HTML 字节流。
  Future<HupuTopicListPage> parseHupuBoardHtmlBytes(
    List<int> rawBytes, {
    required String boardSlug,
    String? boardName,
    required int page,
  }) => _dispatchHupuBytes<HupuTopicListPage>(
    rawBytes: rawBytes,
    syncThreshold: 4096,
    label: 'hupuBoardHtml',
    buildRequest: (id, data) => _WorkerRequest(
      id: id,
      kind: 'hupuBoardHtml',
      rawBytes: data,
      boardSlug: boardSlug,
      boardName: boardName,
      page: page,
    ),
    extractResult: (resp) =>
        resp.hupuListPage ??
        HupuTopicListPage(topics: const [], page: page, hasMore: false),
    fallbackSync: (bytes) => parseHupuBoardHtmlBytesSync(
      bytes,
      boardSlug: boardSlug,
      boardName: boardName,
      page: page,
    ),
  );

  /// 在后台常驻 Isolate 中解码并解析虎扑搜索结果 HTML 字节流。
  Future<HupuTopicListPage> parseHupuSearchHtmlBytes(
    List<int> rawBytes, {
    required int page,
  }) => _dispatchHupuBytes<HupuTopicListPage>(
    rawBytes: rawBytes,
    syncThreshold: 4096,
    label: 'hupuSearchHtml',
    buildRequest: (id, data) => _WorkerRequest(
      id: id,
      kind: 'hupuSearchHtml',
      rawBytes: data,
      page: page,
    ),
    extractResult: (resp) =>
        resp.hupuListPage ??
        HupuTopicListPage(topics: const [], page: page, hasMore: false),
    fallbackSync: (bytes) => parseHupuSearchHtmlBytesSync(bytes, page: page),
  );

  static HupuTopicDetail? parseHupuThreadApiBytesSync(
    Uint8List rawBytes, {
    required String tid,
    required int page,
  }) {
    if (rawBytes.isEmpty) return null;
    final raw = utf8.decode(rawBytes, allowMalformed: true).trimLeft();
    if (!raw.startsWith('{')) return null;
    try {
      final decoded = json.decode(raw);
      if (decoded is Map<String, dynamic>) {
        return HupuParser.parseThreadApiJson(decoded, tid: tid, page: page);
      }
      if (decoded is Map) {
        return HupuParser.parseThreadApiJson(
          Map<String, dynamic>.from(decoded),
          tid: tid,
          page: page,
        );
      }
    } catch (_) {}
    return null;
  }

  static HupuTopicDetail? parseHupuThreadHtmlBytesSync(
    Uint8List rawBytes, {
    required String tid,
    required int page,
  }) {
    if (rawBytes.isEmpty) return null;
    final html = utf8.decode(rawBytes, allowMalformed: true);
    return HupuParser.parseThreadHtml(html, tid: tid, page: page);
  }

  static HupuTopicListPage parseHupuBoardHtmlBytesSync(
    Uint8List rawBytes, {
    required String boardSlug,
    String? boardName,
    required int page,
  }) {
    if (rawBytes.isEmpty) {
      return HupuTopicListPage(topics: const [], page: page, hasMore: false);
    }
    final html = utf8.decode(rawBytes, allowMalformed: true);
    return HupuParser.parseBoardTopics(
      html,
      boardSlug: boardSlug,
      boardName: boardName,
      page: page,
    );
  }

  static HupuTopicListPage parseHupuSearchHtmlBytesSync(
    Uint8List rawBytes, {
    required int page,
  }) {
    if (rawBytes.isEmpty) {
      return HupuTopicListPage(topics: const [], page: page, hasMore: false);
    }
    final html = utf8.decode(rawBytes, allowMalformed: true);
    return HupuParser.parseSearchHtml(html, page: page);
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
        } else if (message.kind == 'hupuThreadApi') {
          final bytes =
              message.rawBytes?.materialize().asUint8List() ?? Uint8List(0);
          final detail = parseHupuThreadApiBytesSync(
            bytes,
            tid: message.hupuTid ?? '',
            page: message.page,
          );
          mainSendPort.send(
            _WorkerResponse(id: message.id, hupuDetail: detail),
          );
        } else if (message.kind == 'hupuThreadHtml') {
          final bytes =
              message.rawBytes?.materialize().asUint8List() ?? Uint8List(0);
          final detail = parseHupuThreadHtmlBytesSync(
            bytes,
            tid: message.hupuTid ?? '',
            page: message.page,
          );
          mainSendPort.send(
            _WorkerResponse(id: message.id, hupuDetail: detail),
          );
        } else if (message.kind == 'hupuBoardHtml') {
          final bytes =
              message.rawBytes?.materialize().asUint8List() ?? Uint8List(0);
          final listPage = parseHupuBoardHtmlBytesSync(
            bytes,
            boardSlug: message.boardSlug ?? '',
            boardName: message.boardName,
            page: message.page,
          );
          mainSendPort.send(
            _WorkerResponse(id: message.id, hupuListPage: listPage),
          );
        } else if (message.kind == 'hupuSearchHtml') {
          final bytes =
              message.rawBytes?.materialize().asUint8List() ?? Uint8List(0);
          final listPage = parseHupuSearchHtmlBytesSync(
            bytes,
            page: message.page,
          );
          mainSendPort.send(
            _WorkerResponse(id: message.id, hupuListPage: listPage),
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
