import 'package:dio/dio.dart';

import '../../core/code_utils.dart' as code_utils;

class MessageRepository {
  MessageRepository(this._dio);

  final Dio _dio;

  Future<String?> sendMessage({
    required List<String> recipients,
    required String subject,
    required String content,
    int? mid,
  }) async {
    final isNew = mid == null || mid == 0;
    final body = StringBuffer(
      '__lib=message&__act=message&__output=8&act=${isNew ? 'new' : 'reply'}',
    );
    final params = <String, String>{
      if (isNew)
        'to': recipients
            .map((e) => e.trim())
            .where((e) => e.isNotEmpty)
            .join(','),
      'mid': '${mid ?? 0}',
      'subject': subject,
      'content': content,
    };
    params.forEach((key, value) {
      body.write('&$key=${code_utils.urlEncodeGbk(value)}');
    });
    final response = await _dio.post<dynamic>(
      'nuke.php',
      data: body.toString(),
      options: Options(contentType: Headers.formUrlEncodedContentType),
    );
    final data = response.data;
    if (data is Map) {
      final msg = data['0']?.toString();
      if (msg != null && msg.isNotEmpty) return msg;
    }
    return null;
  }
}
