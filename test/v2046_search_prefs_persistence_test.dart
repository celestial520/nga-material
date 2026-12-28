import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nga_material/data/core/app_database.dart';
import 'package:nga_material/data/sources/federated_search_service.dart';
import 'package:nga_material/data/sources/forum_source.dart';
import 'package:nga_material/providers/app_providers.dart';
import 'package:nga_material/ui/pages/search_page.dart';
import 'package:sembast/sembast_memory.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _CapturedQuery {
  const _CapturedQuery({
    required this.sources,
    required this.includeContent,
    required this.sort,
  });

  final Set<ForumSource> sources;
  final bool includeContent;
  final FederatedSortMode sort;
}

class _CapturingSearchService extends FederatedSearchService {
  _CapturingSearchService({required this.onQuery}) : super(const []);

  final void Function(_CapturedQuery query) onQuery;

  @override
  Future<FederatedSearchResult> search({
    required String keyword,
    required Set<ForumSource> sources,
    int page = 1,
    bool includeContent = false,
    FederatedSortMode sort = FederatedSortMode.relevance,
    Set<String> existingKeys = const <String>{},
  }) async {
    onQuery(
      _CapturedQuery(
        sources: sources,
        includeContent: includeContent,
        sort: sort,
      ),
    );
    return FederatedSearchResult(
      items: const [],
      hasMoreBySource: {for (final s in sources) s: false},
      errorsBySource: const {},
    );
  }
}

void main() {
  group('v2.0.46 SearchPage 筛选偏好自动保存与恢复', () {
    testWidgets(
      '切换来源/包含正文/排序/搜版块后自动持久化，重新进入页面直接沿用上次选择',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        final prefs = await SharedPreferences.getInstance();
        final db = await databaseFactoryMemory.openDatabase(
          'v2046_search_prefs_${DateTime.now().microsecondsSinceEpoch}.db',
        );
        addTearDown(() => db.close());
        final storage = AppStorage.forTesting(database: db, prefs: prefs);

        final queries = <_CapturedQuery>[];
        final fakeService = _CapturingSearchService(onQuery: queries.add);

        Future<void> mountPage({ForumSource? initialSource}) async {
          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                appStorageProvider.overrideWithValue(storage),
                federatedSearchServiceProvider.overrideWithValue(fakeService),
              ],
              child: MaterialApp(
                home: SearchPage(initialSource: initialSource),
              ),
            ),
          );
          await tester.pumpAndSettle();
        }

        // 1. 首次进入：切换为 NGA+虎扑、包含正文、热议排序
        await mountPage();
        await tester.tap(find.text('NGA+虎扑'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('包含正文'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('热议'));
        await tester.pumpAndSettle();

        // 2. 卸载页面并重新进入：应自动恢复上次选择的全部筛选条件
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
        await mountPage();

        final searchBar = find.byType(SearchBar);
        await tester.enterText(searchBar, '显卡');
        await tester.tap(find.byTooltip('搜索'));
        await tester.pumpAndSettle();

        expect(queries, isNotEmpty);
        expect(queries.last.sources, {ForumSource.nga, ForumSource.hupu});
        expect(queries.last.includeContent, isTrue);
        expect(queries.last.sort, FederatedSortMode.replies);

        // 3. 切换为搜版块 + 仅虎扑，重进页面应恢复为搜版块模式与虎扑来源
        await tester.tap(find.text('虎扑'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('搜版块'));
        await tester.pumpAndSettle();

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
        await mountPage();

        final forumChip = tester.widget<ChoiceChip>(
          find.widgetWithText(ChoiceChip, '搜版块'),
        );
        final hupuChip = tester.widget<ChoiceChip>(
          find.widgetWithText(ChoiceChip, '虎扑'),
        );
        expect(forumChip.selected, isTrue);
        expect(hupuChip.selected, isTrue);

        // 4. 显式传入 initialSource 时仍优先尊重入口指定的来源
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
        await mountPage(initialSource: ForumSource.nga);

        final ngaChip = tester.widget<ChoiceChip>(
          find.widgetWithText(ChoiceChip, 'NGA'),
        );
        expect(ngaChip.selected, isTrue);
      },
    );
  });
}
