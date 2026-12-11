import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import '../../helpers/test_locale.dart';
import 'package:jva_safety/features/learning_videos/presentation/learning_content_issues_panel.dart';
import 'package:jva_safety/features/work_schedule/data/safety_review_service.dart';
import 'package:jva_safety/features/work_schedule/domain/safety_review_models.dart';
import 'package:jva_safety/features/work_schedule/domain/schedule_models.dart';
import 'package:jva_safety/features/work_schedule/presentation/safety_review_screen.dart';

/// P1 weekly safety review screens. ALL MATERIAL IS SYNTHETIC. The fake
/// service stands in for `safety_review_callable.ts`; the screens hold no
/// rules, so these tests check what each role is OFFERED (the server
/// enforces it — see functions/test/safety_review_callable.test.js).

Map<String, Object?> _detail({
  bool canReview = false,
  bool canRespond = false,
  String status = 'pending',
  bool covering = true,
}) => {
  'scheduleId': 'site-1_2030-01-07',
  'entryId': 'e-1',
  'activityName': 'SYNTHETIC remove roof',
  'weekStart': '2030-01-07',
  'canReview': canReview,
  'canRespondOperational': canRespond,
  'onCurrentBaseline': true,
  'review': {'status': status, 'round': 0, 'confirmation': null},
  'coveringVideo': covering
      ? {
          'videoId': 'vid-1',
          'versionId': 'ver-1',
          'versionNumber': 1,
          'title': 'SYNTHETIC video',
          'languages': ['en', 'sw'],
        }
      : null,
  'findings': [
    {
      'findingId': 'f-op',
      'kind': 'operational',
      'category': 'planCoverage',
      'severity': 'blocking',
      'text': 'SYNTHETIC edge protection',
      'status': 'open',
      'responses': [],
    },
    {
      'findingId': 'f-content',
      'kind': 'learningContent',
      'category': 'videoOutdated',
      'severity': 'advisory',
      'text': 'SYNTHETIC old harness',
      'status': 'open',
      'responses': [],
    },
  ],
};

class _FakeService extends SafetyReviewService {
  _FakeService({this.detailData, this.issueData = const []});

  final Map<String, Object?>? detailData;
  final List<Map<String, Object?>> issueData;
  bool canRespondIssues = false;
  final calls = <String>[];

  @override
  Future<EntrySafetyReviewDetail> detail(
    String org,
    String scheduleId,
    String entryId,
  ) async => EntrySafetyReviewDetail.fromMap(detailData!);

  @override
  Future<void> recordReview({
    required String organizationId,
    required String scheduleId,
    required String entryId,
    String? videoId,
    String? versionId,
    List<String> languages = const [],
    String? reason,
    String? note,
  }) async {
    calls.add(
      videoId == null
          ? 'review:inPerson:$reason'
          : 'review:video:$versionId:${languages.join(',')}',
    );
  }

  @override
  Future<List<ReviewQueueItem>> queue(
    String org, {
    bool includeReviewed = false,
  }) async => [
    ReviewQueueItem.fromMap({
      'scheduleId': 's-1',
      'entryId': 'e-1',
      'siteName': 'SYNTHETIC site',
      'weekStart': '2030-01-07',
      'activityName': 'SYNTHETIC remove roof',
      'days': ['2030-01-07'],
      'reviewStatus': 'reviewed',
      'confirmationStaleReason': 'videoSuperseded',
      'openBlocking': 1,
      'openAdvisory': 0,
      'awaitingClosure': 1,
    }),
  ];

  @override
  Future<({List<LearningContentIssue> issues, bool canRespond})> contentIssues(
    String org,
  ) async => (
    issues: [for (final i in issueData) LearningContentIssue.fromMap(i)],
    canRespond: canRespondIssues,
  );
}

Future<void> _pump(
  WidgetTester tester,
  Widget child, {
  bool narrow = false,
}) async {
  if (narrow) {
    TestLocale.narrowPhone(tester, height: 4000);
  } else {
    tester.view.physicalSize = const Size(1200, 3000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
  }
  await tester.pumpWidget(
    MaterialApp(
      locale: TestLocale.locale,
      supportedLocales: TestLocale.supported,
      localizationsDelegates: TestLocale.delegates,
      builder: TestLocale.builder,
      home: Scaffold(body: child),
    ),
  );
  await tester.pumpAndSettle();
}

SafetyReviewScreen _screen(_FakeService service) => SafetyReviewScreen(
  organizationId: 'org',
  scheduleId: 'site-1_2030-01-07',
  entryId: 'e-1',
  service: service,
);

void main() {
  group('models', () {
    test('the week view summary is absent for crews', () {
      final crew = ScheduleEntry.fromMap({
        'entryId': 'e-1',
        'kind': 'normal',
        'clearance': {'executable': false, 'reasons': []},
      });
      expect(crew.safetyReview, isNull);
      final manager = ScheduleEntry.fromMap({
        'entryId': 'e-1',
        'kind': 'normal',
        'clearance': {'executable': false},
        'safetyReview': {
          'status': 'reopened',
          'openBlocking': 2,
          'confirmationStale': true,
        },
      });
      expect(manager.safetyReview!.status, 'reopened');
      expect(manager.safetyReview!.openBlocking, 2);
      expect(reviewStatusLabel('reopened'), contains('reopened'));
    });
  });

  group('Safety Officer', () {
    testWidgets('reviews, raises and closes — never responds', (tester) async {
      await _pump(
        tester,
        _screen(_FakeService(detailData: _detail(canReview: true))),
      );
      expect(find.text('Record review'), findsOneWidget);
      expect(find.text('Raise a finding'), findsOneWidget);
      expect(find.text('Close'), findsNWidgets(2));
      expect(find.text('Respond'), findsNothing);
      expect(
        find.textContaining('does not stop work in the field'),
        findsOneWidget,
      );
    });

    testWidgets('confirming the approved video needs its languages; the '
        'in-person route needs a reason', (tester) async {
      final service = _FakeService(detailData: _detail(canReview: true));
      await _pump(tester, _screen(service));
      await tester.tap(find.text('Record review'));
      await tester.pumpAndSettle();
      ElevatedButton record() => tester.widget<ElevatedButton>(
        find.widgetWithText(ElevatedButton, 'Record review').last,
      );
      expect(record().onPressed, isNull);
      await tester.tap(find.text('Approved video: SYNTHETIC video (v1)'));
      await tester.pumpAndSettle();
      expect(record().onPressed, isNull, reason: 'no language chosen');
      await tester.tap(find.text('Kiswahili'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.widgetWithText(ElevatedButton, 'Record review').last,
      );
      await tester.pumpAndSettle();
      expect(service.calls, ['review:video:ver-1:sw']);
    });

    testWidgets('without an approved video only the in-person route is '
        'offered', (tester) async {
      final service = _FakeService(
        detailData: _detail(canReview: true, covering: false),
      );
      await _pump(tester, _screen(service));
      await tester.tap(find.text('Record review'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Approved video:'), findsNothing);
      await tester.enterText(
        find.widgetWithText(TextField, 'Why the in-person route'),
        'SYNTHETIC: video in preparation',
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.widgetWithText(ElevatedButton, 'Record review').last,
      );
      await tester.pumpAndSettle();
      expect(service.calls, [
        'review:inPerson:SYNTHETIC: video in preparation',
      ]);
    });

    testWidgets('the queue shows stale confirmations and responded findings', (
      tester,
    ) async {
      await _pump(
        tester,
        SafetyReviewQueue(organizationId: 'org', service: _FakeService()),
      );
      expect(find.text('SYNTHETIC remove roof'), findsOneWidget);
      expect(
        find.text('Confirmed video changed — confirm again'),
        findsOneWidget,
      );
      expect(find.text('1 blocking'), findsOneWidget);
      expect(find.text('1 responded — close?'), findsOneWidget);
    });
  });

  group('Site Manager', () {
    testWidgets('responds to operational findings only; cannot review or '
        'close', (tester) async {
      await _pump(
        tester,
        _screen(_FakeService(detailData: _detail(canRespond: true))),
      );
      expect(find.text('Record review'), findsNothing);
      expect(find.text('Raise a finding'), findsNothing);
      expect(find.text('Close'), findsNothing);
      // One Respond: on the operational finding, not the content one.
      expect(find.text('Respond'), findsOneWidget);
      expect(find.text('Admin responds (content)'), findsOneWidget);
    });
  });

  group('Admin content issues', () {
    final issue = {
      'issueId': 'i-1',
      'activityName': 'SYNTHETIC remove roof',
      'category': 'videoOutdated',
      'severity': 'advisory',
      'text': 'SYNTHETIC old harness',
      'status': 'open',
      'videoTitle': 'SYNTHETIC video',
      'responses': [],
    };

    testWidgets('the Admin may respond; content only', (tester) async {
      final service = _FakeService(issueData: [issue])..canRespondIssues = true;
      await _pump(
        tester,
        LearningContentIssuesPanel(organizationId: 'org', service: service),
      );
      expect(find.text('SYNTHETIC remove roof'), findsOneWidget);
      expect(find.text('Video outdated'), findsOneWidget);
      expect(find.text('Respond'), findsOneWidget);
      expect(find.text('Open — a Safety Officer closes it'), findsOneWidget);
      expect(find.text('Close'), findsNothing);
    });

    testWidgets('a Safety Officer reads them without responding', (
      tester,
    ) async {
      await _pump(
        tester,
        LearningContentIssuesPanel(
          organizationId: 'org',
          service: _FakeService(issueData: [issue]),
        ),
      );
      expect(find.text('Respond'), findsNothing);
    });
  });

  group('P1 audit corrections', () {
    testWidgets('a historical entry is readable but not reviewable', (
      tester,
    ) async {
      final data = {
        ..._detail(canReview: false),
        'applies': false,
        'review': {
          'status': 'reviewed',
          'round': 1,
          'confirmation': {
            'route': 'inPersonBriefing',
            'reason': 'SYNTHETIC earlier review',
          },
        },
      };
      await _pump(tester, _screen(_FakeService(detailData: data)));
      expect(find.text(reviewNotApplicableLabel), findsOneWidget);
      expect(find.text('Record review'), findsNothing);
      expect(find.text('Raise a finding'), findsNothing);
      expect(find.textContaining('SYNTHETIC earlier review'), findsOneWidget);
    });

    testWidgets('the Admin sees the Safety Officer closing note', (
      tester,
    ) async {
      await _pump(
        tester,
        LearningContentIssuesPanel(
          organizationId: 'org',
          service: _FakeService(
            issueData: [
              {
                'issueId': 'i-1',
                'activityName': 'SYNTHETIC remove roof',
                'category': 'videoUnsuitable',
                'severity': 'blocking',
                'text': 'SYNTHETIC unsafe ladder use',
                'status': 'closed',
                'closeNote': 'SYNTHETIC replaced by v2',
                'responses': [],
              },
            ],
          ),
        ),
      );
      expect(
        find.text('Closed by the Safety Officer: SYNTHETIC replaced by v2'),
        findsOneWidget,
      );
      expect(find.text('Respond'), findsNothing);
    });

    test('finding request ids are unique and server-valid', () {
      final a = SafetyReviewService.newFindingRequestId();
      final b = SafetyReviewService.newFindingRequestId();
      expect(a, isNot(b));
      for (final id in [a, b]) {
        expect(RegExp(r'^[A-Za-z0-9_-]{8,64}$').hasMatch(id), isTrue);
      }
    });

    test('the week view summary carries applicability', () {
      final past = ScheduleEntry.fromMap({
        'entryId': 'e-1',
        'kind': 'normal',
        'clearance': {'executable': false},
        'safetyReview': {'status': 'pending', 'applies': false},
      });
      expect(past.safetyReview!.applies, isFalse);
    });
  });

  group('Kiswahili (Phase 3c)', () {
    testWidgets('the Safety Officer reviews in Kiswahili at 320px, large '
        'text; findings stay as written', (tester) async {
      TestLocale.use(const Locale('sw'), scale: 1.3);
      await _pump(
        tester,
        _screen(_FakeService(detailData: _detail(canReview: true))),
        narrow: true,
      );
      final sw = TestLocale.sw;
      expect(find.text(sw.srTitle), findsOneWidget);
      expect(find.text(sw.srRecordReview), findsOneWidget);
      expect(find.text(sw.srRaiseFinding), findsOneWidget);
      expect(find.text(sw.srClose), findsNWidgets(2));
      expect(find.text(sw.srRespond), findsNothing);
      expect(find.text('Record review'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the Site Manager responds in Kiswahili; cannot review', (
      tester,
    ) async {
      TestLocale.use(const Locale('sw'), scale: 1.3);
      await _pump(
        tester,
        _screen(_FakeService(detailData: _detail(canRespond: true))),
        narrow: true,
      );
      final sw = TestLocale.sw;
      expect(find.text(sw.srRespond), findsOneWidget);
      expect(find.text(sw.srAdminResponds), findsOneWidget);
      expect(find.text(sw.srRecordReview), findsNothing);
      expect(find.text(sw.srClose), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the review queue is translated', (tester) async {
      TestLocale.use(const Locale('sw'), scale: 1.3);
      await _pump(
        tester,
        SafetyReviewQueue(organizationId: 'org', service: _FakeService()),
        narrow: true,
      );
      final sw = TestLocale.sw;
      expect(find.text('SYNTHETIC remove roof'), findsOneWidget);
      expect(find.text(sw.srVideoChanged), findsOneWidget);
      expect(find.text(sw.srBlockingCount(1)), findsOneWidget);
      expect(find.text(sw.srResponded(1)), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
