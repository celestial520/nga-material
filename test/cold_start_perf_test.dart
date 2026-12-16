import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nga_material/core/theme.dart';
import 'package:nga_material/data/core/app_database.dart';
import 'package:nga_material/data/models/base_url_config.dart';
import 'package:nga_material/data/models/forum.dart';
import 'package:nga_material/data/models/notification.dart';
import 'package:nga_material/data/models/user.dart';
import 'package:nga_material/data/repositories/forum_repository.dart';
import 'package:nga_material/data/repositories/message_repository.dart';
import 'package:nga_material/data/repositories/update_repository.dart';
import 'package:nga_material/data/repositories/user_repository.dart';
import 'package:nga_material/main.dart';
import 'package:nga_material/providers/app_providers.dart';
import 'package:nga_material/ui/pages/forums_page.dart';
import 'package:nga_material/ui/pages/home_shell.dart';
import 'package:sembast/sembast_memory.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(HomeShell.resetStartupTasksForTest);
  tearDown(HomeShell.resetStartupTasksForTest);

  Future<AppStorage> createTestStorage(
    String dbName, {
    Map<String, Object> initialPrefs = const {},
  }) async {
    SharedPreferences.setMockInitialValues(initialPrefs);
    final prefs = await SharedPreferences.getInstance();
    final db = await databaseFactoryMemory.openDatabase(dbName);
    addTearDown(() async {
      await db.close();
    });
    return AppStorage.forTesting(database: db, prefs: prefs);
  }

  group('Cold-start performance & cache optimizations', () {
    test('AppThemeBuilder caches light and dark ThemeData per preset', () {
      for (final preset in AppColorPreset.values) {
        expect(
          identical(
            AppThemeBuilder.buildLight(preset),
            AppThemeBuilder.buildLight(preset),
          ),
          isTrue,
        );
        expect(
          identical(
            AppThemeBuilder.buildDark(preset),
            AppThemeBuilder.buildDark(preset),
          ),
          isTrue,
        );
      }
      expect(
        identical(
          AppThemeBuilder.buildLight(AppColorPreset.ngaClassic),
          AppThemeBuilder.buildLight(AppColorPreset.m3Indigo),
        ),
        isFalse,
      );
      expect(
        identical(
          AppThemeBuilder.buildLight(AppColorPreset.ngaClassic),
          AppThemeBuilder.buildDark(AppColorPreset.ngaClassic),
        ),
        isFalse,
      );
    });

    test(
      'dioProvider and blockMatcherProvider ignore unrelated settings updates',
      () async {
        final storage = await createTestStorage('narrow_provider_watch.db');
        final container = ProviderContainer(
          overrides: [appStorageProvider.overrideWithValue(storage)],
        );
        addTearDown(container.dispose);

        var dioRebuilds = 0;
        var matcherRebuilds = 0;
        container.listen(dioProvider, (_, _) => dioRebuilds++);
        container.listen(blockMatcherProvider, (_, _) => matcherRebuilds++);

        final initialDio = container.read(dioProvider);
        final initialMatcher = container.read(blockMatcherProvider);

        await container
            .read(settingsProvider.notifier)
            .markCheckInIfNeeded('1001', '2026-12-16');
        await container
            .read(settingsProvider.notifier)
            .setDownloadMirror(DownloadMirror.ghProxyOrg);
        await container.pump();

        expect(dioRebuilds, 0);
        expect(matcherRebuilds, 0);
        expect(identical(container.read(dioProvider), initialDio), isTrue);
        expect(
          identical(container.read(blockMatcherProvider), initialMatcher),
          isTrue,
        );

        await container
            .read(settingsProvider.notifier)
            .setBaseUrlPreset(BaseUrlPreset.ngaBbs);
        await container.pump();
        await container
            .read(settingsProvider.notifier)
            .setUserAgentPreset(UserAgentPreset.ios);
        await container.pump();
        expect(dioRebuilds, 2);
        expect(matcherRebuilds, 0);

        await container.read(settingsProvider.notifier).addBlockUser('spammer');
        await container.pump();
        expect(dioRebuilds, 2);
        expect(matcherRebuilds, 1);
      },
    );

    testWidgets('NgaMaterialApp skips root rebuild on markCheckInIfNeeded', (
      tester,
    ) async {
      final storage = await createTestStorage(
        'nga_app_select.db',
        initialPrefs: {
          'settings_auto_check_update': false,
          'settings_auto_check_in': false,
        },
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appStorageProvider.overrideWithValue(storage),
            favouriteForumsProvider.overrideWith(
              () => _StaticFavouriteForumsNotifier(const []),
            ),
            accountProvider.overrideWith(_EmptyAccountNotifier.new),
          ],
          child: const NgaMaterialApp(),
        ),
      );
      await tester.pump();

      final beforeApp = tester.widget<MaterialApp>(find.byType(MaterialApp));
      final container = ProviderScope.containerOf(
        tester.element(find.byType(NgaMaterialApp)),
      );

      await container
          .read(settingsProvider.notifier)
          .markCheckInIfNeeded('1001', '2026-12-16');
      await tester.pump();

      final afterCheckInApp = tester.widget<MaterialApp>(
        find.byType(MaterialApp),
      );
      expect(identical(beforeApp, afterCheckInApp), isTrue);

      await container
          .read(settingsProvider.notifier)
          .setThemeMode(ThemeMode.dark);
      await tester.pump();

      final afterThemeApp = tester.widget<MaterialApp>(
        find.byType(MaterialApp),
      );
      expect(identical(beforeApp, afterThemeApp), isFalse);
      expect(afterThemeApp.themeMode, ThemeMode.dark);

      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets(
      'HomeShell lazy-mounts tabs, preserves visited state, and cancels timers on dispose',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final storage = await createTestStorage(
          'home_shell_lazy_tabs.db',
          initialPrefs: {'settings_auto_check_update': false},
        );
        final initCounts = <int, int>{};

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              appStorageProvider.overrideWithValue(storage),
              accountProvider.overrideWith(_EmptyAccountNotifier.new),
            ],
            child: MaterialApp(
              home: HomeShell(
                accountTasksDelay: const Duration(seconds: 5),
                updateCheckDelay: const Duration(seconds: 10),
                tabBuilder: (index) => _StatefulSpyTab(
                  index: index,
                  onInit: () => initCounts[index] = (initCounts[index] ?? 0) + 1,
                ),
              ),
            ),
          ),
        );
        await tester.pump();

        expect(initCounts.keys, {0});
        expect(find.text('Tab 0 count: 0'), findsOneWidget);

        await tester.tap(find.text('收藏'));
        await tester.pumpAndSettle();

        expect(initCounts.keys, {0, 1});
        expect(initCounts[1], 1);

        await tester.tap(find.text('Increment 1'));
        await tester.pump();
        expect(find.text('Tab 1 count: 1'), findsOneWidget);

        await tester.tap(find.text('版块'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('收藏'));
        await tester.pumpAndSettle();

        expect(initCounts[1], 1);
        expect(find.text('Tab 1 count: 1'), findsOneWidget);
        expect(initCounts.containsKey(2), isFalse);
        expect(initCounts.containsKey(3), isFalse);

        // Disposing before timers expire must leave zero pending timers.
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );

    testWidgets(
      'HomeShell staggers unread refresh and auto check-in after delay',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final storage = await createTestStorage(
          'home_shell_staggered.db',
          initialPrefs: {
            'settings_auto_check_update': false,
            'settings_auto_check_in': true,
          },
        );
        final events = <String>[];

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              appStorageProvider.overrideWithValue(storage),
              accountProvider.overrideWith(
                () => _SignedInAccountNotifier(
                  const CacheUser('1001', 'cid', 'Tester', true),
                ),
              ),
              messageRepositoryProvider.overrideWithValue(
                _SpyMessageRepository(events),
              ),
              userRepositoryProvider.overrideWithValue(
                _SpyUserRepository(storage.database, events),
              ),
            ],
            child: MaterialApp(
              home: HomeShell(
                accountTasksDelay: const Duration(milliseconds: 500),
                updateCheckDelay: const Duration(milliseconds: 1200),
                tabBuilder: (index) => Text('Tab $index'),
              ),
            ),
          ),
        );
        await tester.pump();
        expect(events, isEmpty);

        await tester.pump(const Duration(milliseconds: 400));
        expect(events, isEmpty);

        await tester.pump(const Duration(milliseconds: 150));
        await tester.pump();
        expect(events, ['unread', 'checkIn']);

        await tester.pumpWidget(const SizedBox.shrink());
      },
    );

    testWidgets(
      'ForumsPage does not fetch forumCategoriesProvider until 全部版块 tab is opened',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        var categoryLoads = 0;
        const sampleCategory = ForumCategory(
          'cat1',
          '综合讨论',
          [
            ForumGroup('主版块', [Forum(7, '艾泽拉斯议事厅')]),
          ],
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              favouriteForumsProvider.overrideWith(
                () => _StaticFavouriteForumsNotifier(const [Forum(7, '议事厅')]),
              ),
              forumCategoriesProvider.overrideWith((ref) async {
                categoryLoads++;
                return const [sampleCategory];
              }),
            ],
            child: const MaterialApp(
              home: ForumsPage(enableNetworkIcons: false),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(categoryLoads, 0);
        expect(find.text('议事厅'), findsOneWidget);

        await tester.tap(find.text('全部版块'));
        await tester.pumpAndSettle();

        expect(categoryLoads, 1);
        expect(find.text('综合讨论'), findsOneWidget);
        expect(find.text('艾泽拉斯议事厅'), findsOneWidget);
      },
    );

    testWidgets(
      'ForumsPage uses 1000px cacheExtent, bouncing no-stretch physics, zero scrolledUnderElevation, and zero ClipRRect cards on both tabs',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        const sampleCategory = ForumCategory(
          'cat1',
          '综合讨论',
          [
            ForumGroup('主版块', [Forum(7, '艾泽拉斯议事厅')]),
          ],
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              favouriteForumsProvider.overrideWith(
                () => _StaticFavouriteForumsNotifier(const [Forum(7, '议事厅')]),
              ),
              forumCategoriesProvider.overrideWith((ref) async {
                return const [sampleCategory];
              }),
            ],
            child: const MaterialApp(
              home: ForumsPage(enableNetworkIcons: false),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final appBar = tester.widget<AppBar>(find.byType(AppBar));
        expect(appBar.scrolledUnderElevation, 0);

        final favGrid = tester.widget<GridView>(find.byType(GridView));
        expect(favGrid.scrollCacheExtent, const ScrollCacheExtent.pixels(1000));
        expect(favGrid.physics, isA<BouncingScrollPhysics>());
        expect(
          find.descendant(
            of: find.byType(GridView),
            matching: find.byType(StretchingOverscrollIndicator),
          ),
          findsNothing,
        );
        expect(
          tester
              .widgetList<StretchingOverscrollIndicator>(
                find.byType(StretchingOverscrollIndicator),
              )
              .where(
                (w) =>
                    w.axisDirection == AxisDirection.down ||
                    w.axisDirection == AxisDirection.up,
              ),
          isEmpty,
        );
        expect(
          find.descendant(
            of: find.byType(GridView),
            matching: find.byType(ClipRRect),
          ),
          findsNothing,
        );

        await tester.tap(find.text('全部版块'));
        await tester.pumpAndSettle();

        final catScroll = tester.widget<CustomScrollView>(
          find.byType(CustomScrollView),
        );
        expect(
          catScroll.scrollCacheExtent,
          const ScrollCacheExtent.pixels(1000),
        );
        expect(catScroll.physics, isA<BouncingScrollPhysics>());
        expect(
          find.descendant(
            of: find.byType(CustomScrollView),
            matching: find.byType(StretchingOverscrollIndicator),
          ),
          findsNothing,
        );
        expect(
          tester
              .widgetList<StretchingOverscrollIndicator>(
                find.byType(StretchingOverscrollIndicator),
              )
              .where(
                (w) =>
                    w.axisDirection == AxisDirection.down ||
                    w.axisDirection == AxisDirection.up,
              ),
          isEmpty,
        );
        expect(
          find.descendant(
            of: find.byType(CustomScrollView),
            matching: find.byType(ClipRRect),
          ),
          findsNothing,
        );
      },
    );

    group('forumCategoriesProvider cache-first', () {
      Future<void> seedCategories(
        Database db, {
        required DateTime updatedAt,
        required String categoryName,
      }) async {
        await stringMapStoreFactory.store('forum_categories').record('categories').put(db, {
          'updatedAt': updatedAt.millisecondsSinceEpoch,
          'categories': [
            ForumCategory(
              'c1',
              categoryName,
              const [
                ForumGroup('分组', [Forum(7, '议事厅')]),
              ],
            ).toJson(),
          ],
        });
      }

      Dio createMockCategoryDio(
        String remoteCategoryName,
        void Function() onRequest, {
        Completer<void>? completedSignal,
      }) {
        final dio = Dio();
        dio.httpClientAdapter = _MemoryDioAdapter((options) async {
          onRequest();
          final payload = json.encode({
            '0': {
              '_id': 'c1',
              'name': remoteCategoryName,
              'groups': [
                {
                  'name': '分组',
                  'forums': [
                    {'fid': 7, 'name': '议事厅'},
                  ],
                },
              ],
            },
          });
          if (completedSignal != null && !completedSignal.isCompleted) {
            scheduleMicrotask(completedSignal.complete);
          }
          return ResponseBody.fromString(
            payload,
            200,
            headers: {
              Headers.contentTypeHeader: [Headers.jsonContentType],
            },
          );
        });
        return dio;
      }

      test('fresh cache returns cached categories with zero network calls', () async {
        final storage = await createTestStorage('cat_fresh_cache.db');
        await seedCategories(
          storage.database,
          updatedAt: DateTime.now(),
          categoryName: '本地新鲜分类',
        );
        var networkCalls = 0;
        final dio = createMockCategoryDio('远程分类', () => networkCalls++);

        final container = ProviderContainer(
          overrides: [
            appStorageProvider.overrideWithValue(storage),
            forumRepositoryProvider.overrideWithValue(
              ForumRepository(storage.database, dio, () async => null),
            ),
          ],
        );
        addTearDown(container.dispose);

        final categories = await container.read(forumCategoriesProvider.future);
        await Future<void>.delayed(Duration.zero);

        expect(categories.single.name, '本地新鲜分类');
        expect(networkCalls, 0);
      });

      test('stale cache returns immediately then refreshes in background', () async {
        final storage = await createTestStorage('cat_stale_cache.db');
        await seedCategories(
          storage.database,
          updatedAt: DateTime.now().subtract(const Duration(hours: 25)),
          categoryName: '旧缓存分类',
        );
        var networkCalls = 0;
        final dio = createMockCategoryDio('后台刷新分类', () => networkCalls++);

        final container = ProviderContainer(
          overrides: [
            appStorageProvider.overrideWithValue(storage),
            forumRepositoryProvider.overrideWithValue(
              ForumRepository(storage.database, dio, () async => null),
            ),
          ],
        );
        addTearDown(container.dispose);

        final updatedCompleter = Completer<List<ForumCategory>>();
        final sub = container.listen(forumCategoriesProvider, (prev, next) {
          final value = next.value;
          if (value != null &&
              value.isNotEmpty &&
              value.first.name == '后台刷新分类' &&
              !updatedCompleter.isCompleted) {
            updatedCompleter.complete(value);
          }
        });
        addTearDown(sub.close);

        final immediate = await container.read(forumCategoriesProvider.future);
        expect(immediate.single.name, '旧缓存分类');

        final refreshed = await updatedCompleter.future.timeout(
          const Duration(seconds: 2),
        );
        expect(refreshed.single.name, '后台刷新分类');
        expect(networkCalls, 1);

        final entry = await ForumRepository(
          storage.database,
          dio,
          () async => null,
        ).getCachedForumCategoriesEntry();
        expect(entry?.categories.single.name, '后台刷新分类');
      });

      test('empty cache fetches remotely and persists updatedAt and categories', () async {
        final storage = await createTestStorage('cat_empty_cache.db');
        var networkCalls = 0;
        final dio = createMockCategoryDio('首次远程分类', () => networkCalls++);
        final repo = ForumRepository(storage.database, dio, () async => null);

        final container = ProviderContainer(
          overrides: [
            appStorageProvider.overrideWithValue(storage),
            forumRepositoryProvider.overrideWithValue(repo),
          ],
        );
        addTearDown(container.dispose);

        final categories = await container.read(forumCategoriesProvider.future);
        expect(categories.single.name, '首次远程分类');
        expect(networkCalls, 1);

        final persisted = await repo.getCachedForumCategoriesEntry();
        expect(persisted, isNotNull);
        expect(persisted!.categories.single.name, '首次远程分类');
        expect(persisted.updatedAt, isNotNull);
      });
    });
  });
}

class _EmptyAccountNotifier extends AccountNotifier {
  @override
  Future<AccountState> build() async => const AccountState();
}

class _SignedInAccountNotifier extends AccountNotifier {
  _SignedInAccountNotifier(this._user);

  final CacheUser _user;

  @override
  Future<AccountState> build() async =>
      AccountState(activeUser: _user, accounts: [_user]);
}

class _StaticFavouriteForumsNotifier extends FavouriteForumsNotifier {
  _StaticFavouriteForumsNotifier(this._items);

  final List<Forum> _items;

  @override
  Future<List<Forum>> build() async => _items;
}

class _StatefulSpyTab extends StatefulWidget {
  const _StatefulSpyTab({required this.index, required this.onInit});

  final int index;
  final VoidCallback onInit;

  @override
  State<_StatefulSpyTab> createState() => _StatefulSpyTabState();
}

class _StatefulSpyTabState extends State<_StatefulSpyTab> {
  int _count = 0;

  @override
  void initState() {
    super.initState();
    widget.onInit();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Text('Tab ${widget.index} count: $_count'),
        TextButton(
          onPressed: () => setState(() => _count++),
          child: Text('Increment ${widget.index}'),
        ),
      ],
    );
  }
}

class _SpyMessageRepository extends MessageRepository {
  _SpyMessageRepository(this._events) : super(Dio());

  final List<String> _events;

  @override
  Future<NotificationData> getNotifications() async {
    _events.add('unread');
    return const NotificationData(unread: 3);
  }
}

class _SpyUserRepository extends UserRepository {
  _SpyUserRepository(Database db, this._events) : super(db, Dio());

  final List<String> _events;

  @override
  Future<String> checkIn() async {
    _events.add('checkIn');
    return '签到成功';
  }
}

class _MemoryDioAdapter implements HttpClientAdapter {
  _MemoryDioAdapter(this._responder);

  final Future<ResponseBody> Function(RequestOptions options) _responder;

  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) => _responder(options);
}
