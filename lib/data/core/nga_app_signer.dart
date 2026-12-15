import 'dart:convert';

/// NGA 官方 Android App 签名工具。
///
/// 零外部依赖：仅使用 `dart:convert` 的 UTF-8 编码与标准 RFC 1321 MD5 实现。
/// 用于向 `https://ngabbs.com/read.php` 以 `__output=17` 请求 UTF-8 HTML 包装，
/// 相比旧网页 JSON 接口更不容易被服务端截断。
class NgaAppSigner {
  NgaAppSigner._();

  static const String appId = _defaultAppId;
  static const String secret = '392e916a6d1d8b7523e2701470000c30bc2165a1';
  static const String appApiBaseUrl = 'https://ngabbs.com';

  static const String _defaultAppId = '1010';

  static const String _defaultUserAgent =
      'Mozilla/5.0 (Linux; Android 10; NOH-AN00 Build/HUAWEINOH-AN00; wv) '
      'AppleWebKit/537.36 (KHTML, like Gecko) Version/4.0 '
      'Chrome/83.0.4103.106 Mobile Safari/537.36 Nga_Official/7.17.17';

  /// 标准 RFC 1321 MD5，返回 32 位小写十六进制字符串。
  static String md5Hex(String data) {
    final bytes = utf8.encode(data);
    final bitLength = bytes.length * 8;
    final buffer = <int>[...bytes, 0x80];
    while (buffer.length % 64 != 56) {
      buffer.add(0);
    }
    for (var i = 0; i < 8; i++) {
      buffer.add((bitLength >> (8 * i)) & 0xff);
    }

    var a0 = 0x67452301;
    var b0 = 0xefcdab89;
    var c0 = 0x98badcfe;
    var d0 = 0x10325476;

    for (var offset = 0; offset < buffer.length; offset += 64) {
      final words = List<int>.generate(16, (i) {
        final base = offset + i * 4;
        return buffer[base] |
            (buffer[base + 1] << 8) |
            (buffer[base + 2] << 16) |
            (buffer[base + 3] << 24);
      });

      var a = a0;
      var b = b0;
      var c = c0;
      var d = d0;

      for (var i = 0; i < 64; i++) {
        int f;
        int g;
        if (i < 16) {
          f = (b & c) | ((~b & 0xffffffff) & d);
          g = i;
        } else if (i < 32) {
          f = (d & b) | ((~d & 0xffffffff) & c);
          g = (5 * i + 1) % 16;
        } else if (i < 48) {
          f = b ^ c ^ d;
          g = (3 * i + 5) % 16;
        } else {
          f = c ^ (b | (~d & 0xffffffff));
          g = (7 * i) % 16;
        }

        f = (f + a + _k[i] + words[g]) & 0xffffffff;
        a = d;
        d = c;
        c = b;
        final rotate = _shifts[i];
        b = (b + (((f << rotate) & 0xffffffff) | (f >>> (32 - rotate)))) &
            0xffffffff;
      }

      a0 = (a0 + a) & 0xffffffff;
      b0 = (b0 + b) & 0xffffffff;
      c0 = (c0 + c) & 0xffffffff;
      d0 = (d0 + d) & 0xffffffff;
    }

    final digest = StringBuffer();
    for (final word in [a0, b0, c0, d0]) {
      for (var i = 0; i < 4; i++) {
        digest.write(((word >> (8 * i)) & 0xff).toRadixString(16).padLeft(2, '0'));
      }
    }
    return digest.toString();
  }

  /// 计算 NGA App 请求签名。
  static String makeSign({
    String appId = _defaultAppId,
    String accessUid = '',
    String accessToken = '',
    String signParams = '',
    String? ts,
    String? secret,
  }) {
    final timestamp = _resolveTimestamp(ts);
    final signSecret = secret ?? NgaAppSigner.secret;
    return md5Hex(
      '$appId$accessUid$accessToken$signParams$timestamp$signSecret',
    );
  }

  /// 计算通知 / 私信接口使用的 `__ngaClientChecksum`。
  ///
  /// 公式（10 位秒级时间戳）：
  /// ```
  /// salt1 = '161c8c015f912abf4434c3263279c296'
  /// salt2 = '12d6af9da0f1fe4e3c87f76ce0aec149'
  /// md51  = md5Hex(salt1 + ts)
  /// md52  = md5Hex(md51 + salt2)
  /// return md5Hex(uid + md52 + ts) + ts
  /// ```
  static String makeClientChecksum(String uid, {String? ts}) {
    const salt1 = '161c8c015f912abf4434c3263279c296';
    const salt2 = '12d6af9da0f1fe4e3c87f76ce0aec149';
    final timestamp = _resolveTimestamp(ts);
    final md51 = md5Hex('$salt1$timestamp');
    final md52 = md5Hex('$md51$salt2');
    return '${md5Hex('$uid$md52$timestamp')}$timestamp';
  }

  /// 构造带签名的表单字段（不含 `Content-Type` 以外的业务头）。
  static Map<String, String> buildSignedFields({
    required Map<String, String> params,
    String accessUid = '',
    String accessToken = '',
    String signParams = '',
    String output = '17',
    String inchst = 'utf-8',
    String? ts,
  }) {
    final timestamp = _resolveTimestamp(ts);
    final fields = <String, String>{
      '__output': output,
      '__inchst': inchst,
      'app_id': _defaultAppId,
      'access_uid': accessUid,
      'access_token': accessToken,
      't': timestamp,
      'sign': makeSign(
        accessUid: accessUid,
        accessToken: accessToken,
        signParams: signParams,
        ts: timestamp,
      ),
    };
    fields.addAll(params);
    return fields;
  }

  /// 将字段编码为 `application/x-www-form-urlencoded` 请求体。
  static String encodeFormBody(Map<String, String> fields) =>
      Uri(queryParameters: fields).query;

  /// App 请求头。**刻意不包含 `Content-Type`**，避免 Dio 5 在
  /// `contentType` 与 headers 同时提供时抛出重复设置异常。
  static Map<String, String> buildSignedHeaders() => const {
        'User-Agent': _defaultUserAgent,
        'X-Requested-With': 'gov.pianzong.androidnga',
        'X-USER-AGENT': 'Nga_Official/7.17.17(HUAWEI NOH-AN00;Android 10)',
        'X-NGA-CHANNEL': 'official',
        'X-NGA-VERSION-NAME': '7.17.17',
        'X-NGA-VERSION-CODE': '71717',
        'Referer': 'https://ngabbs.com/',
      };

  static String _resolveTimestamp(String? ts) {
    if (ts != null && ts.isNotEmpty) return ts;
    return (DateTime.now().millisecondsSinceEpoch ~/ 1000).toString();
  }

  static const List<int> _shifts = [
    7, 12, 17, 22, 7, 12, 17, 22, 7, 12, 17, 22, 7, 12, 17, 22, //
    5, 9, 14, 20, 5, 9, 14, 20, 5, 9, 14, 20, 5, 9, 14, 20, //
    4, 11, 16, 23, 4, 11, 16, 23, 4, 11, 16, 23, 4, 11, 16, 23, //
    6, 10, 15, 21, 6, 10, 15, 21, 6, 10, 15, 21, 6, 10, 15, 21, //
  ];

  static const List<int> _k = [
    0xd76aa478, 0xe8c7b756, 0x242070db, 0xc1bdceee, //
    0xf57c0faf, 0x4787c62a, 0xa8304613, 0xfd469501, //
    0x698098d8, 0x8b44f7af, 0xffff5bb1, 0x895cd7be, //
    0x6b901122, 0xfd987193, 0xa679438e, 0x49b40821, //
    0xf61e2562, 0xc040b340, 0x265e5a51, 0xe9b6c7aa, //
    0xd62f105d, 0x02441453, 0xd8a1e681, 0xe7d3fbc8, //
    0x21e1cde6, 0xc33707d6, 0xf4d50d87, 0x455a14ed, //
    0xa9e3e905, 0xfcefa3f8, 0x676f02d9, 0x8d2a4c8a, //
    0xfffa3942, 0x8771f681, 0x6d9d6122, 0xfde5380c, //
    0xa4beea44, 0x4bdecfa9, 0xf6bb4b60, 0xbebfbc70, //
    0x289b7ec6, 0xeaa127fa, 0xd4ef3085, 0x04881d05, //
    0xd9d4d039, 0xe6db99e5, 0x1fa27cf8, 0xc4ac5665, //
    0xf4292244, 0x432aff97, 0xab9423a7, 0xfc93a039, //
    0x655b59c3, 0x8f0ccc92, 0xffeff47d, 0x85845dd1, //
    0x6fa87e4f, 0xfe2ce6e0, 0xa3014314, 0x4e0811a1, //
    0xf7537e82, 0xbd3af235, 0x2ad7d2bb, 0xeb86d391, //
  ];
}
