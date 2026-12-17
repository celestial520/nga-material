import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nga_material/core/scroll_behavior.dart';
import 'package:nga_material/core/scroll_visibility_controller.dart';

void main() {
  group('AppBouncingScrollBehavior', () {
    testWidgets('uses BouncingScrollPhysics and removes overscroll indicator', (
      tester,
    ) async {
      late ScrollPhysics physics;
      late Widget indicatorResult;
      const marker = SizedBox(key: ValueKey('child'));

      await tester.pumpWidget(
        MaterialApp(
          scrollBehavior: const AppBouncingScrollBehavior(),
          home: Builder(
            builder: (context) {
              final behavior = ScrollConfiguration.of(context);
              physics = behavior.getScrollPhysics(context);
              indicatorResult = behavior.buildOverscrollIndicator(
                context,
                marker,
                ScrollableDetails.vertical(),
              );
              return const SizedBox.shrink();
            },
          ),
        ),
      );

      expect(physics, isA<BouncingScrollPhysics>());
      expect(identical(indicatorResult, marker), isTrue);
    });
  });

  group('ScrollVisibilityController', () {
    testWidgets(
      'hides on scroll down, shows on scroll up, and reveals controls after 1.5s idle',
      (tester) async {
        final ctrl = ScrollVisibilityController(
          idleRevealDelay: const Duration(milliseconds: 1500),
        );
        addTearDown(ctrl.dispose);

        final scrollCtrl = ScrollController();
        addTearDown(scrollCtrl.dispose);

        await tester.pumpWidget(
          MaterialApp(
            scrollBehavior: const AppBouncingScrollBehavior(),
            home: Scaffold(
              body: NotificationListener<ScrollNotification>(
                onNotification: ctrl.handleNotification,
                child: ListView.builder(
                  controller: scrollCtrl,
                  itemCount: 40,
                  itemExtent: 80,
                  itemBuilder: (_, i) => Text('Item $i'),
                ),
              ),
            ),
          ),
        );

        expect(ctrl.controlsVisible.value, isTrue);
        expect(ctrl.appBarVisible.value, isTrue);

        // 向下滚动超过阈值 -> 顶部标题栏和底部控件都隐藏
        await tester.drag(find.byType(ListView), const Offset(0, -300));
        await tester.pump();
        expect(ctrl.controlsVisible.value, isFalse);
        expect(ctrl.appBarVisible.value, isFalse);

        // 等待动画结束但未满 1.5s，控件仍保持隐藏
        await tester.pump(const Duration(milliseconds: 800));
        expect(ctrl.controlsVisible.value, isFalse);

        // 停顿满 1.5s -> 底部控件自动弹回，顶部标题栏保持收起不遮挡正文
        await tester.pump(const Duration(milliseconds: 1000));
        expect(ctrl.controlsVisible.value, isTrue);
        expect(ctrl.appBarVisible.value, isFalse);

        // 再次下滑隐藏，然后轻轻上滑 -> 全部立刻恢复
        await tester.drag(find.byType(ListView), const Offset(0, -250));
        await tester.pump();
        expect(ctrl.controlsVisible.value, isFalse);
        expect(ctrl.appBarVisible.value, isFalse);

        await tester.drag(find.byType(ListView), const Offset(0, 120));
        await tester.pump();
        expect(ctrl.controlsVisible.value, isTrue);
        expect(ctrl.appBarVisible.value, isTrue);
      },
    );

    testWidgets('ignores horizontal scroll notifications', (tester) async {
      final ctrl = ScrollVisibilityController();
      addTearDown(ctrl.dispose);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: NotificationListener<ScrollNotification>(
              onNotification: ctrl.handleNotification,
              child: ListView.builder(
                scrollDirection: Axis.horizontal,
                itemCount: 30,
                itemExtent: 100,
                itemBuilder: (_, i) => Text('Chip $i'),
              ),
            ),
          ),
        ),
      );

      await tester.drag(find.byType(ListView), const Offset(-240, 0));
      await tester.pump();
      expect(ctrl.controlsVisible.value, isTrue);
      expect(ctrl.appBarVisible.value, isTrue);
    });
  });
}
