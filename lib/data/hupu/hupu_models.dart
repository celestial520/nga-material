import '../sources/forum_source.dart';

/// 虎扑版块（专区）定义。
class HupuBoard {
  const HupuBoard({
    required this.slug,
    required this.name,
    required this.category,
    this.description = '',
  });

  final String slug;
  final String name;
  final String category;
  final String description;

  String get webUrl => 'https://bbs.hupu.com/$slug';
}

/// 虎扑常用版块预设目录（免登录即开即用）。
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
  // 数码与生活
  HupuBoard(
    slug: 'digital',
    name: '数码区',
    category: '数码与生活',
    description: '手机电脑硬件与消费电子',
  ),
  HupuBoard(
    slug: 'movie',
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
    name: '情感区',
    category: '数码与生活',
    description: '恋爱婚姻与人际相处',
  ),
  HupuBoard(
    slug: 'stock',
    name: '股票投资',
    category: '数码与生活',
    description: '股市基金与财经资讯',
  ),
  HupuBoard(
    slug: 'job',
    name: '职场规划',
    category: '数码与生活',
    description: '求职面试与行业交流',
  ),
  // 游戏电竞
  HupuBoard(
    slug: 'lol',
    name: '英雄联盟',
    category: '游戏电竞',
    description: 'LPL/LCK 赛事与版本讨论',
  ),
  HupuBoard(
    slug: 'pcgames',
    name: '单机主机',
    category: '游戏电竞',
    description: 'Steam / PS / Switch 游戏',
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
  // 体育竞技
  HupuBoard(
    slug: 'nba',
    name: '湿乎乎的话题',
    category: '体育竞技',
    description: 'NBA 篮球热点与赛后讨论',
  ),
  HupuBoard(
    slug: 'cba',
    name: 'CBA专区',
    category: '体育竞技',
    description: '中国男篮与 CBA 联赛',
  ),
  HupuBoard(
    slug: 'soccer',
    name: '国际足球',
    category: '体育竞技',
    description: '五大联赛与欧冠热议',
  ),
  HupuBoard(
    slug: 'china-soccer',
    name: '中国足球',
    category: '体育竞技',
    description: '国足与中超动态',
  ),
];

/// 按名称或 slug 搜索本地预设的虎扑版块。
List<HupuBoard> searchHupuBoards(String keyword) {
  final q = keyword.trim().toLowerCase();
  if (q.isEmpty) return kHupuDefaultBoards;
  return kHupuDefaultBoards.where((b) {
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
    this.quoteAuthor,
    this.quoteContentHtml,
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
  final String? quoteAuthor;
  final String? quoteContentHtml;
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
    this.webUrl,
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
  final String? webUrl;

  String get resolvedWebUrl => webUrl ?? 'https://bbs.hupu.com/$tid.html';
}
