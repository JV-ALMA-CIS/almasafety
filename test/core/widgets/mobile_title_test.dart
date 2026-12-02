import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jva_safety/core/widgets/mobile_title.dart';

void main() {
  void setWidth(WidgetTester tester, double width) {
    tester.view.physicalSize = Size(width, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  Finder barTitle(String text) =>
      find.descendant(of: find.byType(AppBar), matching: find.text(text));

  for (final (width, shown) in [
    (320.0, true),
    (599.0, true),
    (600.0, false),
    (1440.0, false),
  ]) {
    testWidgets('at ${width.toInt()}px the title is '
        '${shown ? 'shown' : 'left to the banner'}', (tester) async {
      setWidth(tester, width);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            appBar: AppBar(title: const MobileTitle('Hazard Details')),
          ),
        ),
      );
      expect(barTitle('Hazard Details'), shown ? findsOneWidget : findsNothing);
    });
  }
}
