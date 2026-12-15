import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/app_logger.dart';
import '../../data/models/vote.dart';
import '../../data/models/topic_detail.dart';
import '../../providers/app_providers.dart';

/// 主楼投票卡片：展示投票结果，未结束且未投过时显示投票控件。
class PollCard extends ConsumerStatefulWidget {
  const PollCard({
    super.key,
    required this.reply,
    required this.vote,
  });

  final Reply reply;
  final VoteData vote;

  @override
  ConsumerState<PollCard> createState() => _PollCardState();
}

class _PollCardState extends ConsumerState<PollCard> {
  late VoteData _vote;
  late List<String> _selected;
  bool _submitting = false;
  bool _voted = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _vote = widget.vote;
    _selected = const [];
    final user = ref.read(accountProvider).value?.activeUser;
    final uid = user?.uid ?? '';
    final tid = widget.reply.tid ?? 0;
    _voted = _hasVoted(uid, tid);
  }

  String _prefKey(String uid, int tid) => 'poll_voted_${uid}_$tid';

  bool _hasVoted(String uid, int tid) {
    if (uid.isEmpty || tid <= 0) return false;
    return ref.read(appStorageProvider).prefs.getBool(_prefKey(uid, tid)) ??
        false;
  }

  Future<void> _markVoted(String uid, int tid) async {
    if (uid.isEmpty || tid <= 0) return;
    await ref
        .read(appStorageProvider)
        .prefs
        .setBool(_prefKey(uid, tid), true);
  }

  @override
  void didUpdateWidget(covariant PollCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.vote != widget.vote || oldWidget.reply.tid != widget.reply.tid) {
      _vote = widget.vote;
      final user = ref.read(accountProvider).value?.activeUser;
      _voted = _hasVoted(user?.uid ?? '', widget.reply.tid ?? 0);
    }
  }

  bool _canVote(bool loggedIn) =>
      !_voted &&
      !_vote.done &&
      !_vote.isClosed &&
      _vote.type == 0 &&
      loggedIn;

  void _toggleOption(VoteOption option) {
    if (_submitting) return;
    setState(() {
      _error = null;
      if (_vote.isMultiSelect) {
        if (_selected.contains(option.id)) {
          _selected = _selected.where((e) => e != option.id).toList();
        } else if (_selected.length < _vote.maxSelect) {
          _selected = [..._selected, option.id];
        }
      } else {
        _selected = [option.id];
      }
    });
  }

  Future<void> _submit() async {
    final tid = widget.reply.tid;
    if (tid == null || _selected.isEmpty || _submitting) return;
    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      final ok = await ref
          .read(topicRepositoryProvider)
          .submitVote(tid, _selected);
      if (!mounted) return;
      if (!ok) {
        setState(() {
          _submitting = false;
          _error = '投票失败，请稍后重试';
        });
        return;
      }
      final user = ref.read(accountProvider).value?.activeUser;
      await _markVoted(user?.uid ?? '', tid);
      if (!mounted) return;
      // 乐观把所选选项票数各 +1，参与人数 +1。
      final nextVoters = _vote.totalVoters + 1;
      final updated = [
        for (final o in _vote.options)
          o.copyWith(
            votes: o.votes + (_selected.contains(o.id) ? 1 : 0),
            voterCount: nextVoters,
          ),
      ];
      setState(() {
        _vote = VoteData(
          options: updated,
          maxSelect: _vote.maxSelect,
          type: _vote.type,
          end: _vote.end,
          opt: _vote.opt,
          done: true,
        );
        _voted = true;
        _submitting = false;
      });
    } catch (e) {
      AppLogger.instance.warn('PollCard', '投票提交失败', detail: '$e');
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _error = '投票失败：$e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final loggedIn = ref.watch(accountProvider).value?.activeUser != null;
    final showControls = _canVote(loggedIn);

    return Container(
      margin: const EdgeInsets.fromLTRB(12, 8, 12, 4),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: scheme.outlineVariant.withValues(alpha: 0.5)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Icons.how_to_vote_outlined, size: 18, color: scheme.primary),
              const SizedBox(width: 8),
              Text('投票', style: textTheme.titleSmall),
            ],
          ),
          const SizedBox(height: 10),
          for (final option in _vote.options) ...[
            _buildOption(option, showControls, scheme, textTheme),
            const SizedBox(height: 8),
          ],
          if (showControls) ...[
            const SizedBox(height: 4),
            FilledButton.icon(
              onPressed: _selected.isEmpty || _submitting ? null : _submit,
              icon: _submitting
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.send, size: 16),
              label: Text(_submitting ? '提交中…' : '提交投票'),
            ),
            if (_vote.isMultiSelect)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  '多选上限 ${_vote.maxSelect} 项（已选 ${_selected.length}）',
                  style: textTheme.labelSmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
          ],
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                _error!,
                style: textTheme.labelSmall?.copyWith(color: scheme.error),
              ),
            ),
          const SizedBox(height: 6),
          Text(
            _buildFooter(),
            style: textTheme.labelSmall?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildOption(
    VoteOption option,
    bool showControls,
    ColorScheme scheme,
    TextTheme textTheme,
  ) {
    final percent = _vote.percentOf(option);
    final selected = _selected.contains(option.id);
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: showControls ? () => _toggleOption(option) : null,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(10),
          color: selected
              ? scheme.primaryContainer.withValues(alpha: 0.5)
              : Colors.transparent,
          border: Border.all(
            color: selected ? scheme.primary : scheme.outlineVariant.withValues(alpha: 0.4),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                if (showControls)
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: Icon(
                      _vote.isMultiSelect
                          ? (selected
                              ? Icons.check_box
                              : Icons.check_box_outline_blank)
                          : (selected
                              ? Icons.radio_button_checked
                              : Icons.radio_button_unchecked),
                      size: 18,
                      color: scheme.primary,
                    ),
                  ),
                Expanded(
                  child: Text(
                    option.title.isNotEmpty ? option.title : '选项 ${option.id}',
                    style: textTheme.bodyMedium,
                  ),
                ),
                Text('${percent.toStringAsFixed(1)}%', style: textTheme.labelMedium),
              ],
            ),
            const SizedBox(height: 6),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: (percent / 100).clamp(0.0, 1.0),
                minHeight: 8,
                backgroundColor: scheme.surfaceContainerHighest,
                color: scheme.primary,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              '${option.votes} 票',
              style: textTheme.labelSmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _buildFooter() {
    final buffer = StringBuffer('总参与 ${_vote.totalVoters} 人');
    if (_vote.end > 0) {
      final date = DateTime.fromMillisecondsSinceEpoch(_vote.end * 1000);
      buffer.write(' · 截止 ${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}');
    }
    if (_voted) buffer.write(' · 已投票');
    return buffer.toString();
  }
}
