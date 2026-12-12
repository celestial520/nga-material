class BaseUrlPreset {
  const BaseUrlPreset({
    required this.key,
    required this.name,
    required this.url,
  });

  final String key;
  final String name;
  final String url;

  static const bbsNga = BaseUrlPreset(
    key: 'bbs',
    name: 'bbs.nga.cn（主站）',
    url: 'https://bbs.nga.cn/',
  );
  static const ngaBbs = BaseUrlPreset(
    key: 'ngabbs',
    name: 'ngabbs.com（备用）',
    url: 'https://ngabbs.com/',
  );
  static const nga178 = BaseUrlPreset(
    key: 'nga178',
    name: 'nga.178.com（备用）',
    url: 'https://nga.178.com/',
  );

  static const all = [bbsNga, ngaBbs, nga178];

  static BaseUrlPreset fromKey(String? key) {
    return all.firstWhere(
      (e) => e.key == key,
      orElse: () => bbsNga,
    );
  }
}

class UserAgentPreset {
  const UserAgentPreset({
    required this.key,
    required this.name,
    required this.userAgent,
  });

  final String key;
  final String name;
  final String userAgent;

  static const android = UserAgentPreset(
    key: 'android',
    name: 'NGA Android 客户端',
    userAgent: 'Nga_Official/90306(Android14)',
  );
  static const ios = UserAgentPreset(
    key: 'ios',
    name: 'NGA iOS 客户端',
    userAgent: 'NGA_skull/7.3.1(iPhone17,1;iOS 18.0)',
  );
  static const windowsPhone = UserAgentPreset(
    key: 'wp',
    name: 'Windows Phone 客户端',
    userAgent: 'NGA_WP_JW/(;WINDOWS)',
  );
  static const desktop = UserAgentPreset(
    key: 'desktop',
    name: '桌面浏览器',
    userAgent:
        'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36',
  );

  static const all = [android, ios, windowsPhone, desktop];

  static UserAgentPreset fromKey(String? key) {
    return all.firstWhere(
      (e) => e.key == key,
      orElse: () => android,
    );
  }
}
