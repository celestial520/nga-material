import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nga_material/core/check_in.dart';
import 'package:nga_material/data/core/app_database.dart';
import 'package:nga_material/data/core/nga_app_signer.dart';
import 'package:nga_material/data/models/message.dart';
import 'package:nga_material/data/models/notification.dart';
import 'package:nga_material/providers/app_providers.dart';
import 'package:sembast/sembast_memory.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  group('v1.1.16 client checksum & parsing', () {
    test('makeClientChecksum is deterministic for a fixed uid and timestamp', () {
      // 独立计算的期望值：md5(uid + md5(md5(salt1+ts) + salt2) + ts) + ts
      expect(
        NgaAppSigner.makeClientChecksum('12345', ts: '1700000000'),
        'c761e26c62692d01f947f6f3521cd8b31700000000',
      );
      expect(
        NgaAppSigner.makeClientChecksum('12345', ts: '1700000000'),
        NgaAppSigner.makeClientChecksum('12345', ts: '1700000000'),
      );
      expect(
        NgaAppSigner.makeClientChecksum('99999', ts: '1700000000'),
        isNot(NgaAppSigner.makeClientChecksum('12345', ts: '1700000000')),
      );
    });

    test('parses notification reply/msg/sys/unread/checked_in', () {
      final data = NotificationData.fromJson({
        'result': {
          'reply': {
            '0': {
              'type': 'reply',
              'from_uid': 11,
              'from_uname': 'Alice',
              'time': 1700000000,
              'about_id': 100,
              'about_id2': 101,
              'about_id4': 3,
              'text': 'good post',
            },
          },
          'msg': {
            '0': {
              'type': 'at',
              'from_uid': 12,
              'from_uname': 'Bob',
              'about_id': 200,
              'text': 'mentioned you',
            },
          },
          'sys': {
            '0': {'type': 'system', 'text': 'welcome'},
          },
          'unread_cnt': {'unread': '7'},
          'checked_in': 1,
        },
      });
      expect(data.replies.length, 1);
      expect(data.replies.first.aboutId, 100);
      expect(data.replies.first.aboutId2, 101);
      expect(data.replies.first.aboutId4, 3);
      expect(data.msgs.length, 1);
      expect(data.msgs.first.text, 'mentioned you');
      expect(data.sys.length, 1);
      expect(data.unread, 7, reason: '应从 unread_cnt.unread 回退解析');
      expect(data.checkedIn, isTrue);
      expect(data.all.length, 3);
    });

    test('parses direct unread and string checked_in flag', () {
      final data = NotificationData.fromJson({
        'result': {
          'unread': 2,
          'checked_in': '1',
          'reply': [],
        },
      });
      expect(data.unread, 2);
      expect(data.checkedIn, isTrue);
      expect(data.replies, isEmpty);
    });

    test('parses message list with did/currentPage/nextPage', () {
      final data = MessageListData.fromJson({
        'result': [
          {
            'did': 55,
            'subject': 'hello',
            'from_uid': 7,
            'from_username': 'Carol',
            'posts_num': 4,
            'last_modify': 1700000100,
            'last_from_username': 'Dave',
          },
        ],
        'currentPage': 1,
        'nextPage': 2,
      });
      expect(data.conversations.length, 1);
      expect(data.conversations.first.mid, 55);
      expect(data.conversations.first.subject, 'hello');
      expect(data.conversations.first.lastFromUsername, 'Dave');
      expect(data.currentPage, 1);
      expect(data.nextPage, 2);
      expect(data.hasMore, isTrue);
    });

    test('parses message detail and converts <br/> to newlines', () {
      final data = MessageDetailData.fromJson({
        'result': [
          {
            'id': 9,
            'subject': 're',
            'content': 'line1<br/>line2<br />line3',
            'addTime': 1700000000,
            'user': {'uid': 7, 'username': 'Carol'},
          },
        ],
        'currentPage': 1,
        'nextPage': 1,
      });
      expect(data.entries.length, 1);
      expect(data.entries.first.content, 'line1\nline2\nline3');
      expect(data.entries.first.uid, 7);
      expect(data.entries.first.username, 'Carol');
      expect(data.hasMore, isFalse);
    });

    test('check-in dedup keys by uid + date and detects success messages', () {
      expect(shouldCheckIn({}, '1001', '2026-12-14'), isTrue);
      expect(
        shouldCheckIn({'1001': '2026-12-14'}, '1001', '2026-12-14'),
        isFalse,
      );
      expect(
        shouldCheckIn({'1001': '2026-12-14'}, '1002', '2026-12-14'),
        isTrue,
        reason: '不同 uid 互不影响',
      );
      expect(shouldCheckIn({}, '', '2026-12-14'), isFalse);
      final marked = markCheckIn({}, '1001', '2026-12-14');
      expect(marked['1001'], '2026-12-14');
      expect(formatCheckInDate(DateTime(2026, 1, 2)), '2026-01-02');
      expect(isCheckInSuccessMessage('签到成功，获得 1 银币'), isTrue);
      expect(isCheckInSuccessMessage('你今天已经签到了'), isTrue);
      expect(isCheckInSuccessMessage('签到你失败了'), isFalse);
      expect(isCheckInSuccessMessage(''), isFalse);
    });

    testWidgets('autoCheckUpdate/autoCheckIn default on and persist toggles',
        (tester) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final db = await databaseFactoryMemory.openDatabase(
        'settings_persist_v116_test.db',
      );
      addTearDown(() async {
        await db.close();
      });
      final storage = AppStorage.forTesting(database: db, prefs: prefs);
      final container = ProviderContainer(
        overrides: [appStorageProvider.overrideWithValue(storage)],
      );
      addTearDown(container.dispose);

      final defaults = container.read(settingsProvider);
      expect(defaults.autoCheckIn, isTrue);
      expect(defaults.autoCheckUpdate, isTrue);
      expect(defaults.lastCheckInByUid, isEmpty);

      await container.read(settingsProvider.notifier).setAutoCheckUpdate(false);
      expect(container.read(settingsProvider).autoCheckUpdate, isFalse);
      expect(prefs.getBool('settings_auto_check_update'), isFalse);

      await container.read(settingsProvider.notifier).setAutoCheckIn(false);
      expect(container.read(settingsProvider).autoCheckIn, isFalse);
      expect(prefs.getBool('settings_auto_check_in'), isFalse);

      final didMark = await container
          .read(settingsProvider.notifier)
          .markCheckInIfNeeded('1001', '2026-12-14');
      expect(didMark, isTrue);
      expect(
        container.read(settingsProvider).lastCheckInByUid['1001'],
        '2026-12-14',
      );
      final again = await container
          .read(settingsProvider.notifier)
          .markCheckInIfNeeded('1001', '2026-12-14');
      expect(again, isFalse);

      final container2 = ProviderContainer(
        overrides: [appStorageProvider.overrideWithValue(storage)],
      );
      addTearDown(container2.dispose);
      expect(container2.read(settingsProvider).autoCheckUpdate, isFalse);
      expect(container2.read(settingsProvider).autoCheckIn, isFalse);
      expect(
        container2.read(settingsProvider).lastCheckInByUid['1001'],
        '2026-12-14',
      );
    });
  });
}
