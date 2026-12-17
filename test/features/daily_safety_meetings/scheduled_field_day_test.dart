// P5 — the Foreman's field day from the weekly schedule, the
// schedule-linked meeting workspace and the worker's scheduled Pre-Start
// card. SYNTHETIC data; every service is a local fake.
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jva_safety/core/errors/app_exception.dart';
import 'package:jva_safety/features/daily_safety_meetings/data/daily_safety_meeting_service.dart';
import 'package:jva_safety/features/daily_safety_meetings/data/field_day_service.dart';
import 'package:jva_safety/features/daily_safety_meetings/data/meeting_attendance_service.dart';
import 'package:jva_safety/features/daily_safety_meetings/data/meeting_concern_service.dart';
import 'package:jva_safety/features/daily_safety_meetings/domain/daily_safety_meeting.dart';
import 'package:jva_safety/features/daily_safety_meetings/domain/field_day.dart';
import 'package:jva_safety/features/daily_safety_meetings/domain/meeting_attendance.dart';
import 'package:jva_safety/features/daily_safety_meetings/domain/meeting_attendance_status.dart';
import 'package:jva_safety/features/daily_safety_meetings/domain/meeting_evidence.dart';
import 'package:jva_safety/features/daily_safety_meetings/domain/meeting_evidence_type.dart';
import 'package:jva_safety/features/daily_safety_meetings/domain/meeting_foreman_point.dart';
import 'package:jva_safety/features/daily_safety_meetings/presentation/scheduled_field_day.dart';
import 'package:jva_safety/features/pre_start_checks/domain/pre_start_check.dart';
import 'package:jva_safety/features/pre_start_checks/domain/pre_start_outcome.dart';
import 'package:jva_safety/features/pre_start_checks/presentation/pre_start_check_screen.dart';

import '../../helpers/test_locale.dart';

Map<Object?, Object?> _dayMap({bool empty = false, bool stopped = false}) => {
  'date': '2030-01-07',
  'role': 'foreman',
  'myOpenCorrectiveActions': 0,
  'sites': empty
      ? []
      : [
          {
            'siteId': 'site-1',
            'siteName': 'SYNTHETIC Site',
            'openHazards': 2,
            'meetings': [],
            'entries': [
              {
                'scheduleId': 'site-1_2030-01-07',
                'entryId': 'e-roof',
                'activityName': 'SYNTHETIC Roof sheets',
                'kind': 'normal',
                'foremanName': 'SYNTHETIC Foreman',
                'stopWorkActive': stopped,
                'ahas': [
                  {'id': 'aha-roof', 'title': 'SYNTHETIC AHA roof'},
                ],
                'ppe': ['Harness'],
                'hazards': [
                  {'description': 'Falls', 'riskRating': 'High'},
                ],
                'controls': [
                  {'description': 'Edge protection'},
                ],
                'myBriefing': 'none',
                'crew': [
                  {
                    'uid': 'w-1',
                    'name': 'SYNTHETIC Asha',
                    'briefing': 'satisfied',
                    'preStartOutcome': 'go',
                  },
                  {
                    'uid': 'w-2',
                    'name': 'SYNTHETIC Baraka',
                    'briefing': 'required',
                  },
                ],
              },
            ],
          },
        ],
};

class _FakeFieldDay extends FieldDayService {
  _FakeFieldDay(this.day, {this.fail = false, this.offline = false});

  final Map<Object?, Object?> day;
  final bool fail;
  final bool offline;
  final started = <List<String>>[];
  final coverage = <List<String>>[];
  final briefings = <Map<String, Object?>>[];

  @override
  Future<FieldDay> myFieldDay(String organizationId) async {
    if (fail) throw const DataException('offline');
    return FieldDay.fromMap(day);
  }

  @override
  Future<({String id, bool savedOffline})> startScheduledMeeting({
    required String organizationId,
    required String siteId,
    required List<FieldEntry> entries,
    DateTime? now,
  }) async {
    started.add([for (final e in entries) e.entryId]);
    return (id: 'sched-site-1-2030-01-07-f-1', savedOffline: offline);
  }

  @override
  Future<void> setAhaCoverage({
    required String organizationId,
    required String meetingId,
    required List<String> ahaItemIds,
  }) async => coverage.add(ahaItemIds);

  @override
  Future<void> recordSupplementaryBriefing({
    required String organizationId,
    required String meetingId,
    required String entryId,
    required String topic,
    required List<String> workerUids,
    String? note,
    String? briefingId,
    bool lateArrival = false,
  }) async => briefings.add({
    'entryId': entryId,
    'topic': topic,
    'workerUids': workerUids,
    if (lateArrival) 'lateArrival': true,
  });
}

class _FakeAttendance extends MeetingAttendanceService {
  final calls = <(String, String, String?)>[];
  final bases = <String?>[];

  @override
  Future<void> recordMeetingAttendance({
    required String organizationId,
    required String meetingId,
    required String workerId,
    required String status,
    bool briefedInPerson = false,
    String? note,
    String? basisStatus,
  }) async {
    calls.add((workerId, status, note));
    bases.add(basisStatus);
  }
}

class _FakeMeeting extends DailySafetyMeetingService {
  final completed = <(PreStartOutcome?, String?)>[];
  final summaries = <String>[];
  final savedPoints = <(String, String, List<String>)>[];
  final removedPoints = <String>[];
  final removedEvidence = <String>[];
  bool uploadFails = false;
  final uploadedEvidence = <String>[];

  @override
  Future<void> setMeetingSummary({
    required String organizationId,
    required String meetingId,
    required String summary,
  }) async => summaries.add(summary);

  @override
  Future<void> saveMeetingForemanPoint({
    required String organizationId,
    required String meetingId,
    required String pointId,
    required String title,
    String? note,
    List<String> subPoints = const [],
    String? activityId,
  }) async => savedPoints.add((pointId, title, subPoints));

  @override
  Future<void> removeMeetingForemanPoint({
    required String organizationId,
    required String meetingId,
    required String pointId,
  }) async => removedPoints.add(pointId);

  @override
  Future<String> uploadMeetingEvidence({
    required String organizationId,
    required String meetingId,
    required String fileName,
    required Uint8List bytes,
    required String fileType,
    required MeetingEvidenceType evidenceType,
    String? description,
  }) async {
    if (uploadFails) throw const NetworkException('SYNTHETIC no signal');
    uploadedEvidence.add(fileName);
    return 'ev-1';
  }

  @override
  Future<void> removeMeetingEvidence({
    required String organizationId,
    required String meetingId,
    required String evidenceId,
  }) async => removedEvidence.add(evidenceId);

  @override
  Future<void> completeDailySafetyMeeting(
    String organizationId,
    String id, {
    PreStartOutcome? crewOutcome,
    String? crewOutcomeNote,
  }) async => completed.add((crewOutcome, crewOutcomeNote));
}

class _FakeConcerns extends MeetingConcernService {
  final added = <(String, String?)>[];
  final categories = <String>[];

  @override
  Future<String> addMeetingConcernOffline({
    required String organizationId,
    required String meetingId,
    required String description,
    required String category,
    String? entryId,
    String? concernId,
  }) async {
    added.add((description, entryId));
    categories.add(category);
    return concernId ?? 'c-1';
  }
}

/// No meeting document yet (the start is still on this phone).
class _NoData implements ScheduledMeetingData {
  @override
  Stream<DailySafetyMeeting?> meeting(String o, String id) =>
      Stream.value(null);

  @override
  Stream<List<MeetingAttendance>> attendance(String o, String id) =>
      Stream.value(const []);

  @override
  Stream<List<MeetingForemanPoint>> topics(String o, String id) =>
      Stream.value(const []);

  @override
  Stream<List<MeetingEvidence>> evidence(String o, String id) =>
      Stream.value(const []);
}

class _Data implements ScheduledMeetingData {
  _Data(this.m, [this.records = const [], this.topicPoints = const []]);

  final DailySafetyMeeting m;
  final List<MeetingAttendance> records;
  final List<MeetingForemanPoint> topicPoints;

  @override
  Stream<DailySafetyMeeting?> meeting(String o, String id) => Stream.value(m);

  @override
  Stream<List<MeetingAttendance>> attendance(String o, String id) =>
      Stream.value(records);

  @override
  Stream<List<MeetingForemanPoint>> topics(String o, String id) =>
      Stream.value(topicPoints);

  @override
  Stream<List<MeetingEvidence>> evidence(String o, String id) =>
      Stream.value(const []);
}

DailySafetyMeeting _meeting({
  String status = 'inProgress',
  List<String> covered = const [],
  List<Map<String, Object?>> briefings = const [],
  Map<String, Object?> extra = const {},
}) => DailySafetyMeeting.fromMap('sched-site-1-2030-01-07-f-1', {
  ...extra,
  'organizationId': 'org',
  'projectId': 'p-1',
  'siteId': 'site-1',
  'date': '2030-01-07',
  'foremanId': 'f-1',
  'status': status,
  'activityIds': <String>[],
  'meetingPointIds': <String>[],
  'source': 'schedule',
  'scheduleEntryIds': ['e-roof'],
  'baselineAhaIds': covered,
  'supplementaryBriefings': briefings,
  'scheduleLinks': [
    {
      'scheduleId': 'site-1_2030-01-07',
      'entryId': 'e-roof',
      'activityName': 'SYNTHETIC Roof sheets',
      'crewUids': ['w-1', 'w-2'],
      'ahas': [
        {'id': 'aha-roof', 'title': 'SYNTHETIC AHA roof'},
      ],
      'ppe': ['Harness'],
    },
  ],
});

Future<void> _pump(WidgetTester tester, Widget child) async {
  tester.view.physicalSize = const Size(1200, 4000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(_app(child));
  await tester.pumpAndSettle();
}

Widget _app(Widget child) => MaterialApp(
  locale: TestLocale.locale,
  supportedLocales: TestLocale.supported,
  localizationsDelegates: TestLocale.delegates,
  builder: TestLocale.builder,
  home: Scaffold(body: child),
);

/// Kiswahili, a 320px phone and larger text (PHASE 3c).
Future<void> _pumpSw(WidgetTester tester, Widget child) async {
  TestLocale.use(const Locale('sw'), scale: 1.3);
  TestLocale.narrowPhone(tester, height: 6000);
  await tester.pumpWidget(_app(child));
  await tester.pumpAndSettle();
}

void main() {
  group('models', () {
    test(
      'the field day, meeting schedule fields and late attendance parse',
      () {
        final day = FieldDay.fromMap(_dayMap());
        expect(day.entryCount, 1);
        final e = day.sites.single.entries.single;
        expect(e.hazards, ['Falls (risk: High)']);
        expect(e.crew.map((c) => c.briefing), ['satisfied', 'required']);
        final m = _meeting(covered: ['aha-roof']);
        expect(m.isScheduleLinked, isTrue);
        expect(m.activityCount, 1);
        expect(m.scheduleLinks.single.crewUids, ['w-1', 'w-2']);
        expect(
          MeetingAttendanceStatus.tryFromId('late'),
          MeetingAttendanceStatus.late,
        );
        final legacy = DailySafetyMeeting.fromMap('legacy', {
          'organizationId': 'org',
          'projectId': 'p',
          'siteId': 's',
          'foremanId': 'f',
          'status': 'completed',
          'activityIds': ['a-1', 'a-2'],
        });
        expect(legacy.isScheduleLinked, isFalse);
        expect(legacy.activityCount, 2);
        expect(legacy.scheduleLinks, isEmpty);
      },
    );
  });

  group('banner', () {
    testWidgets('hidden when nothing is scheduled or it cannot load', (
      tester,
    ) async {
      for (final fake in [
        _FakeFieldDay(_dayMap(empty: true)),
        _FakeFieldDay(_dayMap(), fail: true),
      ]) {
        await _pump(
          tester,
          ScheduledFieldDayBanner(
            key: UniqueKey(),
            organizationId: 'org',
            services: FieldDayServices(fieldDay: fake),
          ),
        );
        expect(find.textContaining("Today's scheduled work"), findsNothing);
      }
    });

    testWidgets('shown with the activity count; opens the field day', (
      tester,
    ) async {
      await _pump(
        tester,
        ScheduledFieldDayBanner(
          organizationId: 'org',
          services: FieldDayServices(fieldDay: _FakeFieldDay(_dayMap())),
        ),
      );
      expect(find.text("Today's scheduled work: 1 activity"), findsOneWidget);
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      expect(find.byType(ScheduledFieldDayScreen), findsOneWidget);
    });
  });

  group('offline start', () {
    testWidgets('with no signal the meeting opens from the schedule and '
        'can be recorded; it says it is not yet sent', (tester) async {
      final fake = _FakeFieldDay(_dayMap(), offline: true);
      final attendance = _FakeAttendance();
      final concerns = _FakeConcerns();
      await _pump(
        tester,
        ScheduledFieldDayScreen(
          organizationId: 'org',
          services: FieldDayServices(
            fieldDay: fake,
            data: _NoData(),
            attendance: attendance,
            meeting: _FakeMeeting(),
            concerns: concerns,
          ),
        ),
      );
      await tester.tap(find.text("Start today's meeting"));
      await tester.pumpAndSettle();
      expect(find.byType(ScheduledMeetingWorkspace), findsOneWidget);
      expect(find.text('Not yet sent'), findsOneWidget);
      expect(
        find.textContaining('never recorded against the wrong day'),
        findsOneWidget,
      );
      await tester.tap(find.text('Record SYNTHETIC Asha'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Present'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await tester.pumpAndSettle();
      expect(attendance.calls.single.$1, 'w-1');
      await tester.tap(find.text('Add concern'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextField, 'Concern'),
        'SYNTHETIC loose sheet',
      );
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await tester.pumpAndSettle();
      expect(concerns.added, [('SYNTHETIC loose sheet', null)]);
    });
  });

  group('field day screen', () {
    testWidgets('shows the activity, plan content and the crew statuses; '
        'starts the meeting with all of today\'s activities', (tester) async {
      final fake = _FakeFieldDay(_dayMap(stopped: true));
      await _pump(
        tester,
        ScheduledFieldDayScreen(
          organizationId: 'org',
          services: FieldDayServices(
            fieldDay: fake,
            data: _Data(_meeting()),
            attendance: _FakeAttendance(),
            meeting: _FakeMeeting(),
            concerns: _FakeConcerns(),
          ),
        ),
      );
      expect(find.text('SYNTHETIC Roof sheets'), findsOneWidget);
      expect(find.text('Stop Work active'), findsOneWidget);
      expect(find.text('AHA: SYNTHETIC AHA roof'), findsOneWidget);
      expect(find.text('PPE: Harness'), findsOneWidget);
      expect(
        find.text('SYNTHETIC Asha · Briefed · Pre-Start GO'),
        findsOneWidget,
      );
      expect(
        find.text(
          'SYNTHETIC Baraka · Briefing outstanding · Pre-Start not done',
        ),
        findsOneWidget,
      );
      expect(find.text('2 open hazard(s) at this site'), findsOneWidget);
      await tester.tap(find.text("Start today's meeting"));
      await tester.pumpAndSettle();
      expect(fake.started, [
        ['e-roof'],
      ]);
      expect(find.byType(ScheduledMeetingWorkspace), findsOneWidget);
    });
  });

  group('meeting workspace', () {
    late _FakeFieldDay fieldDay;
    late _FakeAttendance attendance;
    late _FakeMeeting meeting;

    Future<void> open(
      WidgetTester tester,
      DailySafetyMeeting m, [
      List<MeetingAttendance> records = const [],
      List<MeetingForemanPoint> topicPoints = const [],
    ]) async {
      fieldDay = _FakeFieldDay(_dayMap());
      attendance = _FakeAttendance();
      meeting = _FakeMeeting();
      await _pump(
        tester,
        ScheduledMeetingWorkspace(
          organizationId: 'org',
          meetingId: m.id,
          site: FieldDay.fromMap(_dayMap()).sites.single,
          services: FieldDayServices(
            fieldDay: fieldDay,
            attendance: attendance,
            meeting: meeting,
            concerns: _FakeConcerns(),
            data: _Data(m, records, topicPoints),
          ),
        ),
      );
    }

    testWidgets('a crew member is recorded late with a note', (tester) async {
      await open(tester, _meeting());
      expect(find.text('0 of 2 attended'), findsOneWidget);
      await tester.tap(find.text('Record SYNTHETIC Baraka'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Late'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Arrived 07:20');
      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await tester.pumpAndSettle();
      expect(attendance.calls, [('w-2', 'late', 'Arrived 07:20')]);
      // The status this phone showed goes with it (conflict protection).
      expect(attendance.bases, ['none']);
    });

    testWidgets('a late arrival is briefed with a briefing linked to their '
        'late attendance', (tester) async {
      await open(tester, _meeting(), [
        const MeetingAttendance(
          meetingId: 'm',
          organizationId: 'org',
          siteId: 'site-1',
          workerId: 'w-2',
          status: MeetingAttendanceStatus.late,
        ),
      ]);
      await tester.tap(find.text('Brief late arrivals'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextField, 'What they missed and were briefed on'),
        'SYNTHETIC anchor points',
      );
      await tester.tap(find.text('SYNTHETIC Roof sheets').last);
      await tester.pumpAndSettle();
      // Only the late crew member can be chosen.
      expect(find.text('SYNTHETIC Asha'), findsNothing);
      await tester.tap(find.text('SYNTHETIC Baraka').last);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await tester.pumpAndSettle();
      expect(fieldDay.briefings, [
        {
          'entryId': 'e-roof',
          'topic': 'SYNTHETIC anchor points',
          'workerUids': ['w-2'],
          'lateArrival': true,
        },
      ]);
    });

    testWidgets('the Foreman adds the summary; it is shown', (tester) async {
      await open(tester, _meeting());
      await tester.tap(find.text('Add summary'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'SYNTHETIC summary');
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await tester.pumpAndSettle();
      expect(meeting.summaries, ['SYNTHETIC summary']);
    });

    testWidgets('a submitted meeting stays editable: typed subsections '
        'are shown, can be edited and the topic removed', (tester) async {
      await open(
        tester,
        _meeting(
          status: 'completed',
          extra: {
            'review': {'state': 'submitted'},
          },
        ),
        const [],
        const [
          MeetingForemanPoint(
            id: 'p-1',
            meetingId: 'm-1',
            organizationId: 'org',
            siteId: 'site-1',
            title: 'Scaffolding',
            subPoints: ['Ties fitted', 'Base plates level'],
          ),
        ],
      );
      expect(find.text('SYNTHETIC Ties fitted'), findsNothing);
      expect(find.text('Ties fitted'), findsOneWidget);
      expect(find.text('Base plates level'), findsOneWidget);
      expect(find.text('Add topic'), findsOneWidget);

      await tester.tap(find.text('Edit topic: Scaffolding'));
      await tester.pumpAndSettle();
      expect(find.text('Subsections'), findsOneWidget);
      await tester.enterText(
        find.byWidgetPredicate(
          (w) =>
              w is TextField &&
              (w.decoration?.labelText?.startsWith('Type a subsection') ??
                  false),
        ),
        'Toe boards fitted',
      );
      await tester.tap(find.text('Add subsection'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await tester.pumpAndSettle();
      expect(meeting.savedPoints, hasLength(1));
      expect(meeting.savedPoints.single.$1, 'p-1');
      expect(meeting.savedPoints.single.$2, 'Scaffolding');
      expect(meeting.savedPoints.single.$3, [
        'Ties fitted',
        'Base plates level',
        'Toe boards fitted',
      ]);

      await tester.tap(find.text('Remove: Scaffolding'));
      await tester.pumpAndSettle();
      expect(meeting.removedPoints, ['p-1']);
    });

    testWidgets('a returned meeting shows the reason and stays editable', (
      tester,
    ) async {
      await open(
        tester,
        _meeting(
          extra: {
            'summary': 'SYNTHETIC first',
            'submissionCount': 1,
            'review': {'state': 'returned'},
            'correction': {
              'reason': 'SYNTHETIC Baraka was absent, not late',
              'returnedBy': 'sm-1',
              'submissionNumber': 1,
            },
          },
        ),
      );
      expect(find.text('Returned for correction'), findsWidgets);
      expect(
        find.text('SYNTHETIC Baraka was absent, not late'),
        findsOneWidget,
      );
      expect(find.textContaining('is kept as it was'), findsOneWidget);
      expect(find.text('Complete the meeting'), findsOneWidget);
      expect(find.text('Edit summary'), findsOneWidget);
    });

    testWidgets('late counts as attended; notes are shown', (tester) async {
      await open(tester, _meeting(), [
        MeetingAttendance(
          meetingId: 'm',
          organizationId: 'org',
          siteId: 'site-1',
          workerId: 'w-2',
          status: MeetingAttendanceStatus.late,
          note: 'Arrived 07:20',
        ),
      ]);
      expect(find.text('1 of 2 attended'), findsOneWidget);
      expect(
        find.text('SYNTHETIC Baraka: Late — Arrived 07:20'),
        findsOneWidget,
      );
    });

    testWidgets('covering a plan AHA saves the set', (tester) async {
      await open(tester, _meeting());
      await tester.tap(find.text('SYNTHETIC AHA roof'));
      await tester.pumpAndSettle();
      expect(fieldDay.coverage, [
        ['aha-roof'],
      ]);
    });

    testWidgets('a supplementary briefing names the activity and its crew; '
        'it is labelled as not learning evidence', (tester) async {
      await open(tester, _meeting());
      expect(
        find.textContaining('does not count as watching a video'),
        findsOneWidget,
      );
      await tester.tap(find.text('Record briefing'));
      await tester.pumpAndSettle();
      final save = find.widgetWithText(FilledButton, 'Save');
      await tester.enterText(
        find.widgetWithText(TextField, 'What was briefed'),
        'SYNTHETIC new anchors',
      );
      await tester.pumpAndSettle();
      expect(tester.widget<FilledButton>(save).onPressed, isNull);
      await tester.tap(find.text('SYNTHETIC Roof sheets').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('SYNTHETIC Asha').last);
      await tester.pumpAndSettle();
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(fieldDay.briefings, [
        {
          'entryId': 'e-roof',
          'topic': 'SYNTHETIC new anchors',
          'workerUids': ['w-1'],
        },
      ]);
    });

    testWidgets('completing with STOP requires a note', (tester) async {
      await open(tester, _meeting());
      await tester.tap(find.text('Complete the meeting'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('STOP'));
      await tester.pumpAndSettle();
      final done = find.widgetWithText(FilledButton, 'Complete');
      expect(tester.widget<FilledButton>(done).onPressed, isNull);
      await tester.enterText(find.byType(TextField), 'SYNTHETIC wind');
      await tester.pumpAndSettle();
      await tester.tap(done);
      await tester.pumpAndSettle();
      expect(meeting.completed, [(PreStartOutcome.stop, 'SYNTHETIC wind')]);
    });

    testWidgets('a completed meeting cannot be completed or edited', (
      tester,
    ) async {
      await open(tester, _meeting(status: 'completed', covered: ['aha-roof']));
      expect(find.text('Complete the meeting'), findsNothing);
      expect(find.textContaining('Record SYNTHETIC'), findsNothing);
      await tester.tap(find.text('SYNTHETIC AHA roof'));
      await tester.pumpAndSettle();
      expect(fieldDay.coverage, isEmpty);
    });
  });

  group('worker Pre-Start', () {
    test('the scheduled block parses; legacy checks have none', () {
      final check = MyPreStartCheck.fromMap({
        'date': '2030-01-07',
        'site': {'name': 'SYNTHETIC Site'},
        'questions': [],
        'schedule': {
          'entries': [
            {
              'entryId': 'e-roof',
              'activityName': 'SYNTHETIC Roof sheets',
              'briefing': 'required',
              'ppe': ['Harness'],
              'stopWorkActive': true,
            },
          ],
          'openHazardsAtSite': 1,
          'myOpenCorrectiveActions': 2,
        },
      });
      expect(check.schedule!.entries.single.stopWorkActive, isTrue);
      expect(
        MyPreStartCheck.fromMap({'date': 'd', 'questions': []}).schedule,
        isNull,
      );
    });

    testWidgets('the scheduled work card shows statuses to inform, not '
        'block', (tester) async {
      await _pump(
        tester,
        const ScheduledWorkStatusCard(
          schedule: PreStartSchedule(
            entries: [
              PreStartScheduledEntry(
                entryId: 'e-roof',
                activityName: 'SYNTHETIC Roof sheets',
                briefing: 'required',
                ppe: ['Harness'],
                stopWorkActive: true,
              ),
            ],
            openHazardsAtSite: 1,
            myOpenCorrectiveActions: 2,
          ),
        ),
      );
      expect(
        find.text(
          'SYNTHETIC Roof sheets · Briefing outstanding · STOP WORK — do '
          'not start',
        ),
        findsOneWidget,
      );
      expect(find.text('PPE: Harness'), findsOneWidget);
      expect(find.text('1 open hazard(s) at your site'), findsOneWidget);
      expect(
        find.text('2 corrective action(s) assigned to you are open'),
        findsOneWidget,
      );
    });
  });

  group('Kiswahili (PHASE 3c)', () {
    final sw = TestLocale.sw;

    FieldDayServices services(
      _FakeFieldDay fieldDay, {
      DailySafetyMeeting? m,
      _FakeAttendance? attendance,
      _FakeMeeting? meeting,
      _FakeConcerns? concerns,
      List<MeetingAttendance> records = const [],
    }) => FieldDayServices(
      fieldDay: fieldDay,
      data: _Data(m ?? _meeting(), records),
      attendance: attendance ?? _FakeAttendance(),
      meeting: meeting ?? _FakeMeeting(),
      concerns: concerns ?? _FakeConcerns(),
    );

    testWidgets('Foreman field day: translated on a 320px phone with large '
        'text; schedule names and crew names stay as recorded', (tester) async {
      final fake = _FakeFieldDay(_dayMap(stopped: true));
      await _pumpSw(
        tester,
        ScheduledFieldDayScreen(
          organizationId: 'org',
          services: services(fake),
        ),
      );
      expect(tester.takeException(), isNull);
      expect(find.text(sw.fdTodaysWork), findsWidgets);
      expect(find.text(sw.fdOpenHazards(2)), findsOneWidget);
      expect(find.text(sw.fdStopWorkActive), findsOneWidget);
      expect(find.text(sw.fdAha('SYNTHETIC AHA roof')), findsOneWidget);
      expect(find.text('SYNTHETIC Roof sheets'), findsOneWidget);
      expect(
        find.text(
          'SYNTHETIC Asha · ${sw.briefingSatisfied} · '
          '${sw.fdPreStart(sw.preStartOutcomeGo)}',
        ),
        findsOneWidget,
      );
      expect(
        find.text(
          'SYNTHETIC Baraka · ${sw.briefingRequired} · ${sw.fdPreStartNotDone}',
        ),
        findsOneWidget,
      );
      expect(find.text('Stop Work active'), findsNothing);
      await tester.tap(find.text(sw.fdStartMeeting));
      await tester.pumpAndSettle();
      expect(fake.started, [
        ['e-roof'],
      ]);
      expect(find.text(sw.fdTodaysMeeting), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a schedule that cannot load says so in Kiswahili', (
      tester,
    ) async {
      await _pumpSw(
        tester,
        ScheduledFieldDayScreen(
          organizationId: 'org',
          services: services(_FakeFieldDay(_dayMap(), fail: true)),
        ),
      );
      // DataException carries a service message: kept, not guessed.
      expect(find.text('offline'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('an offline start says so in Kiswahili', (tester) async {
      await _pumpSw(
        tester,
        ScheduledFieldDayScreen(
          organizationId: 'org',
          services: FieldDayServices(
            fieldDay: _FakeFieldDay(_dayMap(), offline: true),
            data: _NoData(),
            attendance: _FakeAttendance(),
            meeting: _FakeMeeting(),
            concerns: _FakeConcerns(),
          ),
        ),
      );
      await tester.tap(find.text(sw.fdStartMeeting));
      await tester.pump();
      expect(find.text(sw.fdStartedOffline), findsOneWidget);
      await tester.pumpAndSettle();
      expect(find.text(sw.fdNotYetSent), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('workspace: every card is translated; recording LATE in '
        'Kiswahili stores the same id and keeps the typed note', (
      tester,
    ) async {
      final attendance = _FakeAttendance();
      await _pumpSw(
        tester,
        ScheduledMeetingWorkspace(
          organizationId: 'org',
          meetingId: 'sched-site-1-2030-01-07-f-1',
          site: FieldDay.fromMap(_dayMap()).sites.single,
          services: services(_FakeFieldDay(_dayMap()), attendance: attendance),
        ),
      );
      expect(tester.takeException(), isNull);
      for (final text in [
        sw.fdTodaysMeetingAt('SYNTHETIC Site'),
        sw.fdLedTitle,
        sw.fdSummary,
        sw.fdSummaryEmpty,
        sw.fdAhaTitle,
        sw.fdCrew,
        sw.fdCrewAttended(0, 2),
        sw.fdTopics,
        sw.fdSupp,
        sw.fdConcerns,
        sw.fdConcernsRecorded(0),
        sw.fdCompleteMeeting,
      ]) {
        expect(find.text(text), findsWidgets, reason: text);
      }
      expect(
        find.text('SYNTHETIC Baraka: ${sw.fdNotRecorded}'),
        findsOneWidget,
      );
      await tester.tap(find.text(sw.fdRecordPerson('SYNTHETIC Baraka')));
      await tester.pumpAndSettle();
      expect(find.text(sw.attendancePresent), findsOneWidget);
      expect(find.text(sw.attendanceAbsent), findsOneWidget);
      await tester.tap(find.text(sw.attendanceLate));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(TextField, sw.fdHowLate), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'Alifika saa 1:20');
      await tester.tap(find.widgetWithText(FilledButton, sw.actionSave));
      await tester.pumpAndSettle();
      expect(attendance.calls, [('w-2', 'late', 'Alifika saa 1:20')]);
      expect(find.text(sw.fdAttendanceRecorded), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('recorded attendance shows the translated status and the '
        "Foreman's note unchanged", (tester) async {
      await _pumpSw(
        tester,
        ScheduledMeetingWorkspace(
          organizationId: 'org',
          meetingId: 'sched-site-1-2030-01-07-f-1',
          site: FieldDay.fromMap(_dayMap()).sites.single,
          services: services(
            _FakeFieldDay(_dayMap()),
            records: [
              const MeetingAttendance(
                meetingId: 'm',
                organizationId: 'org',
                siteId: 'site-1',
                workerId: 'w-2',
                status: MeetingAttendanceStatus.late,
                note: 'Arrived 07:20',
              ),
            ],
          ),
        ),
      );
      expect(find.text(sw.fdCrewAttended(1, 2)), findsOneWidget);
      expect(
        find.text('SYNTHETIC Baraka: ${sw.attendanceLate} — Arrived 07:20'),
        findsOneWidget,
      );
      expect(find.text(sw.fdBriefLate), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a concern: categories are translated words (not ids) and '
        'the stored category is still the id', (tester) async {
      final concerns = _FakeConcerns();
      await _pumpSw(
        tester,
        ScheduledMeetingWorkspace(
          organizationId: 'org',
          meetingId: 'sched-site-1-2030-01-07-f-1',
          site: FieldDay.fromMap(_dayMap()).sites.single,
          services: services(_FakeFieldDay(_dayMap()), concerns: concerns),
        ),
      );
      await tester.tap(find.text(sw.fdAddConcern));
      await tester.pumpAndSettle();
      expect(find.text(sw.fdAddAConcern), findsWidgets);
      expect(find.text(sw.fdActivityOptional), findsOneWidget);
      expect(find.text('equipment'), findsNothing);
      await tester.enterText(
        find.widgetWithText(TextField, sw.fdConcern),
        'Ngazi imevunjika',
      );
      await tester.tap(find.text(sw.concernCategoryEquipment));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, sw.actionSave));
      await tester.pumpAndSettle();
      expect(concerns.added, [('Ngazi imevunjika', null)]);
      expect(concerns.categories, ['equipment']);
      expect(find.text(sw.fdConcernAdded), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a recording made in another language: kept when there is no '
        'signal, sent again, then the summary is asked for', (tester) async {
      final meeting = _FakeMeeting()..uploadFails = true;
      await _pumpSw(
        tester,
        ScheduledMeetingWorkspace(
          organizationId: 'org',
          meetingId: 'sched-site-1-2030-01-07-f-1',
          site: FieldDay.fromMap(_dayMap()).sites.single,
          services: services(_FakeFieldDay(_dayMap()), meeting: meeting),
          record: (_) async => (
            name: 'meeting.m4a',
            bytes: Uint8List(3),
            contentType: 'audio/mp4',
          ),
        ),
      );
      await tester.tap(find.byKey(const ValueKey('evidence-record')));
      await tester.pumpAndSettle();
      expect(meeting.uploadedEvidence, isEmpty);
      meeting.uploadFails = false;
      await tester.tap(find.byKey(const ValueKey('evidence-send-again')));
      await tester.pumpAndSettle();
      expect(meeting.uploadedEvidence, ['meeting.m4a']);
      expect(find.byKey(const ValueKey('evidence-send-again')), findsNothing);
      expect(find.text(sw.fdSummaryTitle), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('completing: outcomes are translated; STOP still needs a '
        'note and is stored as STOP', (tester) async {
      final meeting = _FakeMeeting();
      await _pumpSw(
        tester,
        ScheduledMeetingWorkspace(
          organizationId: 'org',
          meetingId: 'sched-site-1-2030-01-07-f-1',
          site: FieldDay.fromMap(_dayMap()).sites.single,
          services: services(_FakeFieldDay(_dayMap()), meeting: meeting),
        ),
      );
      await tester.tap(find.text(sw.fdCompleteMeeting));
      await tester.pumpAndSettle();
      expect(find.text(sw.fdCrewOutcome), findsOneWidget);
      expect(find.text(sw.preStartOutcomeStopDescription), findsOneWidget);
      await tester.tap(find.text(sw.preStartOutcomeStop));
      await tester.pumpAndSettle();
      final done = find.widgetWithText(FilledButton, sw.fdComplete);
      expect(tester.widget<FilledButton>(done).onPressed, isNull);
      await tester.enterText(
        find.widgetWithText(TextField, sw.fdWhatHappened),
        'Upepo mkali',
      );
      await tester.pumpAndSettle();
      await tester.tap(done);
      await tester.pumpAndSettle();
      expect(meeting.completed, [(PreStartOutcome.stop, 'Upepo mkali')]);
      expect(find.text(sw.fdMeetingCompleted), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets("a returned meeting: the reviewer's reason stays as written", (
      tester,
    ) async {
      await _pumpSw(
        tester,
        ScheduledMeetingWorkspace(
          organizationId: 'org',
          meetingId: 'sched-site-1-2030-01-07-f-1',
          site: FieldDay.fromMap(_dayMap()).sites.single,
          services: services(
            _FakeFieldDay(_dayMap()),
            m: _meeting(
              extra: {
                'summary': 'SYNTHETIC first',
                'submissionCount': 1,
                'review': {'state': 'returned'},
                'correction': {
                  'reason': 'SYNTHETIC Baraka was absent, not late',
                  'returnedBy': 'sm-1',
                  'submissionNumber': 1,
                },
              },
            ),
          ),
        ),
      );
      expect(find.text(sw.fdReturned), findsWidgets);
      expect(
        find.text('SYNTHETIC Baraka was absent, not late'),
        findsOneWidget,
      );
      expect(find.text(sw.fdResubmitNote(1)), findsOneWidget);
      expect(find.text('SYNTHETIC first'), findsOneWidget);
      expect(find.text(sw.fdEditSummary), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
