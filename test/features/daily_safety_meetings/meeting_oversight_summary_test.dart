import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jva_safety/features/daily_safety_meetings/data/meeting_review_service.dart';
import 'package:jva_safety/features/daily_safety_meetings/presentation/meeting_oversight_panel.dart';

import '../../helpers/test_locale.dart';

class _Service extends MeetingReviewService {
  String summary = 'SYNTHETIC roof work, harnesses checked';
  final List<String> calls = [];

  @override
  Future<List<OversightRow>> oversight(String org, {int days = 7}) async => [
    OversightRow(
      siteId: 'site-1',
      siteName: 'Rosslyn',
      date: '2026-12-16',
      foremanUid: 'f',
      foremanName: 'SYNTHETIC Foreman',
      meetingId: 'm-1',
      activityNames: const ['Roof'],
      state: 'submitted',
      submissionCount: 1,
      summary: summary,
    ),
  ];

  @override
  Future<void> setSummary(String org, String meetingId, String value) async {
    calls.add('$meetingId: $value');
    summary = value;
  }
}

void main() {
  Future<_Service> open(WidgetTester tester, {required bool officer}) async {
    final service = _Service();
    tester.view.physicalSize = const Size(390, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        locale: TestLocale.locale,
        supportedLocales: TestLocale.supported,
        localizationsDelegates: TestLocale.delegates,
        builder: TestLocale.builder,
        home: Scaffold(
          body: SingleChildScrollView(
            child: MeetingOversightPanel(
              organizationId: 'alpha',
              canReview: !officer,
              canPublish: officer,
              service: service,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return service;
  }

  testWidgets('the Safety Officer reads and edits a sent summary', (
    tester,
  ) async {
    final service = await open(tester, officer: true);
    expect(find.text(service.summary), findsOneWidget);
    await tester.tap(find.text('Edit summary'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'SYNTHETIC corrected');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(service.calls, ['m-1: SYNTHETIC corrected']);
    expect(find.text('SYNTHETIC corrected'), findsOneWidget);
    expect(find.text('Publish'), findsOneWidget);
  });

  testWidgets('the Site Manager cannot edit it', (tester) async {
    await open(tester, officer: false);
    expect(find.text('Edit summary'), findsNothing);
  });
}
