import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jva_safety/core/widgets/safety_text.dart';

void main() {
  test('headings, points and plain lines are told apart', () {
    expect(safetyLines('Wear:\n• Helmet\n\nStop if unsafe.'), [
      (kind: SafetyLineKind.heading, text: 'Wear'),
      (kind: SafetyLineKind.point, text: 'Helmet'),
      (kind: SafetyLineKind.plain, text: 'Stop if unsafe.'),
    ]);
  });

  test('one long paragraph becomes a point per sentence, words unchanged', () {
    const text =
        'Complete the induction. Keep walkways clear. '
        'Inspect tools, e.g. grinders, before use.';
    final lines = safetyLines(text);
    expect(lines.map((l) => l.kind).toSet(), {SafetyLineKind.point});
    expect(lines.map((l) => l.text).join(' '), text);
    expect(lines, hasLength(3));
  });

  test('a short message stays one line', () {
    expect(safetyLines('Storm coming. Get down.'), hasLength(1));
  });

  testWidgets('only the first lines are shown when limited', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SafetyText('Wear:\n• Helmet\n• Boots', maxLines: 2),
        ),
      ),
    );
    expect(find.text('Helmet'), findsOneWidget);
    expect(find.text('Boots'), findsNothing);
  });
}
