import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:nga_material/core/page_transitions.dart';

void main() {
  group('computeParallaxMetrics - 纯函数数值', () {
    test('起始态 primaryT=0 secondaryT=0', () {
      final m = computeParallaxMetrics(primaryT: 0.0, secondaryT: 0.0);
      expect(m.primaryOffsetX, 1.0);
      expect(m.primaryShadowAlpha, 0.0);
      expect(m.secondaryOffsetX, 0.0);
      expect(m.secondaryScale, 1.0);
      expect(m.secondaryRadius, 0.0);
      expect(m.secondaryScrimAlpha, 0.0);
    });

    test('静止态 primaryT=1 secondaryT=0（零阴影、零视差）', () {
      final m = computeParallaxMetrics(primaryT: 1.0, secondaryT: 0.0);
      expect(m.primaryOffsetX, 0.0);
      expect(m.primaryShadowAlpha, 0.0);
      expect(m.secondaryOffsetX, 0.0);
      expect(m.secondaryScale, 1.0);
      expect(m.secondaryRadius, 0.0);
      expect(m.secondaryScrimAlpha, 0.0);
    });

    test('过渡中 primaryT=0.5 secondaryT=1.0 的各项精确值', () {
      final m = computeParallaxMetrics(primaryT: 0.5, secondaryT: 1.0);
      expect(m.primaryOffsetX, closeTo(0.5, 1e-9));
      expect(m.primaryShadowAlpha, greaterThan(0.0));
      expect(m.primaryShadowAlpha, closeTo(0.08, 1e-9));
      expect(m.secondaryOffsetX, closeTo(-0.24, 1e-9));
      expect(m.secondaryScale, closeTo(0.95, 1e-9));
      expect(m.secondaryRadius, closeTo(20.0, 1e-9));
      expect(m.secondaryScrimAlpha, closeTo(0.18, 1e-9));
    });

    test('过渡中阴影峰值不超过 0.16', () {
      final m = computeParallaxMetrics(primaryT: 0.999, secondaryT: 0.0);
      expect(m.primaryShadowAlpha, lessThanOrEqualTo(0.16));
    });

    test('越界值 clamp 到 [0, 1]', () {
      final low = computeParallaxMetrics(primaryT: -0.5, secondaryT: -0.5);
      expect(low.primaryOffsetX, 1.0);
      expect(low.primaryShadowAlpha, 0.0);
      expect(low.secondaryOffsetX, 0.0);
      expect(low.secondaryScale, 1.0);

      final high = computeParallaxMetrics(primaryT: 1.5, secondaryT: 1.5);
      expect(high.primaryOffsetX, 0.0);
      expect(high.primaryShadowAlpha, 0.0);
      expect(high.secondaryOffsetX, -0.24);
      expect(high.secondaryScale, 0.95);
      expect(high.secondaryRadius, 20.0);
      expect(high.secondaryScrimAlpha, 0.18);
    });
  });

  group('ParallaxDepthPageTransitionsBuilder - 路由转场冒烟', () {
    testWidgets('push/pop 过程中与静止态均无异常', (tester) async {
      final navigatorKey = GlobalKey<NavigatorState>();
      final builder = ParallaxDepthPageTransitionsBuilder();
      final theme = ThemeData(
        pageTransitionsTheme: PageTransitionsTheme(
          builders: {
            TargetPlatform.android: builder,
            TargetPlatform.fuchsia: builder,
            TargetPlatform.linux: builder,
            TargetPlatform.windows: builder,
          },
        ),
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          navigatorKey: navigatorKey,
          home: Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () => navigatorKey.currentState!.push(
                  MaterialPageRoute(builder: (_) => const _SecondPage()),
                ),
                child: const Text('打开'),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('打开'));
      // 先给一帧让路由挂载，再 pump 一小段时间观察过渡中间帧。
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));
      expect(find.byType(_SecondPage), findsOneWidget);
      expect(find.byType(ClipRRect), findsNothing);

      // 过渡完成：静止态。
      await tester.pumpAndSettle();
      expect(find.text('二级页'), findsOneWidget);
      expect(find.byType(ClipRRect), findsNothing);

      // 返回并等待完成。
      navigatorKey.currentState!.pop();
      await tester.pumpAndSettle();
      expect(find.text('打开'), findsOneWidget);
      expect(find.byType(_SecondPage), findsNothing);
    });
  });
}

class _SecondPage extends StatelessWidget {
  const _SecondPage();

  @override
  Widget build(BuildContext context) {
    return const Scaffold(body: Center(child: Text('二级页')));
  }
}
