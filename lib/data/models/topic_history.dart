class TopicHistory {
  TopicHistory({
    this.id,
    required this.tid,
    required this.fid,
    required this.subject,
    this.author,
    this.type,
    this.topicMisc,
    this.topicParentName,
    this.time,
  });

  int? id;
  final int tid;
  final int fid;
  final String subject;
  final String? author;
  final int? type;
  final String? topicMisc;
  final String? topicParentName;
  final int? time;

  Map<String, dynamic> toJson() => {
        'tid': tid,
        'fid': fid,
        'subject': subject,
        'author': author,
        'type': type,
        'topicMisc': topicMisc,
        'topicParentName': topicParentName,
        'time': time,
      };

  factory TopicHistory.fromJson(Map map, {int? id}) => TopicHistory(
        id: id,
        tid: map['tid'] as int,
        fid: map['fid'] as int,
        subject: map['subject']?.toString() ?? '',
        author: map['author']?.toString(),
        type: map['type'] as int?,
        topicMisc: map['topicMisc']?.toString(),
        topicParentName: map['topicParentName']?.toString(),
        time: map['time'] as int?,
      );
}
