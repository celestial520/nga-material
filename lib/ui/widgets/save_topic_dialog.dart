import 'dart:async';
import 'dart:math' as math;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/thread_images.dart';
import '../../data/models/saved_topic.dart';
import '../../data/models/topic.dart';
import '../../data/models/topic_detail.dart';
import '../../data/repositories/saved_topic_store.dart';
import '../../data/repositories/topic_repository.dart';

/// 单次离线保存的结果。
class SaveTopicResult {
  const SaveTopicResult({
    required this.tid,
    this.savedPages = 0,
    this.totalPages = 0,
    this.imageCount = 0,
    this.capped = false,
    this.cancelled = false,
    this.error,
  });

  final int tid;
  final int savedPages;
  final int totalPages;
  final int imageCount;
  final bool capped;
  final bool cancelled;
  final Object? error;

  bool get success => !cancelled && error == null;
}

/// 逐页抓取整帖并写入本地离线库（含图片本地缓存），最多保存 [maxPages] 页。
///
/// 可传入 [initialPages] 复用内存中已加载的页面，减少重复请求。
Future<SaveTopicResult?> showSaveTopicDialog({
  required BuildContext context,
  required Topic topic,
  required TopicRepository repository,
  required SavedTopicStore store,
  Map<int, TopicDetailData>? initialPages,
  String baseUrl = 'https://bbs.nga.cn/',
  int maxPages = 100,
  bool cacheImages = true,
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
      initialPages: initialPages,
      baseUrl: baseUrl,
      maxPages: maxPages,
      cacheImages: cacheImages,
    ),
  );
}

class _SaveTopicDialog extends StatefulWidget {
  const _SaveTopicDialog({
    required this.tid,
    required this.topic,
    required this.repository,
    required this.store,
    this.initialPages,
    required this.baseUrl,
    required this.maxPages,
    required this.cacheImages,
  });

  final int tid;
  final Topic topic;
  final TopicRepository repository;
  final SavedTopicStore store;
  final Map<int, TopicDetailData>? initialPages;
  final String baseUrl;
  final int maxPages;
  final bool cacheImages;

  @override
  State<_SaveTopicDialog> createState() => _SaveTopicDialogState();
}

class _SaveTopicDialogState extends State<_SaveTopicDialog> {
  String _label = '正在准备保存整帖...';
  double? _progress;
  bool _cancelled = false;
  bool _skipImages = false;
  bool _inImagePhase = false;

  @override
  void initState() {
    super.initState();
    _run();
  }

  void _close(SaveTopicResult result) {
    if (!mounted) return;
    Navigator.of(context).pop(result);
  }

  Future<TopicDetailData> _fetchOrReusePage(
    int page,
    Map<int, TopicDetailData> cached,
  ) async {
    final existing = cached[page];
    if (existing != null && !existing.isPartialTruncated) {
      return existing;
    }
    return widget.repository.getTopicDetail(widget.tid, page);
  }

  Future<int> _prefetchImages(List<String> urls) async {
    if (urls.isEmpty) return 0;
    const maxCacheImages = 150;
    final targetUrls =
        urls.length > maxCacheImages ? urls.sublist(0, maxCacheImages) : urls;
    final total = targetUrls.length;
    var done = 0;
    var succeeded = 0;
    var cursor = 0;

    if (mounted) {
      setState(() {
        _inImagePhase = true;
        _label = '正在缓存贴内图片 0/$total...';
        _progress = 0;
      });
    }

    Future<void> worker() async {
      while (!_cancelled && !_skipImages) {
        final idx = cursor++;
        if (idx >= total) break;
        final ok = await _prefetchSingleImage(targetUrls[idx]);
        if (ok) succeeded++;
        done++;
        if (mounted && !_cancelled && !_skipImages) {
          setState(() {
            _label = '正在缓存贴内图片 $done/$total...';
            _progress = done / total;
          });
        }
      }
    }

    final workers = math.min(4, total);
    await Future.wait([for (var i = 0; i < workers; i++) worker()]);
    return succeeded;
  }

  Future<bool> _prefetchSingleImage(String url) async {
    final completer = Completer<bool>();
    final provider = CachedNetworkImageProvider(url);
    final stream = provider.resolve(ImageConfiguration.empty);
    late ImageStreamListener listener;
    listener = ImageStreamListener(
      (info, _) {
        info.dispose();
        stream.removeListener(listener);
        if (!completer.isCompleted) completer.complete(true);
      },
      onError: (_, _) {
        stream.removeListener(listener);
        if (!completer.isCompleted) completer.complete(false);
      },
    );
    stream.addListener(listener);
    return completer.future.timeout(
      const Duration(seconds: 10),
      onTimeout: () {
        stream.removeListener(listener);
        return false;
      },
    );
  }

  Future<void> _run() async {
    try {
      final initial = widget.initialPages ?? const <int, TopicDetailData>{};
      if (mounted) {
        setState(() {
          _label = '正在读取第 1 页...';
          _progress = null;
        });
      }
      final first = await _fetchOrReusePage(1, initial);
      if (_cancelled) {
        return _close(SaveTopicResult(tid: widget.tid, cancelled: true));
      }

      var total = first.maxPage;
      var limit = total > widget.maxPages ? widget.maxPages : total;
      final capped = total > limit;
      final pageModels = <TopicDetailData>[first];

      for (var page = 2; page <= limit; page++) {
        if (_cancelled) {
          return _close(SaveTopicResult(tid: widget.tid, cancelled: true));
        }
        if (!mounted) return;
        setState(() {
          _label = '正在保存第 $page/$limit 页...';
          _progress = (page - 1) / limit;
        });
        final data = await _fetchOrReusePage(page, initial);
        pageModels.add(data);
        if (data.maxPage > total) {
          total = data.maxPage;
          limit = total > widget.maxPages ? widget.maxPages : total;
        }
      }
      if (_cancelled) {
        return _close(SaveTopicResult(tid: widget.tid, cancelled: true));
      }

      var cachedImages = 0;
      if (widget.cacheImages) {
        final imageUrls = extractAllImageUrlsFromPages(
          pageModels,
          baseUrl: widget.baseUrl,
        );
        if (imageUrls.isNotEmpty) {
          cachedImages = await _prefetchImages(imageUrls);
        }
      }
      if (_cancelled) {
        return _close(SaveTopicResult(tid: widget.tid, cancelled: true));
      }

      final pagesJson = <Map<String, dynamic>>[
        for (final p in pageModels) p.toJson(),
      ];
      final resolvedSubject = (widget.topic.subject ?? '').trim().isNotEmpty
          ? widget.topic.subject!.trim()
          : (first.topic.subject ?? '');
      final resolvedAuthor = widget.topic.author ??
          first.userList['${first.topic.authorId}']?.username;

      await widget.store.save(
        SavedTopicRecord(
          tid: widget.tid,
          fid: widget.topic.fid ?? first.topic.fid,
          subject: resolvedSubject,
          author: resolvedAuthor,
          savedAtMs: DateTime.now().millisecondsSinceEpoch,
          totalPages: total,
          capped: capped,
          imageCount: cachedImages,
          pages: pagesJson,
        ),
      );
      _close(
        SaveTopicResult(
          tid: widget.tid,
          savedPages: pagesJson.length,
          totalPages: total,
          imageCount: cachedImages,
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
        if (_inImagePhase)
          TextButton(
            onPressed: () {
              setState(() {
                _skipImages = true;
                _label = '正在写入离线记录...';
              });
            },
            child: const Text('跳过图片'),
          ),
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
