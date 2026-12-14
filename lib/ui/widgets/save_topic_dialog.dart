import 'package:material_ui/material_ui.dart';

import '../../data/models/saved_topic.dart';
import '../../data/models/topic.dart';
import '../../data/repositories/saved_topic_store.dart';
import '../../data/repositories/topic_repository.dart';

/// 单次离线保存的结果。
class SaveTopicResult {
  const SaveTopicResult({
    required this.tid,
    this.savedPages = 0,
    this.totalPages = 0,
    this.capped = false,
    this.cancelled = false,
    this.error,
  });

  final int tid;
  final int savedPages;
  final int totalPages;
  final bool capped;
  final bool cancelled;
  final Object? error;

  bool get success => !cancelled && error == null;
}

/// 逐页抓取整帖并写入本地离线库；最多保存 [maxPages] 页。
Future<SaveTopicResult?> showSaveTopicDialog({
  required BuildContext context,
  required Topic topic,
  required TopicRepository repository,
  required SavedTopicStore store,
  int maxPages = 50,
}) {
  final tid = topic.tid;
  if (tid == null) return Future.value(null);
  return showDialog<SaveTopicResult>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _SaveTopicDialog(
      tid: tid,
      topic: topic,
      repository: repository,
      store: store,
      maxPages: maxPages,
    ),
  );
}

class _SaveTopicDialog extends StatefulWidget {
  const _SaveTopicDialog({
    required this.tid,
    required this.topic,
    required this.repository,
    required this.store,
    required this.maxPages,
  });

  final int tid;
  final Topic topic;
  final TopicRepository repository;
  final SavedTopicStore store;
  final int maxPages;

  @override
  State<_SaveTopicDialog> createState() => _SaveTopicDialogState();
}

class _SaveTopicDialogState extends State<_SaveTopicDialog> {
  String _label = '正在读取第 1 页...';
  double? _progress;
  bool _cancelled = false;

  @override
  void initState() {
    super.initState();
    _run();
  }

  void _close(SaveTopicResult result) {
    if (!mounted) return;
    Navigator.of(context).pop(result);
  }

  Future<void> _run() async {
    try {
      final first = await widget.repository.getTopicDetail(widget.tid, 1);
      if (_cancelled) return _close(SaveTopicResult(tid: widget.tid, cancelled: true));
      final total = first.maxPage;
      final limit = total > widget.maxPages ? widget.maxPages : total;
      final capped = total > limit;
      final pages = <Map<String, dynamic>>[first.toJson()];

      for (var page = 2; page <= limit; page++) {
        if (_cancelled) {
          return _close(SaveTopicResult(tid: widget.tid, cancelled: true));
        }
        if (!mounted) return;
        setState(() {
          _label = '正在保存第 $page/$limit 页...';
          _progress = (page - 1) / limit;
        });
        final data = await widget.repository.getTopicDetail(
          widget.tid,
          page,
        );
        pages.add(data.toJson());
      }
      if (_cancelled) {
        return _close(SaveTopicResult(tid: widget.tid, cancelled: true));
      }

      await widget.store.save(
        SavedTopicRecord(
          tid: widget.tid,
          fid: widget.topic.fid,
          subject: widget.topic.subject ?? '',
          author: widget.topic.author,
          savedAtMs: DateTime.now().millisecondsSinceEpoch,
          totalPages: total,
          capped: capped,
          pages: pages,
        ),
      );
      _close(
        SaveTopicResult(
          tid: widget.tid,
          savedPages: pages.length,
          totalPages: total,
          capped: capped,
        ),
      );
    } catch (e) {
      _close(SaveTopicResult(tid: widget.tid, error: e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return AlertDialog(
      title: const Text('保存整帖'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            _label,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 12),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: LinearProgressIndicator(
              value: _progress,
              minHeight: 6,
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () {
            _cancelled = true;
            _close(SaveTopicResult(tid: widget.tid, cancelled: true));
          },
          child: const Text('取消'),
        ),
      ],
    );
  }
}
