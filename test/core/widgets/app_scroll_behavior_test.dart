import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jva_safety/core/widgets/app_scroll_behavior.dart';

void main() {
  testWidgets('mouse dragging scrolls long lists', (tester) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        scrollBehavior: const AppScrollBehavior(),
        home: Scaffold(
          body: ListView(
            controller: controller,
            children: List.generate(
              12,
              (index) => SizedBox(height: 100, child: Text('Row $index')),
            ),
          ),
        ),
      ),
    );

    final gesture = await tester.startGesture(
      const Offset(100, 300),
      kind: PointerDeviceKind.mouse,
    );
    await gesture.moveBy(const Offset(0, -200));
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();

    expect(controller.offset, greaterThan(0));
  });

  testWidgets('mouse wheel scrolls long lists', (tester) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        scrollBehavior: const AppScrollBehavior(),
        home: Scaffold(
          body: ListView(
            controller: controller,
            children: List.generate(
              12,
              (index) => SizedBox(height: 100, child: Text('Row $index')),
            ),
          ),
        ),
      ),
    );

    await tester.sendEventToBinding(
      const PointerScrollEvent(
        position: Offset(100, 300),
        scrollDelta: Offset(0, 180),
        kind: PointerDeviceKind.mouse,
      ),
    );
    await tester.pump();

    expect(controller.offset, greaterThan(0));
  });
}
