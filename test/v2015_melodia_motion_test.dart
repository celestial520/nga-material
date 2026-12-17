import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nga_material/core/ui_motion.dart';

void main() {
  testWidgets('PressScale scales down on press and restores on release/move', (
    tester,
  ) async {
    var tapped = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: PressScale(
              style: AppPress.card,
              child: InkWell(
                onTap: () => tapped = true,
                child: const SizedBox(
                  width: 120,
                  height: 60,
                  child: Center(child: Text('按压卡片')),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    final transformFinder = find.descendant(
      of: find.byType(PressScale),
      matching: find.byType(Transform),
    );
    double currentScale() =>
        tester.widget<Transform>(transformFinder).transform.storage[0];

    expect(currentScale(), closeTo(1.0, 0.001));

    final center = tester.getCenter(find.text('按压卡片'));
    final gesture = await tester.startGesture(center);
    await tester.pump();
    await tester.pump(AppMotion.pressDownDuration);

    // 按下期间缩放比例贴近 AppPress.card (0.96)
    expect(currentScale(), closeTo(AppPress.card.scale, 0.01));

    // 抬起后恢复到 1.0 且不拦截 InkWell 的点击回调
    await gesture.up();
    await tester.pumpAndSettle();
    expect(tapped, isTrue);
    expect(currentScale(), closeTo(1.0, 0.001));

    // 按下后拖动超过 8px 自动取消按压态并恢复 1.0
    final drag = await tester.startGesture(center);
    await tester.pump();
    await tester.pump(AppMotion.pressDownDuration);
    expect(currentScale(), closeTo(AppPress.card.scale, 0.01));
    await drag.moveBy(const Offset(0, 24));
    await tester.pumpAndSettle();
    expect(currentScale(), closeTo(1.0, 0.001));
    await drag.up();
  });

  testWidgets('DeferredFrameMount defers heavy child until configured frames', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: DeferredFrameMount(
          frames: 2,
          placeholder: Text('占位'),
          child: Text('重型内容'),
        ),
      ),
    );

    expect(find.text('占位'), findsOneWidget);
    expect(find.text('重型内容'), findsNothing);

    await tester.pump();
    expect(find.text('占位'), findsOneWidget);
    expect(find.text('重型内容'), findsNothing);

    await tester.pump();
    await tester.pump();
    expect(find.text('重型内容'), findsOneWidget);
  });
}
