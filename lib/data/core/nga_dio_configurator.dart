import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:dio/io.dart';
import 'package:fast_gbk/fast_gbk.dart';
import 'package:flutter/foundation.dart';

import '../../core/app_logger.dart';
import '../../core/code_utils.dart' as code_utils;
import '../../core/nga_domains.dart';
import '../models/user.dart';

const String kTagCid = 'ngaPassportCid';
const String kTagUid = 'ngaPassportUid';
const String kTagUserName = 'ngaPassportUrlencodedUname';

enum NgaDioErrorKind { parseFailure, serverError }

class NgaDioException extends DioException {
  NgaDioException({
    required super.requestOptions,
    required this.kind,
    super.response,
    super.error,
    super.message,
    super.type = DioExceptionType.unknown,
    this.isTruncated = false,
    this.partialRawBody,
  });

  final NgaDioErrorKind kind;
  final bool isTruncated;
  final String? partialRawBody;

  @override
  String toString() {
    final text = error ?? message;
    if (text != null && text.toString().isNotEmpty) {
      return text.toString();
    }
    return super.toString();
  }
}

class NgaDioConfigurator {
  NgaDioConfigurator(this._loadDefaultUser);

  static const String rawResponseKey = 'nga_raw_response';
  static const String textResponseKey = 'nga_text_response';
  static const String skipLoginCookieKey = 'nga_skip_login_cookie';

  static bool isParseFailure(Object error) =>
      error is NgaDioException && error.kind == NgaDioErrorKind.parseFailure;

  static bool isExplicitServerError(Object error) =>
      error is NgaDioException && error.kind == NgaDioErrorKind.serverError;

  final Future<CacheUser?> Function() _loadDefaultUser;
  final GbkCodec _gbk = const GbkCodec(allowMalformed: true);

  void configure(Dio dio) {
    dio.options.connectTimeout = const Duration(milliseconds: 12000);
    dio.options.receiveTimeout = const Duration(milliseconds: 12000);
    dio.options.responseType = ResponseType.bytes;
    dio.options.headers['Accept-Encoding'] = 'gzip';
    dio.options.headers['Cache-Control'] = 'max-age=0';
    dio.options.headers['Connection'] = 'Keep-Alive';
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: _handleRequest,
        onResponse: _handleResponse,
        onError: _handleError,
      ),
    );
  }

  static void resetConnectionPool(Dio dio) {
    final adapter = dio.httpClientAdapter;
    if (adapter is IOHttpClientAdapter) {
      adapter.close(force: false);
      dio.httpClientAdapter = IOHttpClientAdapter();
    }
  }

  Future<void> _handleRequest(
    RequestOptions options,
    RequestInterceptorHandler handler,
  ) async {
    final skipCookie = options.extra[skipLoginCookieKey] == true;
    if (shouldAttachLoginCookie(options)) {
      if (!skipCookie && options.headers['Cookie'] == null) {
        final user = await _loadDefaultUser();
        if (user != null) {
          options.headers['Cookie'] =
              '$kTagUid=${user.uid};$kTagCid=${user.cid}';
        }
      }
      if (options.headers['Referer'] == null) {
        final referer = options.baseUrl.isNotEmpty
            ? options.baseUrl
            : (options.uri.hasScheme ? '${options.uri.origin}/' : '');
        if (referer.isNotEmpty) {
          options.headers['Referer'] = referer;
        }
      }
      if (!skipCookie && options.headers['X-User-Agent'] == null) {
        final ua = options.headers['User-Agent']?.toString();
        if (ua != null && ua.isNotEmpty && !ua.startsWith('Mozilla/')) {
          options.headers['X-User-Agent'] = ua;
        }
      }
    }
    handler.next(options);
  }

  static bool shouldAttachLoginCookie(RequestOptions options) {
    final host = options.uri.host.toLowerCase();
    if (host.isEmpty) return false;
    if (isNgaHost(host)) return true;
    final baseHost = Uri.tryParse(options.baseUrl)?.host.toLowerCase() ?? '';
    return baseHost.isNotEmpty && host == baseHost;
  }

  Future<void> _handleResponse(
    Response response,
    ResponseInterceptorHandler handler,
  ) async {
    if (response.requestOptions.extra[rawResponseKey] == true) {
      handler.next(response);
      return;
    }
    if (response.requestOptions.extra[textResponseKey] == true) {
      final data = response.data;
      if (data is List<int>) {
        response.data = _shouldPreferUtf8(response)
            ? utf8.decode(data, allowMalformed: true)
            : _gbk.decode(data);
      } else if (data != null && data is! String) {
        response.data = data.toString();
      }
      handler.next(response);
      return;
    }

    final rawContentType =
        response.headers.value(Headers.contentTypeHeader) ?? '';
    final utf8Probe = _probeUtf8(response);
    final preferUtf8 = utf8Probe.preferUtf8;
    final raw = response.data;
    response.headers.set('Content-Type', 'application/json; charset=GBK');

    String? decodeErr;
    var body = _formatResponseBody(
      response,
      preferUtf8: preferUtf8,
      preDecodedUtf8: utf8Probe.decoded,
    );
    var map = _tryDecodeMap(body, onFailure: (e) => decodeErr = e);
    if (map == null && raw is List<int>) {
      final altBody = _formatResponseBody(response, preferUtf8: !preferUtf8);
      final altMap = _tryDecodeMap(altBody, onFailure: (e) => decodeErr ??= e);
      if (altMap != null) {
        body = altBody;
        map = altMap;
      }
    }
    if (map == null) {
      if (_expectsJsonResponse(response.requestOptions, body)) {
        final hasCookie = response.requestOptions.headers['Cookie'] != null;
        final trimmed = body.trim();
        final isTruncated =
            trimmed.startsWith('{') && !trimmed.endsWith('}');
        final hint = _extractParseFailureHint(response.statusCode, trimmed);
        final message = isTruncated && !hasCookie
            ? '未登录时服务端返回数据不完整，请登录后重试'
            : isTruncated
            ? 'NGA 服务端返回被截断的残缺数据，请稍后重试'
            : '服务端返回数据解析失败$hint，请稍后重试';
        AppLogger.instance.error(
          'Dio',
          'JSON解析失败: ${response.requestOptions.uri}',
          detail: _buildParseLogDetail(
            statusCode: response.statusCode,
            contentType: rawContentType,
            preferUtf8: preferUtf8,
            hasCookie: hasCookie,
            rawByteLength: raw is List<int> ? raw.length : body.length,
            trimmedBody: trimmed,
            decodeError: decodeErr,
          ),
        );
        handler.reject(
          NgaDioException(
            requestOptions: response.requestOptions,
            response: response,
            error: message,
            message: message,
            kind: NgaDioErrorKind.parseFailure,
            isTruncated: isTruncated,
            partialRawBody: isTruncated ? trimmed : null,
          ),
        );
        return;
      }
      response.data = body;
      handler.next(response);
      return;
    }

    final serverError = _preHandleServerError(response, map);
    if (serverError != null) {
      AppLogger.instance.warn(
        'Dio',
        '服务端返回业务错误: ${response.requestOptions.uri}',
        detail: '${serverError.error}',
      );
      handler.reject(serverError);
      return;
    }
    response.data = map.containsKey('data') ? map['data'] : map;
    handler.next(response);
  }

  Future<void> _handleError(
    DioException e,
    ErrorInterceptorHandler handler,
  ) async {
    debugPrint('[dio] $e');
    if (e.error is IOException) {
      AppLogger.instance.error(
        'Dio',
        '网络IO异常: ${e.requestOptions.uri}',
        detail: '${e.error}',
      );
      handler.next(
        DioException(
          requestOptions: e.requestOptions,
          error: '网络错误，请检查连接后重试',
          type: DioExceptionType.unknown,
        ),
      );
      return;
    }
    if (e.requestOptions.extra[rawResponseKey] == true ||
        e.requestOptions.extra[textResponseKey] == true ||
        e.response?.data == null) {
      AppLogger.instance.error(
        'Dio',
        '请求失败(${e.type.name}): ${e.requestOptions.uri}',
        detail: '${e.message ?? e.error ?? e}',
      );
      handler.next(e);
      return;
    }
    final body = _formatResponseBody(e.response!);
    final map = _tryDecodeMap(body);
    if (map == null) {
      AppLogger.instance.error(
        'Dio',
        'HTTP ${e.response?.statusCode ?? e.type.name}: ${e.requestOptions.uri}',
        detail: body.length > 800 ? body.substring(0, 800) : body,
      );
      handler.next(e);
      return;
    }
    final serverErr = _preHandleServerError(e.response, map);
    if (serverErr != null) {
      AppLogger.instance.warn(
        'Dio',
        'HTTP ${e.response?.statusCode} 服务端错误: ${e.requestOptions.uri}',
        detail: '${serverErr.error}',
      );
    }
    handler.next(serverErr ?? e);
  }

  bool _expectsJsonResponse(RequestOptions options, String responseBody) {
    final path = options.path;
    if (path.contains('__output=') ||
        path.contains('lite=js') ||
        options.queryParameters.containsKey('__output') ||
        options.queryParameters['lite'] == 'js') {
      return true;
    }
    return responseBody.trimLeft().startsWith('{');
  }

  bool _shouldPreferUtf8(Response response) => _probeUtf8(response).preferUtf8;

  /// 单次 UTF-8 探测并缓存解码结果，避免 `_formatResponseBody` 重复执行 `utf8.decode`。
  ({bool preferUtf8, String? decoded}) _probeUtf8(Response response) {
    final contentType =
        response.headers.value(Headers.contentTypeHeader)?.toLowerCase() ?? '';
    if (contentType.contains('utf-8') || contentType.contains('utf8')) {
      return (preferUtf8: true, decoded: null);
    }
    if (contentType.contains('gbk') || contentType.contains('gb2312')) {
      return (preferUtf8: false, decoded: null);
    }
    final raw = response.data;
    if (raw is! List<int>) return (preferUtf8: false, decoded: null);
    final hasNonAscii = raw.any((b) => b >= 0x80);
    if (!hasNonAscii) return (preferUtf8: false, decoded: null);
    try {
      final decoded = utf8.decode(raw, allowMalformed: false);
      final lower = decoded.toLowerCase();
      if (lower.contains('charset=gbk') || lower.contains('charset=gb2312')) {
        return (preferUtf8: false, decoded: null);
      }
      return (preferUtf8: true, decoded: decoded);
    } catch (_) {
      return (preferUtf8: false, decoded: null);
    }
  }

  Map<String, dynamic>? _tryDecodeMap(
    String body, {
    void Function(String error)? onFailure,
  }) {
    final candidates = <String>[
      body,
      code_utils.stripTrailingJsonCommas(
        code_utils.sanitizeJsonControlChars(
          code_utils.extractOuterJsonObject(body),
        ),
      ),
    ];
    String? lastError;
    for (final candidate in candidates) {
      final map = _decodeJsonMap(candidate, onError: (e) => lastError = e);
      if (map != null) return map;
    }
    final repaired = code_utils.fixUnquotedJsonKeys(candidates.last);
    final repairedMap = _decodeJsonMap(repaired, onError: (e) => lastError = e);
    if (repairedMap == null && lastError != null) {
      onFailure?.call(lastError!);
    }
    return repairedMap;
  }

  Map<String, dynamic>? _decodeJsonMap(
    String candidate, {
    void Function(String error)? onError,
  }) {
    if (candidate.isEmpty) return null;
    try {
      final decoded = json.decode(candidate);
      if (decoded is Map<String, dynamic>) return decoded;
      if (decoded is Map) return Map<String, dynamic>.from(decoded);
    } catch (e) {
      if (e is FormatException && e.offset != null) {
        final pos = e.offset!.clamp(0, candidate.length);
        final start = (pos - 40).clamp(0, candidate.length);
        final end = (pos + 60).clamp(0, candidate.length);
        final snippet = candidate
            .substring(start, end)
            .replaceAll('\n', r'\n')
            .replaceAll('\r', r'\r');
        onError?.call('${e.message} @offset=$pos near "$snippet"');
      } else {
        onError?.call('$e');
      }
    }
    return null;
  }

  String _buildParseLogDetail({
    required int? statusCode,
    required String contentType,
    required bool preferUtf8,
    required bool hasCookie,
    required int rawByteLength,
    required String trimmedBody,
    String? decodeError,
  }) {
    final head = trimmedBody.length > 800
        ? trimmedBody.substring(0, 800)
        : trimmedBody;
    final tail = trimmedBody.length > 1050
        ? trimmedBody.substring(trimmedBody.length - 250)
        : '';
    return [
      'status=$statusCode contentType="$contentType" preferUtf8=$preferUtf8 hasCookie=$hasCookie bytes=$rawByteLength len=${trimmedBody.length}',
      if (decodeError != null) 'decodeError: $decodeError',
      'bodyHead: $head',
      if (tail.isNotEmpty) 'bodyTail: $tail',
    ].join('\n');
  }

  String _extractParseFailureHint(int? statusCode, String trimmed) {
    final statusPrefix = statusCode != null && statusCode != 200
        ? 'HTTP $statusCode'
        : '';
    final alertMatch = RegExp(
      r'''alert\s*\(\s*['"]([^'"]+)['"]\s*\)''',
      caseSensitive: false,
    ).firstMatch(trimmed);
    final titleMatch = RegExp(
      r'<title[^>]*>(.*?)</title>',
      caseSensitive: false,
      dotAll: true,
    ).firstMatch(trimmed);
    final rawSnippet = (alertMatch?.group(1) ?? titleMatch?.group(1) ?? trimmed)
        .replaceAll(RegExp(r'<[^>]+>'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (rawSnippet.isEmpty) {
      return statusPrefix.isEmpty ? '' : '（$statusPrefix）';
    }
    final lower = rawSnippet.toLowerCase();
    if (lower.contains('cloudflare') || lower.contains('just a moment')) {
      return '（触发站方安全验证/Cloudflare，请稍后或在浏览器访问后再试）';
    }
    final shortSnippet =
        rawSnippet.length > 64 ? '${rawSnippet.substring(0, 64)}…' : rawSnippet;
    if (statusPrefix.isEmpty) return '（$shortSnippet）';
    return '（$statusPrefix: $shortSnippet）';
  }

  String _formatResponseBody(
    Response response, {
    bool preferUtf8 = false,
    String? preDecodedUtf8,
  }) {
    final raw = response.data;
    var body = raw is List<int>
        ? (preferUtf8
              ? (preDecodedUtf8 ?? utf8.decode(raw, allowMalformed: true))
              : _gbk.decode(raw))
        : raw?.toString() ?? '';
    if (body.startsWith('\uFEFF')) {
      body = body.substring(1);
    }
    body = body
        .replaceAll(
          RegExp(
            r"<html>\s*<head>\s*<meta[^>]*>\s*</head>\s*<body>\s*<script[^>]*>",
            caseSensitive: false,
          ),
          '',
        )
        .replaceAll(
          RegExp(r'</script>\s*</body>\s*</html>', caseSensitive: false),
          '',
        )
        .replaceAll(
          RegExp(r'window\.script_muti_get_var_store\s*=\s*'),
          '',
        )
        .trim();
    if (body.endsWith(';')) {
      body = body.substring(0, body.length - 1).trimRight();
    }
    if (_expectsJsonResponse(response.requestOptions, body)) {
      body = code_utils.sanitizeJsonControlChars(body);
      if (response.requestOptions.path.contains('__lib=noti') &&
          response.requestOptions.path.contains('__act=get_all')) {
        body = code_utils.fixUnquotedJsonKeys(body);
      }
    } else {
      body = code_utils.stripLow(body);
    }
    return body;
  }

  DioException? _preHandleServerError(
    Response? response,
    Map<String, dynamic> map,
  ) {
    if (response == null) return null;
    final data = map['data'];
    if (data is Map && data.containsKey('__MESSAGE')) {
      final rawMessage = data['__MESSAGE'];
      Object? msg;
      if (rawMessage is Map) {
        msg = rawMessage['1'] ?? rawMessage[1];
      } else if (rawMessage is List && rawMessage.length > 1) {
        msg = rawMessage[1];
      } else if (rawMessage is String) {
        msg = rawMessage;
      }
      return NgaDioException(
        requestOptions: response.requestOptions,
        response: response,
        error: msg,
        kind: NgaDioErrorKind.serverError,
      );
    }
    final errMsg = _extractErrorField(map['error']);
    if (errMsg != null) {
      return NgaDioException(
        requestOptions: response.requestOptions,
        response: response,
        error: errMsg,
        kind: NgaDioErrorKind.serverError,
      );
    }
    return null;
  }

  static String? _extractErrorField(dynamic rawError) {
    if (rawError is String) return rawError;
    if (rawError is Map) {
      final primary = rawError['0'] ?? rawError[0];
      if (primary is String) return primary;
      if (primary is num) return primary.toString();
      for (final entry in rawError.entries) {
        if (entry.key?.toString() == 'code') continue;
        if (entry.value is String && (entry.value as String).isNotEmpty) {
          return entry.value as String;
        }
      }
    }
    if (rawError is List) {
      for (final item in rawError) {
        if (item is String && item.isNotEmpty) return item;
      }
    }
    return null;
  }
}
