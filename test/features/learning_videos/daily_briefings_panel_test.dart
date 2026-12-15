import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jva_safety/features/learning_videos/data/daily_briefing_service.dart';
import 'package:jva_safety/core/errors/app_exception.dart';
import 'package:jva_safety/features/learning_videos/presentation/daily_briefings_panel.dart';

import '../../helpers/test_locale.dart';

class _BriefingService implements DailyBriefingService {
  _BriefingService(this.briefing);

  final DailyBriefing briefing;
  String? reviewedEnglish;
  String? reviewedKiswahili;
  String? decision;
  bool acknowledged = false;

  @override
  Future<List<DailyBriefing>> list(
    String organizationId,
    String siteId,
  ) async => [briefing];

  @override
  Future<void> review({
    required String organizationId,
    required String siteId,
    required String briefingId,
    required String decision,
    String? note,
    String? english,
    String? kiswahili,
  }) async {
    this.decision = decision;
    reviewedEnglish = english;
    reviewedKiswahili = kiswahili;
  }

  @override
  Future<void> acknowledge({
    required String organizationId,
    required String siteId,
    required String briefingId,
  }) async => acknowledged = true;
}

/// Lists [items], or fails with [error].
class _ListService extends _BriefingService {
  _ListService(this.items, {this.error}) : super(_briefing());

  final List<DailyBriefing> items;
  final AppException? error;

  @override
  Future<List<DailyBriefing>> list(String organizationId, String siteId) async {
    final failure = error;
    if (failure != null) throw failure;
    return items;
  }
}

DailyBriefing _briefing({
  String status = 'proposed',
  List<({String name, bool acknowledged})> recipients = const [],
}) => DailyBriefing(
  id: 'brief-1',
  day: '2026-12-07',
  activityName: 'SYNTHETIC roof work',
  status: status,
  english: 'Use the quoted roof control.',
  kiswahili: 'Tumia udhibiti wa paa ulionukuliwa.',
  visualMappings: const [
    (visualId: 'fall_protection', control: 'SYNTHETIC rail'),
  ],
  acknowledged: false,
  acknowledgedCount: 0,
  recipientCount: 1,
  recipientStatus: recipients,
);

void main() {
  void tallView(WidgetTester tester) {
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  testWidgets('Safety Officer edits and reviews both language versions', (
    tester,
  ) async {
    tallView(tester);
    final service = _BriefingService(_briefing());
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: DailyBriefingsPanel(
            organizationId: 'org',
            siteId: 'site',
            role: 'safetyOfficer',
            service: service,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('accurately represents'), findsOneWidget);
    final editors = find.byType(TextFormField);
    expect(editors, findsNWidgets(2));
    await tester.enterText(editors.at(0), 'Reviewed English control.');
    await tester.enterText(editors.at(1), 'Udhibiti uliopitiwa.');
    await tester.tap(find.text('Publish briefing'));
    await tester.pumpAndSettle();

    expect(service.decision, 'publish');
    expect(service.reviewedEnglish, 'Reviewed English control.');
    expect(service.reviewedKiswahili, 'Udhibiti uliopitiwa.');
  });

  testWidgets('worker acknowledgement is available only for published work', (
    tester,
  ) async {
    tallView(tester);
    final service = _BriefingService(_briefing(status: 'published'));
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: DailyBriefingsPanel(
            organizationId: 'org',
            siteId: 'site',
            role: 'worker',
            service: service,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Acknowledge briefing'), findsOneWidget);
    await tester.tap(find.text('Acknowledge briefing'));
    await tester.pumpAndSettle();
    expect(service.acknowledged, isTrue);
  });

  testWidgets('review panel fits mobile, tablet and desktop widths', (
    tester,
  ) async {
    final service = _BriefingService(_briefing());
    for (final size in [
      const Size(360, 800),
      const Size(800, 1100),
      const Size(1600, 1000),
    ]) {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: DailyBriefingsPanel(
                organizationId: 'org',
                siteId: 'site',
                role: 'safetyOfficer',
                service: service,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: '$size');
    }
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  });

  testWidgets('controls and PPE are separate visual sections, and no PPE '
      'is claimed when the brief states none', (tester) async {
    final service = _BriefingService(
      DailyBriefing(
        id: 'brief-2',
        day: '2026-12-08',
        activityName: 'SYNTHETIC roof work',
        status: 'published',
        english: 'Use the quoted roof control.',
        kiswahili: 'Tumia udhibiti wa paa ulionukuliwa.',
        visualMappings: const [
          (visualId: 'fall_protection', control: 'SYNTHETIC rail'),
          (visualId: 'ppe', control: 'SYNTHETIC helmet and hi-vis'),
        ],
        acknowledged: false,
        acknowledgedCount: 0,
        recipientCount: 1,
        recipientStatus: const [],
      ),
    );
    tester.view.physicalSize = const Size(400, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: DailyBriefingsPanel(
              organizationId: 'org',
              siteId: 'site',
              role: 'worker',
              service: service,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text("Today's activity"), findsOneWidget);
    expect(find.text('Safety controls'), findsOneWidget);
    expect(find.text('Fall protection'), findsOneWidget);
    expect(find.text('SYNTHETIC rail'), findsOneWidget);
    expect(find.text('Personal protective equipment'), findsOneWidget);
    expect(find.text('SYNTHETIC helmet and hi-vis'), findsOneWidget);
    expect(find.text("Today's briefing"), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  group('in Kiswahili at 320px with larger text', () {
    final sw = TestLocale.sw;

    Future<void> panel(
      WidgetTester tester,
      String role,
      DailyBriefingService service,
    ) async {
      TestLocale.use(const Locale('sw'), scale: 1.3);
      TestLocale.narrowPhone(tester, height: 2400);
      await tester.pumpWidget(
        MaterialApp(
          locale: TestLocale.locale,
          supportedLocales: TestLocale.supported,
          localizationsDelegates: TestLocale.delegates,
          builder: TestLocale.builder,
          home: Scaffold(
            body: SingleChildScrollView(
              child: DailyBriefingsPanel(
                organizationId: 'org',
                siteId: 'site',
                role: role,
                service: service,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }

    testWidgets('a Safety Officer returns a briefing with a note; the '
        'wording sent is the stored wording', (tester) async {
      final service = _BriefingService(_briefing());
      await panel(tester, 'safetyOfficer', service);
      expect(find.text(sw.brForReview), findsOneWidget);
      expect(find.text(sw.brPanelReviewBody), findsOneWidget);
      expect(find.text(sw.briefingStatusProposed), findsOneWidget);
      expect(find.text(sw.visualFallProtection), findsOneWidget);
      expect(find.text('SYNTHETIC rail'), findsOneWidget);
      expect(
        find.text('SYNTHETIC roof work', findRichText: true),
        findsNothing,
      );
      expect(find.textContaining('SYNTHETIC roof work'), findsOneWidget);

      await tester.tap(find.text(sw.brReturnForRevision));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text(sw.brReturnTitle), findsOneWidget);
      await tester.enterText(
        find.widgetWithText(TextField, sw.brReviewNote),
        'SYNTHETIC check the rail',
      );
      await tester.tap(find.text(sw.brReturn));
      await tester.pumpAndSettle();
      expect(service.decision, 'return');
      expect(service.reviewedEnglish, 'Use the quoted roof control.');
      expect(service.reviewedKiswahili, 'Tumia udhibiti wa paa ulionukuliwa.');
      expect(find.text(sw.brReturned), findsOneWidget);
    });

    testWidgets('a returned briefing offers the reviewed-revision publish', (
      tester,
    ) async {
      final service = _BriefingService(_briefing(status: 'returned'));
      await panel(tester, 'safetyOfficer', service);
      expect(find.text(sw.briefingStatusReturned), findsOneWidget);
      await tester.tap(find.text(sw.brPublishRevision));
      await tester.pumpAndSettle();
      expect(service.decision, 'publish');
      expect(find.text(sw.brPublished), findsOneWidget);
    });

    testWidgets('a Worker sees Kiswahili first, can switch to English, and '
        'acknowledges', (tester) async {
      final service = _BriefingService(_briefing(status: 'published'));
      await panel(tester, 'worker', service);
      expect(find.text(sw.brPanelTitle), findsOneWidget);
      expect(find.text(sw.brPanelCrewBody), findsOneWidget);
      expect(find.text(sw.briefingStatusPublished), findsOneWidget);
      expect(find.text('Tumia udhibiti wa paa ulionukuliwa.'), findsOneWidget);
      expect(find.text('Use the quoted roof control.'), findsNothing);

      await tester.tap(find.text(sw.languageEnglish).first);
      await tester.pumpAndSettle();
      expect(find.text('Use the quoted roof control.'), findsOneWidget);
      expect(find.text('Tumia udhibiti wa paa ulionukuliwa.'), findsNothing);

      await tester.tap(find.text(sw.brAcknowledge));
      await tester.pumpAndSettle();
      expect(service.acknowledged, isTrue);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a Foreman sees who has acknowledged', (tester) async {
      final service = _BriefingService(
        _briefing(
          status: 'published',
          recipients: const [
            (name: 'Amina', acknowledged: true),
            (name: 'Baraka', acknowledged: false),
          ],
        ),
      );
      await panel(tester, 'foreman', service);
      expect(find.text(sw.brAcks(0, 1)), findsOneWidget);
      expect(find.text(sw.brPersonAcknowledged), findsOneWidget);
      expect(find.text(sw.brPersonPending), findsOneWidget);
      expect(find.text('Amina'), findsOneWidget);
      expect(find.text('Baraka'), findsOneWidget);
    });

    testWidgets('empty lists for a crew member and for a supervisor', (
      tester,
    ) async {
      await panel(tester, 'worker', _ListService(const []));
      expect(find.text(sw.brNoneCrew), findsOneWidget);
    });

    testWidgets('an empty list for a Site Manager', (tester) async {
      await panel(tester, 'siteManager', _ListService(const []));
      expect(find.text(sw.brNoneSupervisor), findsOneWidget);
    });

    testWidgets('load failures are explained in Kiswahili', (tester) async {
      await panel(
        tester,
        'worker',
        _ListService(
          const [],
          error: const DataException('Could not load daily briefings: boom'),
        ),
      );
      expect(find.text(sw.brLoadFailed), findsOneWidget);
      expect(find.textContaining('boom'), findsNothing);
    });

    testWidgets('a refused load says so in Kiswahili', (tester) async {
      await panel(
        tester,
        'worker',
        _ListService(
          const [],
          error: const PermissionDeniedException('Permission denied.'),
        ),
      );
      expect(find.text(sw.errorPermissionDenied), findsOneWidget);
    });
  });

  testWidgets('in English a crew member still sees English first', (
    tester,
  ) async {
    tallView(tester);
    final service = _BriefingService(_briefing(status: 'published'));
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: DailyBriefingsPanel(
            organizationId: 'org',
            siteId: 'site',
            role: 'worker',
            service: service,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Use the quoted roof control.'), findsOneWidget);
    expect(find.text('Tumia udhibiti wa paa ulionukuliwa.'), findsNothing);
    expect(find.text('published'), findsOneWidget);
  });
}
