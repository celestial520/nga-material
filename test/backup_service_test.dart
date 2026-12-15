import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:nga_material/core/backup_service.dart';
import 'package:nga_material/data/models/block.dart';
import 'package:nga_material/data/models/forum.dart';

Map<String, dynamic> _fullSettings() => {
  'themeMode': 1,
  'colorPreset': 2,
  'baseUrlPreset': 'ngabbs',
  'userAgentPreset': 'ios',
  'fontScale': 1.2,
  'listFontScale': 0.9,
  'lineHeight': 1.6,
  'downloadMirror': 'ghProxy',
  'appIconStyle': 'icon_67',
  'autoCheckIn': true,
  'autoCheckUpdate': false,
  'threadReadMode': 'tree',
  'blockUsers': ['u1', 'u2'],
  'blockWords': ['广告', 'spam'],
  'followedUsers': {'100': '张三', '200': '李四'},
  'userNotes': {'100': '好友'},
  'blockedTopics': [
    {
      'tid': 555,
      'subject': '剧透帖',
      'mode': 'collapse',
      'createdAtMs': 1000,
    },
    {
      'tid': 556,
      'subject': '隐藏帖',
      'mode': 'hide',
      'createdAtMs': 2000,
      'expireAtMs': 9999999999999,
    },
  ],
};

void main() {
  group('encodeBackup / decodeBackup 往返', () {
    test('完整载荷往返后 settings/blockedTopics/favouriteForums 顺序一致', () {
      final settings = _fullSettings();
      final forums = [
        const Forum(10, '主版', type: 0),
        const Forum(20, '专区', type: 1),
        const Forum(30, '另一个', type: 0),
      ];
      final payload = AppBackupPayload(
        version: AppBackupPayload.currentVersion,
        exportedAt: '2026-12-14T09:00:00.000Z',
        settings: settings,
        favouriteForums: forums,
      );

      final json = encodeBackup(payload);
      final decoded = decodeBackup(json);

      expect(decoded.version, AppBackupPayload.currentVersion);
      expect(decoded.exportedAt, '2026-12-14T09:00:00.000Z');
      expect(decoded.settings, equals(settings));
      expect(decoded.settings['blockedTopics'], equals(settings['blockedTopics']));
      expect(decoded.favouriteForums.length, 3);
      expect(
        decoded.favouriteForums.map((f) => f.identity.storageKey).toList(),
        ['0:10', '1:20', '0:30'],
      );
      expect(
        decoded.favouriteForums.map((f) => f.name).toList(),
        ['主版', '专区', '另一个'],
      );
    });

    test('编码后的 JSON 不含账号敏感字段 cid/cookie/accounts', () {
      final json = encodeBackup(
        AppBackupPayload(
          version: AppBackupPayload.currentVersion,
          exportedAt: 'now',
          settings: _fullSettings(),
          favouriteForums: const [Forum(1, 'A')],
        ),
      );
      expect(json.contains('cid'), isFalse);
      expect(json.contains('cookie'), isFalse);
      expect(json.contains('accounts'), isFalse);
      expect(json.contains('lastCheckInByUid'), isFalse);
    });
  });

  group('decodeBackup 非法输入', () {
    test('空串抛出 FormatException', () {
      expect(() => decodeBackup('   '), throwsA(isA<FormatException>()));
    });

    test('非法 JSON 抛出 FormatException', () {
      expect(
        () => decodeBackup('{ not json'),
        throwsA(isA<FormatException>()),
      );
    });

    test('非 Map 顶层（数组）抛出 FormatException', () {
      expect(() => decodeBackup('[]'), throwsA(isA<FormatException>()));
    });

    test('错误的 app 标识抛出 FormatException', () {
      final raw = json.encode({
        'app': 'other_app',
        'version': 1,
        'settings': {},
        'favouriteForums': [],
      });
      expect(() => decodeBackup(raw), throwsA(isA<FormatException>()));
    });

    test('不支持的版本 99 抛出 FormatException', () {
      final raw = json.encode({
        'app': AppBackupPayload.appIdentifier,
        'version': 99,
        'settings': {},
        'favouriteForums': [],
      });
      expect(() => decodeBackup(raw), throwsA(isA<FormatException>()));
    });
  });

  group('decodeBackup 脏数据容错', () {
    test('缺失可选字段时优雅降级为空 settings / 空版块', () {
      final raw = json.encode({
        'app': AppBackupPayload.appIdentifier,
        'version': 1,
      });
      final decoded = decodeBackup(raw);
      expect(decoded.settings, isEmpty);
      expect(decoded.favouriteForums, isEmpty);
      expect(decoded.exportedAt, '');
    });

    test('favouriteForums 混杂脏数据时跳过非法项并按 fid+type 去重', () {
      final raw = json.encode({
        'app': AppBackupPayload.appIdentifier,
        'version': 1,
        'exportedAt': 't',
        'settings': {'themeMode': 0, 'extra': 'x'},
        'favouriteForums': [
          {'fid': 1, 'name': 'A', 'type': 0},
          {'fid': 1, 'name': 'A duplicate', 'type': 0},
          {'fid': 1, 'name': 'A sub', 'type': 1},
          {'fid': 'bad', 'name': 'B'},
          {'fid': 2, 'name': '  '},
          {'fid': 3},
          'not-a-map',
          null,
        ],
      });
      final decoded = decodeBackup(raw);
      expect(decoded.settings['themeMode'], 0);
      expect(decoded.settings['extra'], 'x');
      expect(decoded.favouriteForums.length, 2);
      expect(decoded.favouriteForums[0].fid, 1);
      expect(decoded.favouriteForums[0].type, 0);
      expect(decoded.favouriteForums[0].name, 'A');
      expect(decoded.favouriteForums[1].fid, 1);
      expect(decoded.favouriteForums[1].type, 1);
      expect(decoded.favouriteForums[1].name, 'A sub');
    });

    test('settings 非 Map 时回退为空 Map', () {
      final raw = json.encode({
        'app': AppBackupPayload.appIdentifier,
        'version': 1,
        'settings': 'oops',
      });
      expect(decodeBackup(raw).settings, isEmpty);
    });
  });

  group('blockedTopics 规则模型', () {
    test('toJson 后的规则可被 decodeBlockedTopicRules 解析', () {
      final rule = BlockedTopicRule(
        tid: 42,
        subject: 's',
        mode: BlockedTopicMode.hide,
        createdAtMs: 1,
      );
      final encoded = json.encode([rule.toJson()]);
      final parsed = decodeBlockedTopicRules(encoded);
      expect(parsed.length, 1);
      expect(parsed.first.tid, 42);
      expect(parsed.first.mode, BlockedTopicMode.hide);
    });
  });
}
