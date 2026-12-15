import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:nga_material/core/page_transitions.dart';
import 'package:nga_material/ui/widgets/spring_popup_menu.dart';

void main() {
  group('PhysicsSpringCurve - 真物理弹簧数值', () {
    test('端点精确且存在真实物理过冲', () {
      final curve = PhysicsSpringCurve();
      expect(curve.transform(0.0), 0.0);
      expect(curve.transform(1.0), 1.0);
      var maxVal = 0.0;
      for (var i = 1; i < 100; i++) {
        final t = 0.1 + (0.7 - 0.1) * i / 100;
        final v = curve.transform(t);
        if (v > maxVal) maxVal = v;
      }
      expect(maxVal, greaterThan(1.0));
    });
  });

  group('computeSourceContainerMetrics - 纯函数数值', () {
    const screen = Size(400, 800);
    const origin = Rect.fromLTWH(40, 100, 200, 160);

    test('t = 0.0 起始态从来源矩形出发', () {
      final m = computeSourceContainerMetrics(
        t: 0.0,
        origin: origin,
        screen: screen,
        sourceBorderRadius: 18.0,
      );
      expect(m.clipRect, origin);
      expect(m.borderRadius, 18.0);
      expect(m.scrimAlpha, 0.0);
      expect(m.shadowAlpha, 0.0);
      expect(m.contentOffset, const Offset(40, 100));
    });

    test('t = 1.0 展开态铺满整屏', () {
      final m = computeSourceContainerMetrics(
        t: 1.0,
        origin: origin,
        screen: screen,
        sourceBorderRadius: 18.0,
      );
      expect(m.clipRect, Offset.zero & screen);
      expect(m.borderRadius, 0.0);
      expect(m.contentScale, 1.0);
      expect(m.contentOffset, Offset.zero);
      expect(m.scrimAlpha, closeTo(0.26, 1e-9));
      expect(m.shadowAlpha, 0.0);
      expect(m.contentOpacity, 1.0);
    });

    test('t = 0.5 过渡中缩放、暗幕与投影', () {
      final m = computeSourceContainerMetrics(
        t: 0.5,
        origin: origin,
        screen: screen,
      );
      expect(m.contentScale, greaterThan(0.42));
      expect(m.contentScale, lessThan(1.0));
      expect(m.scrimAlpha, greaterThan(0.0));
      expect(m.shadowAlpha, greaterThan(0.0));
      expect(m.contentOpacity, 1.0);
    });
  });

  group('SourceContainerPageRoute - 容器展开转场冒烟', () {
    testWidgets('push → 过渡 → 静止 → pop 全程无异常', (tester) async {
      final navigatorKey = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: navigatorKey,
          home: Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () {
                  final route = SourceContainerPageRoute<void>(
                    sourceRect: const Rect.fromLTWH(20, 80, 180, 120),
                    builder: (_) => const Scaffold(
                      body: Center(child: Text('容器页面')),
                    ),
                  );
                  expect(route.opaque, isFalse);
                  navigatorKey.currentState!.push(route);
                },
                child: const Text('打开容器'),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('打开容器'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('容器页面'), findsOneWidget);

      await tester.pumpAndSettle();
      expect(find.text('容器页面'), findsOneWidget);

      navigatorKey.currentState!.pop();
      await tester.pumpAndSettle();
      expect(find.text('打开容器'), findsOneWidget);
      expect(find.text('容器页面'), findsNothing);
    });
  });

  group('SpringOptionPageRoute - 弹簧选项页转场冒烟', () {
    testWidgets('push → 过渡 → 静止 → pop 全程无异常', (tester) async {
      final navigatorKey = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: navigatorKey,
          home: Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () => navigatorKey.currentState!.push(
                  SpringOptionPageRoute<void>(
                    builder: (_) => const Scaffold(
                      body: Center(child: Text('弹簧选项页')),
                    ),
                  ),
                ),
                child: const Text('打开选项页'),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('打开选项页'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('弹簧选项页'), findsOneWidget);

      await tester.pumpAndSettle();
      navigatorKey.currentState!.pop();
      await tester.pumpAndSettle();
      expect(find.text('打开选项页'), findsOneWidget);
      expect(find.text('弹簧选项页'), findsNothing);
    });
  });

  group('showSpringMenu - 导出菜单与 trailingText', () {
    testWidgets('带计数文字菜单项正常渲染并回传选中值', (tester) async {
      String? picked;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (ctx) => Center(
                child: TextButton(
                  onPressed: () async {
                    picked = await showSpringMenu<String>(
                      context: ctx,
                      anchorRect: const Rect.fromLTWH(600, 40, 48, 48),
                      items: const [
                        SpringPopupMenuItem(
                          value: 'follow',
                          label: '关注此人',
                          icon: Icons.person_add_alt_1_outlined,
                          trailingText: '12',
                        ),
                        SpringPopupMenuItem(
                          value: 'note',
                          label: '添加备注',
                          trailingText: '3',
                        ),
                      ],
                    );
                  },
                  child: const Text('打开悬浮菜单'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('打开悬浮菜单'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 150));
      expect(find.text('关注此人'), findsOneWidget);
      expect(find.text('12'), findsOneWidget);
      expect(find.text('添加备注'), findsOneWidget);
      expect(find.text('3'), findsOneWidget);

      await tester.tap(find.text('添加备注'));
      await tester.pumpAndSettle();
      expect(picked, 'note');
      expect(find.text('添加备注'), findsNothing);
    });
  });

  group('SpringPopupMenuButton - Q 弹菜单冒烟', () {
    testWidgets('点击弹出菜单并回传选中值', (tester) async {
      String? selected;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: SpringPopupMenuButton<String>(
                tooltip: '更多操作',
                itemBuilder: (_) => const [
                  SpringPopupMenuItem(
                    value: 'edit',
                    label: '编辑选项',
                    icon: Icons.edit_outlined,
                  ),
                  SpringPopupMenuItem(value: 'delete', label: '删除选项'),
                ],
                onSelected: (v) => selected = v,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(Icons.more_vert));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 150));
      expect(find.text('编辑选项'), findsOneWidget);
      expect(find.text('删除选项'), findsOneWidget);

      await tester.tap(find.text('编辑选项'));
      await tester.pumpAndSettle();
      expect(selected, 'edit');
      expect(find.text('编辑选项'), findsNothing);
    });
  });
}
