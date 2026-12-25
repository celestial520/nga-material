import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nga_material/core/thread_read_mode.dart';
import 'package:nga_material/data/core/app_database.dart';
import 'package:nga_material/data/hupu/hupu_models.dart';
import 'package:nga_material/data/hupu/hupu_parser.dart';
import 'package:nga_material/data/hupu/hupu_tree_builder.dart';
import 'package:nga_material/providers/app_providers.dart';
import 'package:sembast/sembast_memory.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  group('v2.0.35 Hupu threaded tree text/floor/light-order nesting', () {
    test(
      'nests child reply by quoteContentHtml even when quotePid and quoteAuthor are missing',
      () {
        const replies = [
          HupuReply(
            pid: '100',
            author: '虎扑JRs',
            contentHtml: '<p>别人行我也行，至于别人行了，自己还不行那是自己不想</p>',
          ),
          HupuReply(
            pid: '101',
            author: '虎扑JRs',
            quoteContentHtml: '<p>别人行我也行，至于别人行了，自己还不行那是自己不想</p>',
            contentHtml: '<p>想起了飞驰人生里面沙溢说的，输给外国人可以，但输给自己人就……</p>',
          ),
        ];

        final nodes = buildHupuThreadedTree(replies);
        expect(nodes, hasLength(2));
        expect(nodes[0].reply.pid, '100');
        expect(nodes[0].depth, 0);
        expect(nodes[0].hasChildren, isTrue);
        expect(nodes[1].reply.pid, '101');
        expect(nodes[1].depth, 1);
        expect(nodes[1].parentReply?.pid, '100');
      },
    );

    test(
      'nests child reply even when parent appears later in light-sorted list',
      () {
        const lights = [
          HupuReply(
            pid: '202',
            author: '虎扑JRs',
            lights: 50,
            quoteContentHtml: '一次性生成几千万几亿行代码直接就是完美的？',
            contentHtml: '改一次就得通篇重新验证',
          ),
          HupuReply(
            pid: '201',
            author: '虎扑JRs',
            lights: 30,
            contentHtml: '一次性生成几千万几亿行代码直接就是完美的？没有bug？',
          ),
        ];

        final nodes = buildHupuThreadedTree(lights);
        expect(nodes, hasLength(2));
        expect(nodes[0].reply.pid, '201');
        expect(nodes[0].depth, 0);
        expect(nodes[1].reply.pid, '202');
        expect(nodes[1].depth, 1);
        expect(nodes[1].parentReply?.pid, '201');
      },
    );

    test(
      'does not falsely nest unrelated replies that share generic author 虎扑JRs',
      () {
        const replies = [
          HupuReply(pid: '301', author: '虎扑JRs', contentHtml: '第一条无关评论'),
          HupuReply(
            pid: '302',
            author: '虎扑JRs',
            quoteAuthor: '虎扑JRs',
            quoteContentHtml: '被折叠的另一页回复内容',
            contentHtml: '第二条回复',
          ),
        ];

        final nodes = buildHupuThreadedTree(replies);
        expect(nodes, hasLength(2));
        expect(nodes[0].depth, 0);
        expect(nodes[1].depth, 0);
      },
    );

    test('parseThreadApiJson reads snake_case quote_pid and quote_data', () {
      final detail = HupuParser.parseThreadApiJson({
        'data': {
          'thread': {'tid': '999', 'title': '测试', 'content': '主贴'},
          'replies': [
            {'reply_id': '10', 'floor': 1, 'content': '父回复正文内容'},
            {
              'reply_id': '11',
              'floor': 2,
              'quote_pid': '10',
              'quote_data': {'content': '父回复正文内容', 'author_name': '路人甲'},
              'content': '子回复正文',
            },
          ],
        },
      }, tid: '999');

      expect(detail, isNotNull);
      expect(detail!.replies[1].quotePid, '10');
      expect(detail.replies[1].quoteAuthor, '路人甲');
    });

    test(
      'parseThreadHtml extracts __NEXT_DATA__ detail.replies.list, allLightCount, and author.puname',
      () {
        final nextData = {
          'props': {
            'pageProps': {
              'detail': {
                'thread': {
                  'tid': '63881234',
                  'title': '华为手机到底如何',
                  'content': '<p>想换手机问问大家体验</p>',
                  'author': {'puname': '虎扑JR0130365691', 'euid': 'u1001'},
                  'replies': 13,
                  'allLightCount': 9,
                  'topicName': '手机区',
                },
                'lights': [
                  {
                    'pid': '5001',
                    'floor': 1,
                    'content': '<p>续航和信号确实不错</p>',
                    'allLightCount': 42,
                    'author': {'puname': '数码老哥', 'euid': 'u2001'},
                  },
                ],
                'replies': {
                  'total': 2,
                  'list': [
                    {
                      'pid': '5001',
                      'floor': 1,
                      'content': '<p>续航和信号确实不错</p>',
                      'allLightCount': 42,
                      'author': {'puname': '数码老哥', 'euid': 'u2001'},
                    },
                    {
                      'pid': '5002',
                      'floor': 2,
                      'content': '<p>同感，拍照也很稳</p>',
                      'allLightCount': 7,
                      'author': {'puname': '摄影达人', 'euid': 'u2002'},
                      'quote': {
                        'pid': '5001',
                        'content': '<p>续航和信号确实不错</p>',
                        'author': {'puname': '数码老哥'},
                      },
                    },
                  ],
                },
              },
            },
          },
        };
        final html =
            '<!doctype html><html><body>'
            '<script id="__NEXT_DATA__" type="application/json">'
            '${jsonEncode(nextData)}'
            '</script></body></html>';

        final detail = HupuParser.parseThreadHtml(html, tid: '63881234');
        expect(detail, isNotNull);
        expect(detail!.author, '虎扑JR0130365691');
        expect(detail.lightsCount, 9);
        expect(detail.repliesCount, 13);
        expect(detail.maxPage, 2);
        expect(detail.lights, hasLength(1));
        expect(detail.lights.first.lights, 42);
        expect(detail.lights.first.author, '数码老哥');
        expect(detail.replies, hasLength(2));
        expect(detail.replies[0].lights, 42);
        expect(detail.replies[1].author, '摄影达人');
        expect(detail.replies[1].lights, 7);
        expect(detail.replies[1].quotePid, '5001');

        final tree = buildHupuThreadedTree(detail.replies);
        expect(tree, hasLength(2));
        expect(tree[0].depth, 0);
        expect(tree[1].depth, 1);
        expect(tree[1].parentReply?.pid, '5001');
      },
    );

    test(
      'hupuTreeModeProvider stays isolated from NGA settingsProvider.threadReadMode',
      () async {
        SharedPreferences.setMockInitialValues({});
        final prefs = await SharedPreferences.getInstance();
        final db = await databaseFactoryMemory.openDatabase(
          'v2035_tree_isolation.db',
        );
        final storage = AppStorage.forTesting(database: db, prefs: prefs);

        final container = ProviderContainer(
          overrides: [appStorageProvider.overrideWithValue(storage)],
        );
        addTearDown(() async {
          container.dispose();
          await db.close();
        });

        // 1. User enables tree mode in NGA.
        await container
            .read(settingsProvider.notifier)
            .setThreadReadMode(ThreadReadMode.tree);
        expect(
          container.read(settingsProvider).threadReadMode,
          ThreadReadMode.tree,
        );

        // 2. First time opening Hupu inherits true, then user disables tree mode in Hupu.
        expect(container.read(hupuTreeModeProvider), isTrue);
        await container.read(hupuTreeModeProvider.notifier).setEnabled(false);
        expect(container.read(hupuTreeModeProvider), isFalse);

        // 3. Returning to NGA must still preserve ThreadReadMode.tree.
        expect(
          container.read(settingsProvider).threadReadMode,
          ThreadReadMode.tree,
        );
      },
    );
  });
}
