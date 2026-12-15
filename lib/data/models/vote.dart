/// 帖子投票选项。
class VoteOption {
  const VoteOption({
    required this.id,
    required this.title,
    this.votes = 0,
    this.betAmount = 0,
    this.voterCount = 0,
  });

  /// 选项 id（投票提交时作为 voteid 传入）。
  final String id;

  /// 选项标题。
  final String title;

  /// 该选项得票数。
  final int votes;

  /// 投注量（type==1 时有效）。
  final int betAmount;

  /// 该选项第三段「总人数」。
  final int voterCount;

  VoteOption copyWith({int? votes, int? betAmount, int? voterCount}) =>
      VoteOption(
        id: id,
        title: title,
        votes: votes ?? this.votes,
        betAmount: betAmount ?? this.betAmount,
        voterCount: voterCount ?? this.voterCount,
      );
}

/// 解析后的投票数据。
class VoteData {
  VoteData({
    required List<VoteOption> options,
    this.maxSelect = 1,
    this.type = 0,
    this.end = 0,
    this.opt = 0,
    this.done = false,
  }) : options = List.unmodifiable(options);

  final List<VoteOption> options;
  final int maxSelect;
  final int type;
  final int end;
  final int opt;
  final bool done;

  bool get hasOptions => options.isNotEmpty;

  bool get isMultiSelect => maxSelect > 1;

  bool get isClosed => end > 0 && end * 1000 <= DateTime.now().millisecondsSinceEpoch;

  /// 总票数（各选项得票数之和）。
  int get totalVotes =>
      options.fold<int>(0, (sum, o) => sum + (o.votes > 0 ? o.votes : 0));

  /// 总参与人数（各选项第三段最大值）。
  int get totalVoters => options.fold<int>(
        0,
        (max, o) => o.voterCount > max ? o.voterCount : max,
      );

  /// 某选项的百分比（一位小数，如 33.3）。
  double percentOf(VoteOption option) {
    final total = totalVotes;
    if (total <= 0) return 0.0;
    return ((option.votes / total * 1000).floor() / 10).toDouble();
  }
}

/// NGA 投票串解码器。
///
/// 格式为 `键~值~键~值...`：
/// - `<id>~<选项标题>`：投票选项；
/// - `_<id>~<票数>,<投注量>,<总人数>`：该选项统计；
/// - `max_select` / `type` / `end` / `opt` / `done`：元信息。
class VoteParser {
  VoteParser._();

  static final _optionIdRegex = RegExp(r'^\d+$');
  static final _statKeyRegex = RegExp(r'^_(\d+)$');

  static VoteData? parse(String? raw) {
    if (raw == null || raw.trim().isEmpty) return null;
    final parts = raw.split('~');
    if (parts.length < 2) return null;

    final titles = <String, String>{};
    final stats = <String, VoteOption>{};
    var maxSelect = 1;
    var type = 0;
    var end = 0;
    var opt = 0;
    var done = false;

    for (var i = 0; i + 1 < parts.length; i += 2) {
      final key = parts[i].trim();
      final value = parts[i + 1].trim();
      if (key.isEmpty) continue;

      if (_optionIdRegex.hasMatch(key)) {
        titles[key] = value;
        continue;
      }
      final statMatch = _statKeyRegex.firstMatch(key);
      if (statMatch != null) {
        final id = statMatch.group(1)!;
        final nums = value.split(',');
        final votes = int.tryParse(nums.isNotEmpty ? nums[0].trim() : '') ?? 0;
        final bet =
            int.tryParse(nums.length > 1 ? nums[1].trim() : '') ?? 0;
        final voter =
            int.tryParse(nums.length > 2 ? nums[2].trim() : '') ?? 0;
        stats[id] = VoteOption(
          id: id,
          title: titles[id] ?? '',
          votes: votes,
          betAmount: bet,
          voterCount: voter,
        );
        continue;
      }

      switch (key) {
        case 'max_select':
          maxSelect = int.tryParse(value) ?? 1;
        case 'type':
          type = int.tryParse(value) ?? 0;
        case 'end':
          end = int.tryParse(value) ?? 0;
        case 'opt':
          opt = int.tryParse(value) ?? 0;
        case 'done':
          done = value == '1' || value.toLowerCase() == 'true';
      }
    }

    // 选项标题与统计可能顺序颠倒，统一按标题 id 归并。
    final options = <VoteOption>[];
    for (final entry in titles.entries) {
      final stat = stats[entry.key];
      options.add(
        VoteOption(
          id: entry.key,
          title: entry.value,
          votes: stat?.votes ?? 0,
          betAmount: stat?.betAmount ?? 0,
          voterCount: stat?.voterCount ?? 0,
        ),
      );
    }
    // 若只有统计没有标题，仍保留一个可读项。
    for (final entry in stats.entries) {
      if (titles.containsKey(entry.key)) continue;
      options.add(entry.value);
    }
    options.sort((a, b) => (int.tryParse(a.id) ?? 0).compareTo(int.tryParse(b.id) ?? 0));

    final data = VoteData(
      options: options,
      maxSelect: maxSelect < 1 ? 1 : maxSelect,
      type: type,
      end: end,
      opt: opt,
      done: done,
    );
    return data.hasOptions ? data : null;
  }

  /// 把本地投票后的新票数合并进原串，返回更新后的 `voteRaw`。
  static String mergeVotes(String? raw, List<String> votedIds) {
    if (raw == null || raw.isEmpty || votedIds.isEmpty) return raw ?? '';
    final data = parse(raw);
    if (data == null) return raw;
    final parts = raw.split('~');
    final voted = votedIds.toSet();
    final updatedIds = <String>{};
    for (var i = 0; i + 1 < parts.length; i += 2) {
      final key = parts[i].trim();
      final statMatch = _statKeyRegex.firstMatch(key);
      if (statMatch == null || !voted.contains(statMatch.group(1))) continue;
      final id = statMatch.group(1)!;
      updatedIds.add(id);
      final nums = parts[i + 1].split(',');
      final votes = (int.tryParse(nums.isNotEmpty ? nums[0].trim() : '') ?? 0) + 1;
      if (nums.isEmpty) {
        parts[i + 1] = '$votes';
      } else {
        nums[0] = '$votes';
        // 第三段为总参与人数，投票后同步 +1。
        if (nums.length > 2) {
          nums[2] = '${data.totalVoters + 1}';
        }
        parts[i + 1] = nums.join(',');
      }
    }
    // 原本 0 票、没有 _<id> 统计段的选项：补一段票数与参与人数。
    for (final id in voted) {
      if (updatedIds.contains(id)) continue;
      parts.add('_$id');
      parts.add('1,0,${data.totalVoters + 1}');
    }
    return parts.join('~');
  }
}
