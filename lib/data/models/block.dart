import '../../core/code_utils.dart' as code_utils;
import 'topic.dart';
import 'topic_detail.dart';

class BlockInfoData {
  const BlockInfoData(this.blockUserList, this.blockWordList);

  final List<String> blockUserList;
  final List<String> blockWordList;

  factory BlockInfoData.fromJson(Map map) {
    final raw = map['0'];
    final data = raw is String ? raw : '';
    final userList = <String>[];
    final wordList = <String>[];
    if (data.startsWith('1\n')) {
      final rest = data.substring('1\n'.length);
      final secondGap = rest.indexOf('\n');
      if (secondGap < 0) {
        wordList.addAll(rest.split(' ').where((e) => e.isNotEmpty));
      } else {
        final words = rest.substring(0, secondGap);
        final users = rest.substring(secondGap + 1);
        wordList.addAll(words.split(' ').where((e) => e.isNotEmpty));
        userList.addAll(users.split(' ').where((e) => e.isNotEmpty));
      }
    }
    return BlockInfoData(userList, wordList);
  }

  String toData() {
    final buffer = StringBuffer();
    if (blockWordList.isNotEmpty || blockUserList.isNotEmpty) {
      buffer.write('1\n');
      if (blockWordList.isNotEmpty) {
        buffer.write(blockWordList.join(' '));
      }
      if (blockUserList.isNotEmpty) {
        buffer.write('\n');
        buffer.write(blockUserList.join(' '));
      }
    }
    return buffer.toString();
  }
}

class BlockMatcher {
  BlockMatcher({
    required Iterable<String> users,
    required Iterable<String> words,
  }) : _users = users.map((e) => e.trim()).where((e) => e.isNotEmpty).toSet(),
       _words = words.map((e) => e.trim()).where((e) => e.isNotEmpty).toList();

  final Set<String> _users;
  final List<String> _words;

  bool get isEmpty => _users.isEmpty && _words.isEmpty;

  bool matchesUser({Object? uid, String? username}) {
    if (uid != null && _users.contains(uid.toString())) return true;
    return username != null && _users.contains(username);
  }

  bool matchesText(String? text) {
    if (text == null || text.isEmpty) return false;
    return _words.any(text.contains);
  }

  bool matchesTopic(Topic topic) =>
      matchesUser(uid: topic.authorId, username: topic.author) ||
      matchesText(code_utils.unescapeHtml(topic.subject));

  bool matchesReply(Reply reply, {String? username}) =>
      matchesUser(uid: reply.authorId, username: username) ||
      matchesText(code_utils.unescapeHtml(reply.subject)) ||
      matchesText(reply.content);
}
