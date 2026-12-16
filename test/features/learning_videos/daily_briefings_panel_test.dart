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

  /// What the language check finds until the Safety Officer accepts it.
  List<String> issues = const [];
  final List<bool> issueConfirmations = [];

  @override
  Future<List<DailyBriefing>> list(
    String organizationId,
    String siteId,
  ) async => [briefing];

  @override
  Future<({List<String> issues, int days})> review({
    required String organizationId,
    required String siteId,
    required String briefingId,
    required String decision,
    String? note,
    String? english,
    String? kiswahili,
    bool confirmLanguageIssues = false,
  }) async {
    this.decision = decision;
    reviewedEnglish = english;
    reviewedKiswahili = kiswahili;
    issueConfirmations.add(confirmLanguageIssues);
    final found = confirmLanguageIssues ? const <String>[] : issues;
    return (issues: found, days: found.isEmpty ? 3 : 0);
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
  String? languageCheck,
  List<String> languageIssues = const [],
}) => DailyBriefing(
  id: 'brief-1',
  day: '2099-12-07',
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
  languageCheck: languageCheck,
  languageIssues: languageIssues,
);

/// Taps through the briefing cards to the last one.
Future<void> _toLastCard(WidgetTester tester, String lastLabel) async {
  final next = find.byKey(const ValueKey('briefing-next'));
  for (var i = 0; i < 12; i++) {
    if (find.text(lastLabel).evaluate().isNotEmpty) return;
    await tester.tap(next);
    await tester.pumpAndSettle();
  }
}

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

    expect(find.textContaining('check the words match in both languages'), findsOneWidget);
    final editors = find.byType(TextFormField);
    expect(editors, findsNWidgets(2));
    await tester.enterText(editors.at(0), 'Reviewed English control.');
    await tester.enterText(editors.at(1), 'Udhibiti uliopitiwa.');
    await tester.tap(find.text('Publish briefing'));
    await tester.pumpAndSettle();

    expect(service.decision, 'publish');
    expect(find.textContaining('published for 3 days'), findsOneWidget);
    expect(service.reviewedEnglish, 'Reviewed English control.');
    expect(service.reviewedKiswahili, 'Udhibiti uliopitiwa.');
  });

  group('one-step publishing', () {
    Future<void> open(
      WidgetTester tester,
      String role,
      DailyBriefingService service,
    ) async {
      tallView(tester);
      await tester.pumpWidget(
        MaterialApp(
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
    }

    testWidgets('language issues are shown; going back publishes nothing', (
      tester,
    ) async {
      final service = _BriefingService(_briefing())
        ..issues = ['SYNTHETIC rail is missing'];
      await open(tester, 'safetyOfficer', service);
      await tester.tap(find.text('Publish briefing'));
      await tester.pumpAndSettle();
      expect(find.text('• SYNTHETIC rail is missing'), findsOneWidget);
      await tester.tap(find.text('Go back and edit'));
      await tester.pumpAndSettle();
      expect(service.issueConfirmations, [false]);
      expect(find.textContaining('published for 3 days'), findsNothing);

      await tester.tap(find.text('Publish briefing'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Publish as written'));
      await tester.pumpAndSettle();
      expect(service.issueConfirmations, [false, false, true]);
      expect(find.textContaining('published for 3 days'), findsOneWidget);
    });

    testWidgets('the Site Manager has nothing to approve: one step', (
      tester,
    ) async {
      await open(tester, 'siteManager', _BriefingService(_briefing()));
      expect(find.text('Publish briefing'), findsNothing);
      expect(find.text('Return for revision'), findsNothing);
      expect(find.byType(TextFormField), findsNothing);
    });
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
    const confirm = "I've read this. I'm ready to work safely";
    expect(find.text(confirm), findsNothing);
    await tester.tap(find.byKey(const ValueKey('start-briefing-brief-1')));
    await tester.pumpAndSettle();
    await _toLastCard(tester, confirm);
    expect(service.acknowledged, isFalse);
    await tester.tap(find.text(confirm));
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
        day: '2099-12-08',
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
    await tester.tap(find.text('Start briefing'));
    await tester.pumpAndSettle();
    final next = find.byKey(const ValueKey('briefing-next'));
    await tester.tap(next);
    await tester.pumpAndSettle();
    expect(find.text('SYNTHETIC rail'), findsOneWidget);
    expect(find.text('SYNTHETIC helmet and hi-vis'), findsNothing);
    await tester.tap(next);
    await tester.pumpAndSettle();
    expect(find.text('Wear this today'), findsOneWidget);
    expect(find.text('SYNTHETIC helmet and hi-vis'), findsOneWidget);
    await tester.tap(next);
    await tester.pumpAndSettle();
    expect(find.text('Use the quoted roof control.'), findsOneWidget);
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
      expect(find.textContaining(sw.briefingStatusProposed), findsOneWidget);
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

    testWidgets('a returned briefing offers the reviewed-revision approval', (
      tester,
    ) async {
      final service = _BriefingService(_briefing(status: 'returned'));
      await panel(tester, 'safetyOfficer', service);
      expect(find.textContaining(sw.briefingStatusReturned), findsOneWidget);
      await tester.tap(find.text(sw.brApproveRevision));
      await tester.pumpAndSettle();
      expect(service.decision, 'publish');
      expect(find.text(sw.brPublishedDays(3)), findsOneWidget);
    });

    testWidgets('a Worker sees Kiswahili first, can switch to English, and '
        'acknowledges', (tester) async {
      final service = _BriefingService(_briefing(status: 'published'));
      await panel(tester, 'worker', service);
      expect(find.text(sw.brPanelTitle), findsOneWidget);
      expect(find.text(sw.brPanelCrewBody), findsOneWidget);

      await tester.tap(find.text(sw.brStart));
      await tester.pumpAndSettle();
      await _toLastCard(tester, sw.brInFull);
      expect(tester.takeException(), isNull);
      expect(find.text('Tumia udhibiti wa paa ulionukuliwa.'), findsOneWidget);
      expect(find.text('Use the quoted roof control.'), findsNothing);

      await tester.tap(find.text(sw.languageEnglish).first);
      await tester.pumpAndSettle();
      expect(find.text('Use the quoted roof control.'), findsOneWidget);
      expect(find.text('Tumia udhibiti wa paa ulionukuliwa.'), findsNothing);

      await _toLastCard(tester, sw.brAcknowledge);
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
    await tester.tap(find.text('Start briefing'));
    await tester.pumpAndSettle();
    await _toLastCard(tester, 'The briefing in full');
    expect(find.text('Use the quoted roof control.'), findsOneWidget);
    expect(find.text('Tumia udhibiti wa paa ulionukuliwa.'), findsNothing);
  });

  testWidgets('cards show each hazard with its controls and pictures; a '
      'supervisor can look but not confirm', (tester) async {
    tallView(tester);
    final service = _BriefingService(
      DailyBriefing(
        id: 'brief-3',
        day: '2099-12-08',
        activityName: 'SYNTHETIC painting',
        status: 'published',
        english: 'SYNTHETIC English.',
        kiswahili: 'SYNTHETIC Kiswahili.',
        visualMappings: const [],
        hazards: const [
          (
            hazard: 'Paint fumes in closed rooms',
            controls: ['Open the windows'],
          ),
          (
            hazard: 'Slips on wet paint',
            controls: ['Clean spills at once'],
          ),
        ],
        ppe: const ['Gloves'],
        acknowledged: false,
        acknowledgedCount: 0,
        recipientCount: 1,
        recipientStatus: const [],
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: DailyBriefingsPanel(
            organizationId: 'org',
            siteId: 'site',
            role: 'siteManager',
            service: service,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Start briefing'), findsNothing);
    await tester.tap(find.text('See it as the crew does'));
    await tester.pumpAndSettle();
    final next = find.byKey(const ValueKey('briefing-next'));
    await tester.tap(next);
    await tester.pumpAndSettle();
    expect(find.text('Paint fumes in closed rooms'), findsOneWidget);
    expect(find.text('Open the windows'), findsOneWidget);
    expect(find.text('Clean spills at once'), findsNothing);
    await tester.tap(next);
    await tester.pumpAndSettle();
    expect(find.text('Clean spills at once'), findsOneWidget);
    await _toLastCard(tester, 'Done');
    expect(find.textContaining("I'm ready to work"), findsNothing);
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(service.acknowledged, isFalse);
  });
}
