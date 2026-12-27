import '../sources/forum_source.dart';

/// 严格校验域名是否属于虎扑官方域，确保虎扑 Cookie 绝不外泄至 NGA 或任何第三方站点。
bool isHupuHost(String host) {
  final h = host.trim().toLowerCase();
  return h == 'hupu.com' || h.endsWith('.hupu.com');
}

/// 虎扑独立账号凭证（与 NGA 账号完全隔离，不参与配置备份导出）。
class HupuAccount {
  const HupuAccount({
    required this.uid,
    required this.username,
    required this.cookieHeader,
    required this.updatedAtMs,
  });

  final String uid;
  final String username;
  final String cookieHeader;
  final int updatedAtMs;

  bool get isValid => cookieHeader.trim().isNotEmpty;

  Map<String, dynamic> toJson() => {
    'uid': uid,
    'username': username,
    'cookieHeader': cookieHeader,
    'updatedAtMs': updatedAtMs,
  };

  factory HupuAccount.fromJson(Map<String, dynamic> json) {
    return HupuAccount(
      uid: (json['uid'] ?? '').toString().trim(),
      username: (json['username'] ?? '虎扑用户').toString().trim(),
      cookieHeader: (json['cookieHeader'] ?? '').toString().trim(),
      updatedAtMs: (json['updatedAtMs'] is int)
          ? json['updatedAtMs'] as int
          : int.tryParse('${json['updatedAtMs'] ?? ''}') ?? 0,
    );
  }

  /// 校验并解析浏览器导出的虎扑 Cookie 字符串。
  ///
  /// 支持直接粘贴 `Cookie: u=...; us=...` 或 `u=...; us=...` 格式；
  /// 自动剥离控制字符与换行，防止 HTTP Header 注入。
  static HupuAccount? parseFromCookieString(
    String raw, {
    String? usernameHint,
  }) {
    var text = raw.replaceAll(RegExp(r'[\r\n]+'), ' ').trim();
    if (text.toLowerCase().startsWith('cookie:')) {
      text = text.substring('cookie:'.length).trim();
    }
    if (text.isEmpty) return null;

    final pairs = <String, String>{};
    for (final segment in text.split(';')) {
      final part = segment.trim();
      if (part.isEmpty) continue;
      final eq = part.indexOf('=');
      if (eq <= 0) continue;
      final key = part.substring(0, eq).trim();
      final val = part.substring(eq + 1).trim();
      if (key.isEmpty || val.isEmpty) continue;
      pairs[key] = val;
    }
    if (pairs.isEmpty) return null;

    final normalizedHeader = pairs.entries
        .map((e) => '${e.key}=${e.value}')
        .join('; ');

    final rawUid =
        pairs['puid'] ??
        pairs['hupu_uid'] ??
        pairs['uid'] ??
        _extractUidFromU(pairs['u']) ??
        '';

    final hint = usernameHint?.trim() ?? '';
    final displayName = hint.isNotEmpty
        ? hint
        : (rawUid.isNotEmpty ? '虎扑用户 #$rawUid' : '虎扑用户');

    return HupuAccount(
      uid: rawUid,
      username: displayName,
      cookieHeader: normalizedHeader,
      updatedAtMs: DateTime.now().millisecondsSinceEpoch,
    );
  }

  /// 检测 Cookie 键值对中是否包含常见虎扑登录态字段（用于 WebView 自动捕获）。
  static bool hasAuthCookie(Map<String, String> cookies) {
    const authKeys = {'u', 'us', 'puid', 'hupu_uid', 'u_token'};
    for (final k in authKeys) {
      final v = cookies[k];
      if (v != null && v.trim().isNotEmpty) return true;
    }
    return false;
  }

  static String? _extractUidFromU(String? uVal) {
    if (uVal == null || uVal.isEmpty) return null;
    String decoded;
    try {
      decoded = Uri.decodeComponent(uVal);
    } on ArgumentError {
      decoded = uVal;
    }
    final match = RegExp(r'^(\d{4,12})').firstMatch(decoded);
    return match?.group(1);
  }
}

/// 虎扑本地收藏 / 浏览历史条目（支持记录上次阅读页码以便续读）。
class HupuSavedTopic {
  const HupuSavedTopic({
    required this.tid,
    required this.title,
    this.author = '',
    this.boardSlug,
    this.boardName,
    required this.savedAtMs,
    this.lastPage = 1,
  });

  final String tid;
  final String title;
  final String author;
  final String? boardSlug;
  final String? boardName;
  final int savedAtMs;
  final int lastPage;

  factory HupuSavedTopic.fromDetail(HupuTopicDetail detail, {int? lastPage}) {
    final resolvedPage = (lastPage ?? detail.page).clamp(1, 9999);
    return HupuSavedTopic(
      tid: detail.tid,
      title: detail.title,
      author: detail.author,
      boardSlug: detail.boardSlug,
      boardName: detail.boardName,
      savedAtMs: DateTime.now().millisecondsSinceEpoch,
      lastPage: resolvedPage,
    );
  }

  HupuSavedTopic copyWith({
    String? title,
    String? author,
    String? boardSlug,
    String? boardName,
    int? savedAtMs,
    int? lastPage,
  }) {
    return HupuSavedTopic(
      tid: tid,
      title: title ?? this.title,
      author: author ?? this.author,
      boardSlug: boardSlug ?? this.boardSlug,
      boardName: boardName ?? this.boardName,
      savedAtMs: savedAtMs ?? this.savedAtMs,
      lastPage: (lastPage ?? this.lastPage).clamp(1, 9999),
    );
  }

  Map<String, dynamic> toJson() => {
    'tid': tid,
    'title': title,
    'author': author,
    'boardSlug': boardSlug,
    'boardName': boardName,
    'savedAtMs': savedAtMs,
    if (lastPage > 1) 'lastPage': lastPage,
  };

  factory HupuSavedTopic.fromJson(Map<String, dynamic> json) {
    final rawPage = json['lastPage'] is int
        ? json['lastPage'] as int
        : int.tryParse('${json['lastPage'] ?? ''}') ?? 1;
    return HupuSavedTopic(
      tid: (json['tid'] ?? '').toString().trim(),
      title: (json['title'] ?? '').toString().trim(),
      author: (json['author'] ?? '').toString().trim(),
      boardSlug: json['boardSlug']?.toString(),
      boardName: json['boardName']?.toString(),
      savedAtMs: (json['savedAtMs'] is int)
          ? json['savedAtMs'] as int
          : int.tryParse('${json['savedAtMs'] ?? ''}') ?? 0,
      lastPage: rawPage < 1 ? 1 : rawPage,
    );
  }
}

/// 虎扑互动写操作（点亮 / 回复）返回结果，支持风控降级网页提示。
class HupuActionResult {
  const HupuActionResult({
    required this.success,
    required this.message,
    this.needsWebFallback = false,
  });

  final bool success;
  final String message;
  final bool needsWebFallback;
}

/// 虎扑版块（专区）定义。
class HupuBoard {
  const HupuBoard({
    required this.slug,
    required this.name,
    required this.category,
    this.description = '',
    this.iconUrl,
  });

  final String slug;
  final String name;
  final String category;
  final String description;
  final String? iconUrl;

  String get webUrl => 'https://bbs.hupu.com/$slug';

  Map<String, dynamic> toJson() => {
    'slug': slug,
    'name': name,
    'category': category,
    'description': description,
    if (iconUrl != null && iconUrl!.trim().isNotEmpty) 'iconUrl': iconUrl,
  };

  factory HupuBoard.fromJson(Map<String, dynamic> json) {
    final slug = (json['slug'] ?? '').toString().trim();
    final name = (json['name'] ?? '').toString().trim();
    final rawIcon = json['iconUrl']?.toString().trim();
    return HupuBoard(
      slug: slug,
      name: name.isNotEmpty ? name : slug,
      category: (json['category'] ?? '自定义').toString().trim(),
      description: (json['description'] ?? '').toString().trim(),
      iconUrl: rawIcon != null && rawIcon.isNotEmpty ? rawIcon : null,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) || (other is HupuBoard && other.slug == slug);

  @override
  int get hashCode => slug.hashCode;
}

/// 旧版本错误/已变更的虎扑版块 slug 自动迁移映射，用于修复已持久化在本地收藏中的失效版块。
const Map<String, String> kHupuLegacySlugMigrations = {
  'movie': 'ent',
  'pcgames': 'game',
  'nba': 'vote',
  'soccer': 'topic',
  'job': 'history',
  'all-lol': 'lol',
  'all-digital': 'digital',
  'all-cars': 'cars',
  'all-ent': 'ent',
  'all-game': 'game',
  'all-stock': 'stock',
  'all-love': 'love',
  'all-history': 'history',
  'all-kog': 'kog',
  'all-dota2': 'dota2',
  'all-pubg': 'pubg',
  'all-acg': 'acg',
};

/// 将可能已失效或同义别名的虎扑版块 slug 规范化为有效官方 slug。
String normalizeHupuBoardSlug(String slug) {
  final clean = slug.trim().toLowerCase();
  return kHupuLegacySlugMigrations[clean] ?? clean;
}

/// 生成用于去重的版块名称规范化键：忽略大小写与空白，并在词干长度 >= 2 时剥离
/// 末尾冗余的「专区 / 板块 / 版块 / 区 / 版」，防止「英雄联盟」「英雄联盟版」「英雄联盟专区」重复出现。
String normalizeHupuBoardNameKey(String name) {
  var key = name.trim().toLowerCase().replaceAll(RegExp(r'\s+'), '');
  if (key.isEmpty) return '';
  for (final suffix in const ['专区', '板块', '版块', '区', '版']) {
    if (key.endsWith(suffix) && key.length - suffix.length >= 2) {
      key = key.substring(0, key.length - suffix.length);
      break;
    }
  }
  return key;
}

/// 将虎扑线上导航返回的各种细碎分类归并到统一分区，避免出现重复的「数码」「汽车」等小分类。
String normalizeHupuBoardCategory(String rawCategory) {
  final cat = rawCategory.trim();
  if (cat.isEmpty) return '更多版块';
  const presetCats = {
    '热门精选',
    '数码与生活',
    '游戏电竞',
    '篮球专区',
    '足球与综合体育',
    '我的关注',
    '自定义',
  };
  if (presetCats.contains(cat)) return cat;

  final lower = cat.toLowerCase();
  if (cat.contains('热门') || cat.contains('热榜') || cat.contains('精选')) {
    return '热门精选';
  }
  if (cat.contains('游戏') ||
      cat.contains('电竞') ||
      cat.contains('动漫') ||
      cat.contains('二次元') ||
      cat.contains('英雄联盟') ||
      cat.contains('王者') ||
      lower.contains('acg') ||
      lower.contains('lol') ||
      lower.contains('dota')) {
    return '游戏电竞';
  }
  if (cat.contains('篮球') || lower.contains('nba') || lower.contains('cba')) {
    return '篮球专区';
  }
  if (cat.contains('足球') ||
      cat.contains('英超') ||
      cat.contains('西甲') ||
      cat.contains('意甲') ||
      cat.contains('德甲') ||
      cat.contains('法甲') ||
      cat.contains('中超') ||
      cat.contains('欧冠') ||
      cat.contains('综合体育') ||
      cat.contains('体育') ||
      cat.contains('赛车') ||
      cat.contains('网球') ||
      cat.contains('羽毛球') ||
      cat.contains('乒乓球') ||
      lower.contains('f1')) {
    return '足球与综合体育';
  }
  if (cat.contains('数码') ||
      cat.contains('手机') ||
      cat.contains('电脑') ||
      cat.contains('硬件') ||
      cat.contains('汽车') ||
      cat.contains('机车') ||
      cat.contains('影视') ||
      cat.contains('娱乐') ||
      cat.contains('生活') ||
      cat.contains('步行街') ||
      cat.contains('装备') ||
      cat.contains('潮流') ||
      cat.contains('情感') ||
      cat.contains('财经') ||
      cat.contains('股票') ||
      cat.contains('历史') ||
      cat.contains('职场') ||
      cat.contains('家装') ||
      cat.contains('房产')) {
    return '数码与生活';
  }
  return cat;
}

/// 虎扑常用版块预设目录（全部采用已验证有效的 `bbs.hupu.com/<slug>`，并与线上实时目录合并）。
const List<HupuBoard> kHupuDefaultBoards = [
  // 热门精选
  HupuBoard(
    slug: 'all-gambia',
    name: '步行街热榜',
    category: '热门精选',
    description: '步行街当日热门讨论',
  ),
  HupuBoard(
    slug: 'bxj',
    name: '步行街主干道',
    category: '热门精选',
    description: '社会生活与万象热议',
  ),
  HupuBoard(
    slug: 'all-nba',
    name: 'NBA热榜',
    category: '热门精选',
    description: 'NBA 当日焦点热帖',
  ),
  HupuBoard(
    slug: 'all-soccer',
    name: '国际足球热榜',
    category: '热门精选',
    description: '五大联赛与欧冠当日热帖',
  ),
  HupuBoard(
    slug: 'all-cba',
    name: 'CBA热榜',
    category: '热门精选',
    description: 'CBA 当日热门话题',
  ),
  // 数码与生活
  HupuBoard(
    slug: 'digital',
    name: '数码区',
    category: '数码与生活',
    description: '手机电脑硬件与消费电子',
  ),
  HupuBoard(
    slug: 'ent',
    name: '影视区',
    category: '数码与生活',
    description: '电影剧集综艺与影评',
  ),
  HupuBoard(
    slug: 'cars',
    name: '汽车区',
    category: '数码与生活',
    description: '新能源与燃油车讨论',
  ),
  HupuBoard(
    slug: 'love',
    name: '恋爱区',
    category: '数码与生活',
    description: '恋爱婚姻与情感交流',
  ),
  HupuBoard(
    slug: 'stock',
    name: '股票区',
    category: '数码与生活',
    description: '股市基金与财经资讯',
  ),
  HupuBoard(
    slug: 'history',
    name: '历史区',
    category: '数码与生活',
    description: '中外历史与人文讨论',
  ),
  HupuBoard(
    slug: 'gear',
    name: '运动装备',
    category: '数码与生活',
    description: '球鞋穿搭与运动装备',
  ),
  HupuBoard(
    slug: 'selfie',
    name: '爆照区',
    category: '数码与生活',
    description: '日常随拍与生活分享',
  ),
  HupuBoard(
    slug: '4836',
    name: '家装房产',
    category: '数码与生活',
    description: '买房装修与家居体验',
  ),
  // 游戏电竞
  HupuBoard(
    slug: 'lol',
    name: '英雄联盟',
    category: '游戏电竞',
    description: 'LPL/LCK 赛事与版本讨论',
  ),
  HupuBoard(
    slug: 'game',
    name: '游戏区',
    category: '游戏电竞',
    description: '单机主机与热门网游讨论',
  ),
  HupuBoard(
    slug: 'acg',
    name: '动漫二次元',
    category: '游戏电竞',
    description: '新番漫画与二次元文化',
  ),
  HupuBoard(
    slug: 'kog',
    name: '王者荣耀',
    category: '游戏电竞',
    description: 'KPL 赛事与排位攻略',
  ),
  HupuBoard(
    slug: 'dota2',
    name: 'DOTA2',
    category: '游戏电竞',
    description: 'DOTA2 赛事与版本讨论',
  ),
  HupuBoard(
    slug: 'pubg',
    name: '绝地求生',
    category: '游戏电竞',
    description: 'PUBG 赛事与吃鸡讨论',
  ),
  // 篮球专区
  HupuBoard(
    slug: 'vote',
    name: '湿乎乎的话题',
    category: '篮球专区',
    description: 'NBA 篮球热点与赛后讨论',
  ),
  HupuBoard(
    slug: 'cba',
    name: 'CBA专区',
    category: '篮球专区',
    description: '中国男篮与 CBA 联赛',
  ),
  HupuBoard(
    slug: 'lakers',
    name: '湖人专区',
    category: '篮球专区',
    description: '洛杉矶湖人主队讨论',
  ),
  HupuBoard(
    slug: 'warriors',
    name: '勇士专区',
    category: '篮球专区',
    description: '金州勇士主队讨论',
  ),
  HupuBoard(
    slug: 'rockets',
    name: '火箭专区',
    category: '篮球专区',
    description: '休斯顿火箭主队讨论',
  ),
  HupuBoard(
    slug: 'celtics',
    name: '凯尔特人专区',
    category: '篮球专区',
    description: '波士顿凯尔特人主队讨论',
  ),
  HupuBoard(
    slug: 'spurs',
    name: '马刺专区',
    category: '篮球专区',
    description: '圣安东尼奥马刺主队讨论',
  ),
  // 足球与综合体育
  HupuBoard(
    slug: 'topic',
    name: '足球话题区',
    category: '足球与综合体育',
    description: '五大联赛与欧冠热议',
  ),
  HupuBoard(
    slug: 'china-soccer',
    name: '中国足球',
    category: '足球与综合体育',
    description: '国足与中超动态',
  ),
  HupuBoard(
    slug: 'chelsea',
    name: '切尔西专区',
    category: '足球与综合体育',
    description: '切尔西主队讨论',
  ),
  HupuBoard(
    slug: 'f1',
    name: 'F1赛车场',
    category: '足球与综合体育',
    description: 'F1 方程式与赛车讨论',
  ),
];

/// 初次使用「我的版块」时的默认收藏顺序（步行街热榜置顶）。
const List<String> kHupuDefaultFavouriteSlugs = [
  'all-gambia',
  'bxj',
  'digital',
  'ent',
  'lol',
  'vote',
];

/// 按规范化 slug 与版块名称双重去重，并将命中预设目录的别名/数字 ID 版块归一为标准预设条目。
List<HupuBoard> dedupeHupuBoards(
  Iterable<HupuBoard> boards, {
  bool normalizeCategory = false,
}) {
  final bySlug = {for (final b in kHupuDefaultBoards) b.slug: b};
  final byNameKey = <String, HupuBoard>{
    for (final b in kHupuDefaultBoards)
      if (normalizeHupuBoardNameKey(b.name).isNotEmpty)
        normalizeHupuBoardNameKey(b.name): b,
  };
  final seenSlugs = <String>{};
  final seenNameKeys = <String>{};
  final result = <HupuBoard>[];

  for (final board in boards) {
    final normalizedSlug = normalizeHupuBoardSlug(board.slug);
    if (normalizedSlug.isEmpty) continue;

    final rawNameKey = normalizeHupuBoardNameKey(board.name);
    final preset =
        bySlug[normalizedSlug] ??
        (rawNameKey.isNotEmpty ? byNameKey[rawNameKey] : null);

    final resolved = preset ??
        HupuBoard(
          slug: normalizedSlug,
          name: board.name.trim().isNotEmpty ? board.name.trim() : normalizedSlug,
          category: normalizeCategory
              ? normalizeHupuBoardCategory(board.category)
              : board.category.trim(),
          description: board.description,
        );

    final finalNameKey = normalizeHupuBoardNameKey(resolved.name);
    if (seenSlugs.contains(resolved.slug)) continue;
    if (finalNameKey.isNotEmpty && seenNameKeys.contains(finalNameKey)) {
      continue;
    }

    seenSlugs.add(resolved.slug);
    if (finalNameKey.isNotEmpty) {
      seenNameKeys.add(finalNameKey);
    }
    result.add(resolved);
  }

  return result;
}

/// 自动修复并去重旧版持久化在本地的虎扑收藏版块列表（如 `movie` -> `ent`、同义重复项合并）。
({List<HupuBoard> boards, bool changed}) migrateHupuBoards(
  List<HupuBoard> boards,
) {
  final deduped = dedupeHupuBoards(boards);
  var changed = deduped.length != boards.length;
  if (!changed) {
    for (var i = 0; i < boards.length; i++) {
      if (boards[i].slug != deduped[i].slug ||
          boards[i].name != deduped[i].name) {
        changed = true;
        break;
      }
    }
  }
  return (boards: deduped, changed: changed);
}

List<HupuBoard> buildDefaultFavouriteHupuBoards() {
  final bySlug = {for (final b in kHupuDefaultBoards) b.slug: b};
  return [
    for (final slug in kHupuDefaultFavouriteSlugs)
      if (bySlug[slug] != null) bySlug[slug]!,
  ];
}

/// 按名称、分类或 slug 搜索虎扑版块目录（默认搜索 [kHupuDefaultBoards]，也可传入线上合并目录）。
List<HupuBoard> searchHupuBoards(
  String keyword, {
  List<HupuBoard> source = kHupuDefaultBoards,
}) {
  final q = keyword.trim().toLowerCase();
  if (q.isEmpty) return source;
  return source.where((b) {
    return b.name.toLowerCase().contains(q) ||
        b.slug.toLowerCase().contains(q) ||
        b.category.toLowerCase().contains(q) ||
        b.description.toLowerCase().contains(q);
  }).toList();
}

/// 虎扑帖子摘要。
class HupuTopic {
  const HupuTopic({
    required this.tid,
    required this.title,
    this.author = '',
    this.authorAvatar,
    this.boardSlug,
    this.boardName,
    this.replies = 0,
    this.lights = 0,
    this.timeText,
    this.postTimestamp,
    this.hasImage = false,
    this.isTop = false,
    this.url,
  });

  final String tid;
  final String title;
  final String author;
  final String? authorAvatar;
  final String? boardSlug;
  final String? boardName;
  final int replies;
  final int lights;
  final String? timeText;
  final int? postTimestamp;
  final bool hasImage;
  final bool isTop;
  final String? url;

  String get webUrl => url ?? 'https://bbs.hupu.com/$tid.html';

  UnifiedTopic toUnifiedTopic() {
    return UnifiedTopic(
      source: ForumSource.hupu,
      id: tid,
      title: title,
      author: author,
      postTimestamp: postTimestamp,
      lastPostTimestamp: postTimestamp,
      timeText: timeText,
      replies: replies,
      lights: lights,
      boardId: boardSlug,
      boardName: boardName,
      url: webUrl,
      hasImage: hasImage,
    );
  }
}

/// 虎扑版块帖子分页结果。
class HupuTopicListPage {
  const HupuTopicListPage({
    required this.topics,
    required this.page,
    required this.hasMore,
  });

  final List<HupuTopic> topics;
  final int page;
  final bool hasMore;
}

/// 虎扑回帖 / 亮评条目。
class HupuReply {
  const HupuReply({
    required this.pid,
    required this.author,
    required this.contentHtml,
    this.floor,
    this.authorAvatar,
    this.ipLocation,
    this.timeText,
    this.lights = 0,
    this.isOp = false,
    this.quotePid,
    this.quoteFloor,
    this.quoteAuthor,
    this.quoteContentHtml,
    this.plainText,
    this.imageUrls,
  });

  final String pid;
  final int? floor;
  final String author;
  final String? authorAvatar;
  final String? ipLocation;
  final String? timeText;
  final String contentHtml;
  final int lights;
  final bool isOp;
  final String? quotePid;
  final int? quoteFloor;
  final String? quoteAuthor;
  final String? quoteContentHtml;
  /// 解析阶段预计算的纯文本，避免列表/过滤/脉络树重复执行 HTML 剥离。
  final String? plainText;
  /// 解析阶段预提取的图片 URL 列表，避免详情页每次 rebuild 解析 HTML 片段。
  final List<String>? imageUrls;

  Map<String, dynamic> toJson() => {
    'pid': pid,
    if (floor != null) 'floor': floor,
    'author': author,
    if (authorAvatar != null) 'authorAvatar': authorAvatar,
    if (ipLocation != null) 'ipLocation': ipLocation,
    if (timeText != null) 'timeText': timeText,
    'contentHtml': contentHtml,
    'lights': lights,
    'isOp': isOp,
    if (quotePid != null) 'quotePid': quotePid,
    if (quoteFloor != null) 'quoteFloor': quoteFloor,
    if (quoteAuthor != null) 'quoteAuthor': quoteAuthor,
    if (quoteContentHtml != null) 'quoteContentHtml': quoteContentHtml,
  };

  factory HupuReply.fromJson(Map<String, dynamic> json) {
    int? asInt(dynamic v) => v is int ? v : int.tryParse('${v ?? ''}');
    return HupuReply(
      pid: (json['pid'] ?? '').toString(),
      floor: asInt(json['floor']),
      author: (json['author'] ?? '虎扑JRs').toString(),
      authorAvatar: json['authorAvatar']?.toString(),
      ipLocation: json['ipLocation']?.toString(),
      timeText: json['timeText']?.toString(),
      contentHtml: (json['contentHtml'] ?? '').toString(),
      lights: asInt(json['lights']) ?? 0,
      isOp: json['isOp'] == true,
      quotePid: json['quotePid']?.toString(),
      quoteFloor: asInt(json['quoteFloor']),
      quoteAuthor: json['quoteAuthor']?.toString(),
      quoteContentHtml: json['quoteContentHtml']?.toString(),
    );
  }
}

/// 虎扑全贴图集条目。
class HupuImageItem {
  const HupuImageItem({
    required this.url,
    required this.author,
    required this.floorLabel,
    this.pid,
  });

  final String url;
  final String author;
  final String floorLabel;
  final String? pid;
}

/// 虎扑帖子中的视频信息（来自 API / SSR 字段或正文 `<video>` 标签）。
class HupuVideoInfo {
  const HupuVideoInfo({
    required this.url,
    this.coverUrl,
    this.title,
    this.durationSeconds,
  });

  final String url;
  final String? coverUrl;
  final String? title;
  final int? durationSeconds;

  String? get formattedDuration {
    final secs = durationSeconds;
    if (secs == null || secs <= 0) return null;
    final h = secs ~/ 3600;
    final m = (secs % 3600) ~/ 60;
    final s = secs % 60;
    if (h > 0) {
      return '$h:${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
    }
    return '${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
  }

  Map<String, dynamic> toJson() => {
    'url': url,
    if (coverUrl != null) 'coverUrl': coverUrl,
    if (title != null) 'title': title,
    if (durationSeconds != null) 'durationSeconds': durationSeconds,
  };

  factory HupuVideoInfo.fromJson(Map<String, dynamic> json) {
    final rawDuration = json['durationSeconds'];
    return HupuVideoInfo(
      url: (json['url'] ?? '').toString(),
      coverUrl: json['coverUrl']?.toString(),
      title: json['title']?.toString(),
      durationSeconds: rawDuration is int
          ? rawDuration
          : int.tryParse('${rawDuration ?? ''}'),
    );
  }
}

/// 虎扑帖子详情页数据。
class HupuTopicDetail {
  const HupuTopicDetail({
    required this.tid,
    required this.title,
    required this.author,
    required this.contentHtml,
    this.authorAvatar,
    this.ipLocation,
    this.boardSlug,
    this.boardName,
    this.timeText,
    this.repliesCount = 0,
    this.lightsCount = 0,
    this.page = 1,
    this.maxPage = 1,
    this.lights = const [],
    this.replies = const [],
    this.videos = const [],
    this.webUrl,
    this.plainText,
    this.imageUrls,
  });

  final String tid;
  final String title;
  final String author;
  final String? authorAvatar;
  final String? ipLocation;
  final String? boardSlug;
  final String? boardName;
  final String? timeText;
  final String contentHtml;
  final int repliesCount;
  final int lightsCount;
  final int page;
  final int maxPage;
  final List<HupuReply> lights;
  final List<HupuReply> replies;
  final List<HupuVideoInfo> videos;
  final String? webUrl;
  /// 解析阶段预计算的主楼纯文本。
  final String? plainText;
  /// 解析阶段预提取的主楼图片 URL 列表。
  final List<String>? imageUrls;

  String get resolvedWebUrl => webUrl ?? 'https://bbs.hupu.com/$tid.html';

  Map<String, dynamic> toJson() => {
    'tid': tid,
    'title': title,
    'author': author,
    if (authorAvatar != null) 'authorAvatar': authorAvatar,
    if (ipLocation != null) 'ipLocation': ipLocation,
    if (boardSlug != null) 'boardSlug': boardSlug,
    if (boardName != null) 'boardName': boardName,
    if (timeText != null) 'timeText': timeText,
    'contentHtml': contentHtml,
    'repliesCount': repliesCount,
    'lightsCount': lightsCount,
    'page': page,
    'maxPage': maxPage,
    'lights': [for (final r in lights) r.toJson()],
    'replies': [for (final r in replies) r.toJson()],
    if (videos.isNotEmpty) 'videos': [for (final v in videos) v.toJson()],
    if (webUrl != null) 'webUrl': webUrl,
  };

  factory HupuTopicDetail.fromJson(Map<String, dynamic> json) {
    int asInt(dynamic v, [int fallback = 0]) =>
        v is int ? v : (int.tryParse('${v ?? ''}') ?? fallback);
    List<HupuReply> parseList(dynamic raw) {
      if (raw is! List) return const [];
      return [
        for (final item in raw)
          if (item is Map) HupuReply.fromJson(Map<String, dynamic>.from(item)),
      ];
    }

    List<HupuVideoInfo> parseVideos(dynamic raw) {
      if (raw is! List) return const [];
      return [
        for (final item in raw)
          if (item is Map)
            HupuVideoInfo.fromJson(Map<String, dynamic>.from(item)),
      ].where((v) => v.url.isNotEmpty).toList(growable: false);
    }

    return HupuTopicDetail(
      tid: (json['tid'] ?? '').toString(),
      title: (json['title'] ?? '').toString(),
      author: (json['author'] ?? '虎扑JRs').toString(),
      authorAvatar: json['authorAvatar']?.toString(),
      ipLocation: json['ipLocation']?.toString(),
      boardSlug: json['boardSlug']?.toString(),
      boardName: json['boardName']?.toString(),
      timeText: json['timeText']?.toString(),
      contentHtml: (json['contentHtml'] ?? '').toString(),
      repliesCount: asInt(json['repliesCount']),
      lightsCount: asInt(json['lightsCount']),
      page: asInt(json['page'], 1).clamp(1, 9999),
      maxPage: asInt(json['maxPage'], 1).clamp(1, 9999),
      lights: parseList(json['lights']),
      replies: parseList(json['replies']),
      videos: parseVideos(json['videos']),
      webUrl: json['webUrl']?.toString(),
    );
  }
}

/// 虎扑整帖离线快照（对齐 NGA 的离线副本机制，断网或删帖后仍可完整查阅）。
class HupuOfflineTopic {
  const HupuOfflineTopic({
    required this.tid,
    required this.title,
    this.author = '',
    this.boardSlug,
    this.boardName,
    required this.savedAtMs,
    required this.pages,
    this.replyCount = 0,
    this.imageCount = 0,
  });

  final String tid;
  final String title;
  final String author;
  final String? boardSlug;
  final String? boardName;
  final int savedAtMs;
  final List<HupuTopicDetail> pages;
  final int replyCount;
  final int imageCount;

  Map<String, dynamic> toJson() => {
    'tid': tid,
    'title': title,
    'author': author,
    if (boardSlug != null) 'boardSlug': boardSlug,
    if (boardName != null) 'boardName': boardName,
    'savedAtMs': savedAtMs,
    'replyCount': replyCount,
    'imageCount': imageCount,
    'pages': [for (final p in pages) p.toJson()],
  };

  factory HupuOfflineTopic.fromJson(Map<String, dynamic> json) {
    int asInt(dynamic v, [int fallback = 0]) =>
        v is int ? v : (int.tryParse('${v ?? ''}') ?? fallback);
    final rawPages = json['pages'];
    final parsedPages = <HupuTopicDetail>[
      if (rawPages is List)
        for (final item in rawPages)
          if (item is Map)
            HupuTopicDetail.fromJson(Map<String, dynamic>.from(item)),
    ];
    return HupuOfflineTopic(
      tid: (json['tid'] ?? '').toString().trim(),
      title: (json['title'] ?? '').toString().trim(),
      author: (json['author'] ?? '').toString().trim(),
      boardSlug: json['boardSlug']?.toString(),
      boardName: json['boardName']?.toString(),
      savedAtMs: asInt(json['savedAtMs']),
      pages: parsedPages,
      replyCount: asInt(json['replyCount']),
      imageCount: asInt(json['imageCount']),
    );
  }
}
