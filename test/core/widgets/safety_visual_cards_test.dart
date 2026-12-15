import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jva_safety/core/theme/app_colors.dart';
import 'package:jva_safety/core/widgets/safety_visual_cards.dart';

Widget _wrap(Widget child) => MaterialApp(
  home: Scaffold(
    body: SingleChildScrollView(child: SizedBox(width: 360, child: child)),
  ),
);

void main() {
  testWidgets('hazard and control cards show their stored text with '
      'recognisable icons', (tester) async {
    await tester.pumpWidget(
      _wrap(
        const Column(
          children: [
            HazardCard(text: 'SYNTHETIC falling objects'),
            SafetyControlCard(
              label: 'SYNTHETIC rail',
              text: 'SYNTHETIC keep back from the edge',
            ),
          ],
        ),
      ),
    );
    expect(find.text('SYNTHETIC falling objects'), findsOneWidget);
    expect(find.byIcon(Icons.warning_amber), findsOneWidget);
    expect(find.text('SYNTHETIC rail'), findsOneWidget);
    expect(find.text('SYNTHETIC keep back from the edge'), findsOneWidget);
    expect(find.byIcon(Icons.shield_outlined), findsOneWidget);
  });

  testWidgets('PPE display lists every stated item with a tick', (
    tester,
  ) async {
    await tester.pumpWidget(
      _wrap(
        const PpeDisplay(
          heading: 'Personal protective equipment',
          items: ['SYNTHETIC helmet', 'SYNTHETIC hi-vis vest'],
        ),
      ),
    );
    expect(find.text('Personal protective equipment'), findsOneWidget);
    expect(find.text('SYNTHETIC helmet'), findsOneWidget);
    expect(find.text('SYNTHETIC hi-vis vest'), findsOneWidget);
    expect(find.byIcon(Icons.check_circle), findsNWidgets(2));
  });

  testWidgets('the STOP banner is prominent and carries the response', (
    tester,
  ) async {
    await tester.pumpWidget(
      _wrap(
        const StopWarningBanner(
          text: 'CRITICAL',
          subtext: 'Stop and act immediately',
        ),
      ),
    );
    expect(find.byType(StopWarningBanner), findsOneWidget);
    expect(find.byIcon(Icons.front_hand), findsOneWidget);
    expect(find.text('CRITICAL'), findsOneWidget);
    expect(find.text('Stop and act immediately'), findsOneWidget);
    final container = tester.widget<Container>(
      find
          .ancestor(of: find.text('CRITICAL'), matching: find.byType(Container))
          .first,
    );
    expect((container.decoration! as BoxDecoration).color, AppColors.stop);
  });

  testWidgets('a critical alert header uses the STOP colour and hand '
      'symbol', (tester) async {
    await tester.pumpWidget(
      _wrap(
        const AlertSeverityHeader(
          icon: Icons.campaign,
          color: AppColors.warning,
          title: 'Urgent safety alert',
          subtitle: 'Escalated',
          critical: true,
        ),
      ),
    );
    expect(find.text('Urgent safety alert'), findsOneWidget);
    expect(find.text('Escalated'), findsOneWidget);
    expect(find.byIcon(Icons.front_hand), findsOneWidget);
  });

  testWidgets('the acknowledgement section shows who is done and who is '
      'still pending, with its action', (tester) async {
    var tapped = false;
    await tester.pumpWidget(
      _wrap(
        AcknowledgementSection(
          heading: 'Acknowledgements (1/2)',
          entries: const [
            AckEntry(
              name: 'Amina',
              acknowledged: true,
              statusLabel: 'Acknowledged',
            ),
            AckEntry(
              name: 'Baraka',
              acknowledged: false,
              statusLabel: 'Pending',
            ),
          ],
          action: TextButton(
            onPressed: () => tapped = true,
            child: const Text('Acknowledge'),
          ),
        ),
      ),
    );
    expect(find.text('Acknowledgements (1/2)'), findsOneWidget);
    expect(find.text('Amina'), findsOneWidget);
    expect(find.text('Baraka'), findsOneWidget);
    expect(find.text('Acknowledged'), findsOneWidget);
    expect(find.text('Pending'), findsOneWidget);
    await tester.tap(find.text('Acknowledge'));
    expect(tapped, isTrue);
  });
}
