import 'dart:typed_data';

import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:jva_safety/core/services/firestore_service.dart';
import 'package:jva_safety/core/services/session_controller.dart';
import 'package:jva_safety/features/authentication/domain/account_status.dart';
import 'package:jva_safety/features/authentication/domain/app_role.dart';
import 'package:jva_safety/features/authentication/domain/membership.dart';
import 'package:jva_safety/features/authentication/domain/organization_user.dart';
import 'package:jva_safety/features/authentication/domain/user_profile.dart';
import 'package:jva_safety/features/authentication/domain/worker_type.dart';
import 'package:jva_safety/features/organizations/data/site_repository.dart';
import 'package:jva_safety/features/safety_meetings/data/safety_meeting_repository.dart';
import 'package:jva_safety/features/safety_meetings/data/safety_meeting_service.dart';
import 'package:jva_safety/features/safety_meetings/domain/safety_meeting.dart';
import 'package:jva_safety/features/safety_meetings/presentation/record_safety_meeting_screen.dart';
import 'package:jva_safety/features/safety_meetings/presentation/safety_meetings_screen.dart';
import 'package:jva_safety/l10n/l10n.dart';

import '../../helpers/test_locale.dart';

class _Session extends SessionController {
  _Session(this.role);

  final AppRole role;

  @override
  UserProfile? get profile => const UserProfile(
    uid: 'me',
    name: 'Eston',
    email: 'e@example.com',
    accountStatus: AccountStatus.active,
  );

  @override
  String? get activeOrganizationId => 'org';

  @override
  Membership? get activeMembership => Membership(
    organizationId: 'org',
    role: role,
    siteIds: const ['site-1'],
    status: MembershipStatus.active,
  );
}

/// Records what would be sent to `recordSafetyMeeting`.
class _FakeService extends SafetyMeetingService {
  final calls = <Map<String, Object?>>[];

  @override
  String allocateMeetingId(String organizationId) => 'allocated-meeting-1';

  @override
  Future<SafetyMeetingAttachment> uploadMeetingAttachment({
    required String organizationId,
    required String meetingId,
    required String fileName,
    required Uint8List bytes,
    required String contentType,
    String kind = 'document',
    String? attendeeName,
    String? attendeeUid,
  }) async => SafetyMeetingAttachment(
    fileName: fileName,
    path: 'organizations/$organizationId/safety_meetings/$meetingId/$fileName',
    contentType: contentType,
    sizeBytes: bytes.length,
    kind: kind,
    attendeeName: attendeeName,
    attendeeUid: attendeeUid,
  );

  @override
  Future<String> record({
    required String organizationId,
    required SafetyMeetingKind kind,
    required String? siteId,
    required DateTime date,
    required List<SafetyMeetingSubject> subjects,
    required List<String> topics,
    required List<String> attendeeUids,
    List<String> otherAttendees = const [],
    List<String> concerns = const [],
    String? notes,
    SafetyMeetingMinutes? minutes,
    String? meetingId,
    List<SafetyMeetingAttachment> attachments = const [],
  }) async {
    calls.add({
      'kind': kind,
      'siteId': siteId,
      'date': meetingDateId(date),
      'subjects': [for (final s in subjects) s.toMap()],
      'topics': topics,
      'attendeeUids': attendeeUids,
      'otherAttendees': otherAttendees,
      'attachments': [for (final a in attachments) a.toMap()],
      'meetingId': meetingId,
      'minutes': minutes?.toMap(),
    });
    return meetingId ?? 'new-id';
  }
}

OrganizationUser _person(
  String uid,
  String name,
  AppRole role, {
  List<String> siteIds = const [],
}) => OrganizationUser(
  uid: uid,
  name: name,
  email: '$uid@example.com',
  accountStatus: AccountStatus.active,
  role: role,
  organizationId: 'org',
  membershipStatus: MembershipStatus.active,
  siteIds: siteIds,
);

final _people = [
  _person('me', 'Eston', AppRole.siteManager),
  _person('safety-officer-1', 'Sam Safety Officer', AppRole.safetyOfficer),
  _person('foreman-1', 'Fred Foreman', AppRole.foreman, siteIds: ['site-1']),
  _person('worker-1', 'Wanjiru Worker', AppRole.worker, siteIds: ['site-1']),
  _person('worker-2', 'Other Site Otieno', AppRole.worker, siteIds: ['site-2']),
];

/// Thursday 15 October 2026.
final _now = DateTime(2026, 10, 15, 9);

void main() {
  late FakeFirebaseFirestore firestore;
  late SafetyMeetingRepository repository;
  late SiteRepository siteRepository;
  late _FakeService service;

  setUp(() async {
    firestore = FakeFirebaseFirestore();
    final firestoreService = FirestoreService(firestore: firestore);
    repository = SafetyMeetingRepository(
      firestoreService: firestoreService,
      organizationId: 'org',
    );
    siteRepository = SiteRepository(
      firestoreService: firestoreService,
      organizationId: 'org',
    );
    service = _FakeService();
    await firestore.doc('organizations/org/sites/site-1').set({
      'organizationId': 'org',
      'projectId': 'project-1',
      'name': 'Rosslyn Ridge',
      'code': 'RR',
      'status': 'active',
    });
  });

  void tall(WidgetTester tester) {
    tester.view.physicalSize = const Size(900, 3200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
  }

  Future<void> seedMeeting(
    String id,
    SafetyMeetingKind kind,
    String date, {
    String? siteId = 'site-1',
  }) {
    final attendeeUids = kind == SafetyMeetingKind.weeklyEmployee
        ? ['foreman-1', 'safety-officer-1']
        : ['safety-officer-1'];
    return firestore.doc('organizations/org/safety_meetings/$id').set({
      'organizationId': 'org',
      'kind': kind.id,
      'date': date,
      'siteId': siteId,
      'siteName': siteId == null ? null : 'Rosslyn Ridge',
      'topics': ['PPE'],
      'attendeeUids': attendeeUids,
      'attendeeNames': {
        'foreman-1': 'Fred Foreman',
        'safety-officer-1': 'Sam Safety Officer',
      },
      'otherAttendees': <String>[],
      'concerns': <String>[],
      'facilitatorUid': 'foreman-1',
      'facilitatorName': 'Fred Foreman',
    });
  }

  Widget page(AppRole role) => ChangeNotifierProvider<SessionController>(
    create: (_) => _Session(role),
    child: MaterialApp(
      locale: TestLocale.locale,
      supportedLocales: TestLocale.supported,
      localizationsDelegates: TestLocale.delegates,
      builder: TestLocale.builder,
      home: Scaffold(
        body: SafetyMeetingsScreen(
          repository: repository,
          service: service,
          siteRepository: siteRepository,
          loadPeople: (_) async => _people,
          now: () => _now,
        ),
      ),
    ),
  );

  group('current period', () {
    SafetyMeeting meeting(SafetyMeetingKind kind, String date) =>
        SafetyMeeting.fromMap('m', {
          'kind': kind.id,
          'date': date,
          'facilitatorUid': 'x',
        });

    test('weekly counts Monday to Sunday of this week', () {
      const weekly = SafetyMeetingKind.weeklyEmployee;
      expect(isInCurrentPeriod(meeting(weekly, '2026-10-12'), _now), isTrue);
      expect(isInCurrentPeriod(meeting(weekly, '2026-10-18'), _now), isTrue);
      expect(isInCurrentPeriod(meeting(weekly, '2026-10-11'), _now), isFalse);
    });

    test('monthly counts the calendar month', () {
      const monthly = SafetyMeetingKind.monthlySupervisory;
      expect(isInCurrentPeriod(meeting(monthly, '2026-10-01'), _now), isTrue);
      expect(isInCurrentPeriod(meeting(monthly, '2026-09-30'), _now), isFalse);
    });
  });

  group('the page', () {
    testWidgets('a Site Manager sees both meetings due but records none '
        '(the Safety Officer records them)', (tester) async {
      tall(tester);
      await tester.pumpWidget(page(AppRole.siteManager));
      await tester.pumpAndSettle();

      expect(find.text('Not recorded this week'), findsOneWidget);
      expect(find.text('Not recorded this month'), findsOneWidget);
      expect(find.text('Record meeting'), findsNothing);
      expect(find.text('No meetings recorded yet.'), findsOneWidget);
    });

    testWidgets("a meeting this week is shown as held; last week's is only "
        'history', (tester) async {
      tall(tester);
      await seedMeeting('m1', SafetyMeetingKind.weeklyEmployee, '2026-10-05');
      await tester.pumpWidget(page(AppRole.siteManager));
      await tester.pumpAndSettle();
      expect(find.text('Not recorded this week'), findsOneWidget);

      await seedMeeting('m2', SafetyMeetingKind.weeklyEmployee, '2026-10-15');
      await tester.pumpAndSettle();
      expect(find.text('Held this week'), findsOneWidget);
      expect(find.text('Run by Fred Foreman'), findsNWidgets(2));
    });

    testWidgets('a Foreman records none (the Safety Officer records)', (
      tester,
    ) async {
      tall(tester);
      await tester.pumpWidget(page(AppRole.foreman));
      await tester.pumpAndSettle();
      expect(find.text('Record meeting'), findsNothing);
    });

    testWidgets('a Worker cannot use the page', (tester) async {
      await tester.pumpWidget(page(AppRole.worker));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('recorded by the Safety Officer'),
        findsOneWidget,
      );
    });

    testWidgets('a Safety Officer sees every meeting and records both', (
      tester,
    ) async {
      tall(tester);
      await seedMeeting(
        'm1',
        SafetyMeetingKind.weeklyEmployee,
        '2026-10-05',
        siteId: 'site-9',
      );
      await tester.pumpWidget(page(AppRole.safetyOfficer));
      await tester.pumpAndSettle();
      expect(find.text('Record meeting'), findsNWidgets(2));
      expect(find.text('Run by Fred Foreman'), findsOneWidget);
    });

    testWidgets('a past meeting opens with its subjects and attendees', (
      tester,
    ) async {
      tall(tester);
      await seedMeeting('m1', SafetyMeetingKind.weeklyEmployee, '2026-10-05');
      await tester.pumpWidget(page(AppRole.siteManager));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Run by Fred Foreman'));
      await tester.pumpAndSettle();
      expect(find.textContaining('PPE'), findsOneWidget);
      expect(find.text('Fred Foreman'), findsOneWidget);
      expect(find.text('Sam Safety Officer'), findsOneWidget);
      expect(find.text('Wanjiru Worker'), findsNothing);
    });
  });

  group('recording', () {
    Future<void> openForm(
      WidgetTester tester,
      AppRole role,
      SafetyMeetingKind kind,
    ) async {
      tall(tester);
      await tester.pumpWidget(page(role));
      await tester.pumpAndSettle();
      final buttons = find.text('Record meeting');
      await tester.tap(
        kind == SafetyMeetingKind.weeklyEmployee ? buttons.first : buttons.last,
      );
      await tester.pumpAndSettle();
    }

    FilledButton recordButton(WidgetTester tester) =>
        tester.widget(find.widgetWithText(FilledButton, 'Record meeting'));

    testWidgets('monthly: all sites by default, supervisors listed, own '
        'subjects sent once confirmed', (tester) async {
      await openForm(
        tester,
        AppRole.safetyOfficer,
        SafetyMeetingKind.monthlySupervisory,
      );

      // The Safety Officer is a platform role; PM and QA/QC attendees
      // remain names only because the platform does not add those roles.
      // The subcontractor team attends too, so the Foreman is listed.
      expect(find.text('Sam Safety Officer'), findsOneWidget);
      expect(find.text('Fred Foreman'), findsOneWidget);
      expect(find.text('Wanjiru Worker'), findsNothing);
      expect(recordButton(tester).onPressed, isNull);
      expect(find.textContaining('tick at least one subject'), findsOneWidget);

      await tester.enterText(
        find.widgetWithText(TextField, 'Another subject'),
        'Open deficiencies',
      );
      await tester.tap(find.text('Add subject'));
      await tester.tap(find.text('Sam Safety Officer'));
      await tester.pumpAndSettle();
      expect(recordButton(tester).onPressed, isNotNull);

      await tester.tap(find.widgetWithText(FilledButton, 'Record meeting'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Record'));
      await tester.pumpAndSettle();

      expect(service.calls, [
        {
          'kind': SafetyMeetingKind.monthlySupervisory,
          'siteId': null,
          'date': '2026-10-15',
          'subjects': [
            {'title': 'Open deficiencies', 'points': <String>[]},
          ],
          'topics': ['Open deficiencies'],
          'attendeeUids': ['safety-officer-1'],
          'otherAttendees': <String>[],
          'attachments': <Object?>[],
          'meetingId': null,
          'minutes': null,
        },
      ]);
      expect(
        find.text('Monthly project safety meeting recorded.'),
        findsOneWidget,
      );
    });

    testWidgets('monthly minutes: items with decisions and actions '
        'with an owner are sent as structured minutes', (tester) async {
      tall(tester);
      await openForm(
        tester,
        AppRole.safetyOfficer,
        SafetyMeetingKind.monthlySupervisory,
      );
      await tester.enterText(
        find.widgetWithText(TextField, 'Another subject'),
        'Open deficiencies',
      );
      await tester.tap(find.text('Add subject'));
      await tester.tap(find.text('Sam Safety Officer'));
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Add item'));
      await tester.tap(find.text('Add item'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextField, 'Item'),
        'Scaffold ties',
      );
      await tester.enterText(
        find.widgetWithText(TextField, 'Discussed'),
        'Missing ties on level 3',
      );
      await tester.enterText(
        find.widgetWithText(TextField, 'Decision'),
        'Replace before loading',
      );
      await tester.ensureVisible(find.text('Add action'));
      await tester.tap(find.text('Add action'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextField, 'Action'),
        'Replace missing ties',
      );
      // Owner = the attendee (the last matching name is the owner picker).
      await tester.ensureVisible(find.text('Sam Safety Officer').last);
      await tester.tap(find.text('Sam Safety Officer').last);
      await tester.pumpAndSettle();

      await tester.ensureVisible(
        find.widgetWithText(FilledButton, 'Record meeting'),
      );
      await tester.tap(find.widgetWithText(FilledButton, 'Record meeting'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Record'));
      await tester.pumpAndSettle();

      expect(service.calls.single['minutes'], {
        'items': [
          {
            'title': 'Scaffold ties',
            'discussed': 'Missing ties on level 3',
            'decision': 'Replace before loading',
          },
        ],
        'actions': [
          {
            'text': 'Replace missing ties',
            'ownerUid': 'safety-officer-1',
            'ownerName': 'Sam Safety Officer',
          },
        ],
      });
    });

    testWidgets('weekly: the site\'s scheduled activities are offered '
        'as subjects, the subcontractor Safety Officer and Quality '
        'Control are suggested attendees, and signatures are offered', (
      tester,
    ) async {
      tall(tester);
      String? requestedWeek;
      final people = [
        _person('me', 'Eston', AppRole.siteManager),
        _person(
          'safety-officer-1',
          'Sam Safety Officer',
          AppRole.safetyOfficer,
        ),
        OrganizationUser(
          uid: 'sub-1',
          name: 'Sub Sam',
          email: 'sub-1@example.com',
          accountStatus: AccountStatus.active,
          role: AppRole.worker,
          workerType: WorkerType.subcontractor,
          organizationId: 'org',
          membershipStatus: MembershipStatus.active,
          siteIds: const ['site-1'],
        ),
        OrganizationUser(
          uid: 'qc-1',
          name: 'Quinn Quality',
          email: 'qc-1@example.com',
          accountStatus: AccountStatus.active,
          role: AppRole.worker,
          organizationId: 'org',
          membershipStatus: MembershipStatus.active,
          trade: 'Quality Control',
        ),
        _person(
          'worker-1',
          'Wanjiru Worker',
          AppRole.worker,
          siteIds: ['site-1'],
        ),
      ];
      await tester.pumpWidget(
        ChangeNotifierProvider<SessionController>(
          create: (_) => _Session(AppRole.safetyOfficer),
          child: MaterialApp(
            home: Scaffold(
              body: RecordSafetyMeetingScreen(
                organizationId: 'org',
                kind: SafetyMeetingKind.weeklyEmployee,
                service: service,
                siteRepository: siteRepository,
                loadPeople: (_) async => people,
                loadWeekActivities: (_, _, weekStart) async {
                  requestedWeek = weekStart;
                  return ['Roof sheet removal', 'Welding bay'];
                },
                now: () => _now,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Weekly attendance: subcontractor Safety Officer and Quality
      // Control are suggested alongside the site's Foreman and managers;
      // an ordinary crew Worker is not (one tap away under show-all).
      expect(find.text('Sub Sam'), findsOneWidget);
      expect(find.text('Quinn Quality'), findsOneWidget);
      expect(find.text('Wanjiru Worker'), findsNothing);
      // Digital signatures are offered for a weekly meeting too (the
      // alternative to the signed paper form attached as a file).
      expect(find.text('Signatures'), findsOneWidget);

      await tester.tap(find.text('Rosslyn Ridge'));
      await tester.pumpAndSettle();
      expect(requestedWeek, '2026-10-12');
      expect(find.textContaining('Scheduled this week'), findsOneWidget);
      await tester.tap(find.widgetWithText(ActionChip, 'Roof sheet removal'));
      await tester.pumpAndSettle();
      expect(
        find.widgetWithText(ActionChip, 'Roof sheet removal'),
        findsNothing,
      );
      expect(find.widgetWithText(ActionChip, 'Welding bay'), findsOneWidget);
    });

    testWidgets('monthly: the usual minute topics are offered as '
        'one-tap subjects', (tester) async {
      tall(tester);
      await tester.pumpWidget(
        ChangeNotifierProvider<SessionController>(
          create: (_) => _Session(AppRole.safetyOfficer),
          child: MaterialApp(
            home: Scaffold(
              body: RecordSafetyMeetingScreen(
                organizationId: 'org',
                kind: SafetyMeetingKind.monthlySupervisory,
                service: service,
                siteRepository: siteRepository,
                loadPeople: (_) async => _people,
                now: () => _now,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      for (final topic in [
        'Safety concerns',
        'Hazards',
        'PPE',
        'Actions taken',
        'Work activities',
      ]) {
        expect(find.widgetWithText(ActionChip, topic), findsOneWidget);
      }
      await tester.tap(find.widgetWithText(ActionChip, 'PPE'));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(ActionChip, 'PPE'), findsNothing);
      expect(find.text('PPE'), findsOneWidget);
    });

    testWidgets("weekly: the site's people, 'everyone attended', own "
        'subjects with sub-points and visitors', (tester) async {
      await openForm(
        tester,
        AppRole.safetyOfficer,
        SafetyMeetingKind.weeklyEmployee,
      );

      // The one site is chosen for them.
      await tester.pumpAndSettle();
      expect(find.text('Fred Foreman'), findsOneWidget);
      expect(find.text('Sam Safety Officer'), findsOneWidget);
      expect(find.text('Wanjiru Worker'), findsNothing);
      expect(find.text('Other Site Otieno'), findsNothing);

      await tester.tap(find.text('Everyone listed attended'));
      await tester.enterText(
        find.widgetWithText(TextField, 'Another subject'),
        'Housecleaning',
      );
      await tester.tap(find.text('Add subject'));
      await tester.pumpAndSettle();
      final pointField = find.byWidgetPredicate(
        (w) => w is TextField && w.decoration?.hintText == 'Add point',
      );
      await tester.ensureVisible(pointField);
      await tester.enterText(pointField, 'Clear exits');
      await tester.tap(find.widgetWithText(OutlinedButton, 'Add point'));
      await tester.enterText(
        find.widgetWithText(TextField, 'Name'),
        'Visiting electrician',
      );
      await tester.tap(find.text('Add person'));
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(FilledButton, 'Record meeting'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Record'));
      await tester.pumpAndSettle();

      final call = service.calls.single;
      expect(call['siteId'], 'site-1');
      expect(call['subjects'], [
        {
          'title': 'Housecleaning',
          'points': ['Clear exits'],
        },
      ]);
      expect(call['topics'], ['Housecleaning']);
      expect((call['attendeeUids']! as List).toSet(), {
        'foreman-1',
        'safety-officer-1',
      });
      expect(call['otherAttendees'], ['Visiting electrician']);
    });

    testWidgets('monthly: an attendee can sign in the app; the signature '
        'uploads as a meeting attachment', (tester) async {
      await openForm(
        tester,
        AppRole.safetyOfficer,
        SafetyMeetingKind.monthlySupervisory,
      );
      await tester.enterText(
        find.widgetWithText(TextField, 'Another subject'),
        'Open deficiencies',
      );
      await tester.tap(find.text('Add subject'));
      await tester.tap(find.text('Sam Safety Officer'));
      await tester.pumpAndSettle();

      // Open Sam's signature pad and draw a stroke.
      await tester.ensureVisible(find.text('Signatures'));
      await tester.tap(find.text('Sign'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Sign here'), findsOneWidget);
      final dialog = find.ancestor(
        of: find.textContaining('Sign here'),
        matching: find.byType(AlertDialog),
      );
      final pad = find.descendant(
        of: dialog,
        matching: find.byWidgetPredicate(
          (w) => w is GestureDetector && w.onPanUpdate != null,
        ),
      );
      await tester.drag(pad, const Offset(90, 40));
      await tester.pump();
      // Capturing the pad renders a real image; that completes outside
      // the fake-async zone.
      await tester.runAsync(() async {
        await tester.tap(find.widgetWithText(FilledButton, 'Sign'));
        await Future<void>.delayed(const Duration(milliseconds: 300));
      });
      await tester.pumpAndSettle();
      expect(find.textContaining('Sign here'), findsNothing);

      await tester.ensureVisible(
        find.widgetWithText(FilledButton, 'Record meeting'),
      );
      await tester.tap(find.widgetWithText(FilledButton, 'Record meeting'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Record'));
      await tester.pumpAndSettle();

      final call = service.calls.single;
      expect(call['meetingId'], 'allocated-meeting-1');
      final attachments = call['attachments']! as List;
      expect(attachments, hasLength(1));
      expect((attachments.single as Map)['kind'], 'signature');
      expect((attachments.single as Map)['attendeeName'], 'Sam Safety Officer');
      expect((attachments.single as Map)['attendeeUid'], 'safety-officer-1');
    });
  });

  testWidgets("a weekly meeting lists the chosen site's people", (
    tester,
  ) async {
    tall(tester);
    await tester.pumpWidget(
      ChangeNotifierProvider<SessionController>(
        create: (_) => _Session(AppRole.siteManager),
        child: MaterialApp(
          home: RecordSafetyMeetingScreen(
            organizationId: 'org',
            kind: SafetyMeetingKind.weeklyEmployee,
            service: service,
            siteRepository: siteRepository,
            loadPeople: (_) async => _people,
            now: () => _now,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    // With only one site, it is chosen automatically.
    expect(find.text('Rosslyn Ridge'), findsOneWidget);
    expect(find.text('Fred Foreman'), findsOneWidget);
    expect(find.text('Sam Safety Officer'), findsOneWidget);
    expect(find.text('Wanjiru Worker'), findsNothing);
    expect(find.text('Other Site Otieno'), findsNothing);
  });

  group('Kiswahili (PHASE 3c), 320px phone, large text', () {
    final sw = TestLocale.sw;

    void swPhone(WidgetTester tester) {
      TestLocale.use(const Locale('sw'), scale: 1.3);
      TestLocale.narrowPhone(tester, height: 6000);
    }

    testWidgets('Site Manager: both meetings, schedule and audience in '
        'Kiswahili; nothing overflows', (tester) async {
      swPhone(tester);
      await tester.pumpWidget(page(AppRole.siteManager));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      for (final text in [
        sw.navWeeklyMonthlyMeetings,
        sw.smSubtitle,
        sw.meetingKindWeekly,
        sw.meetingKindMonthly,
        sw.meetingScheduleWeekly,
        sw.meetingAudienceMonthly,
        sw.smNotWeek,
        sw.smNotMonth,
        sw.smPast,
        sw.smWeekly,
        sw.smMonthly,
        sw.smNone,
      ]) {
        expect(find.text(text), findsWidgets, reason: text);
      }
      expect(find.text(sw.smRecordMeeting), findsNothing);
      expect(find.text('Record meeting'), findsNothing);
    });

    testWidgets('a held meeting: translated card and detail; the recorded '
        'subject and names stay as recorded', (tester) async {
      swPhone(tester);
      await seedMeeting('m2', SafetyMeetingKind.weeklyEmployee, '2026-10-15');
      await tester.pumpWidget(page(AppRole.siteManager));
      await tester.pumpAndSettle();
      expect(find.text(sw.smHeldWeek), findsOneWidget);
      expect(find.text(sw.smRunBy('Fred Foreman')), findsOneWidget);
      expect(find.textContaining(sw.smSubjectCount(1)), findsOneWidget);
      await tester.tap(find.text(sw.smRunBy('Fred Foreman')));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text(sw.mtgDetailsTitle), findsOneWidget);
      expect(find.text(sw.smSubjects), findsOneWidget);
      expect(find.text(sw.smAttended), findsOneWidget);
      expect(find.textContaining('PPE'), findsOneWidget);
      expect(find.text('Sam Safety Officer'), findsOneWidget);
    });

    for (final (role, records) in [
      (AppRole.foreman, 0),
      (AppRole.safetyOfficer, 2),
    ]) {
      testWidgets('${role.name} can record $records meeting type(s) in '
          'Kiswahili', (tester) async {
        swPhone(tester);
        await tester.pumpWidget(page(role));
        await tester.pumpAndSettle();
        expect(find.text(sw.smRecordMeeting), findsNWidgets(records));
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('a Worker is told in Kiswahili who records them', (
      tester,
    ) async {
      swPhone(tester);
      await tester.pumpWidget(page(AppRole.worker));
      await tester.pumpAndSettle();
      expect(find.text(sw.smUnavailable), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('recording monthly in Kiswahili: own typed subject stored '
        'exactly as typed; roles translated', (tester) async {
      swPhone(tester);
      await tester.pumpWidget(page(AppRole.safetyOfficer));
      await tester.pumpAndSettle();
      await tester.tap(find.text(sw.smRecordMeeting).last);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text(sw.smRecordPageTitle), findsWidgets);
      expect(
        find.text(sw.smRecordHeader(sw.meetingKindMonthly.toLowerCase())),
        findsOneWidget,
      );
      expect(find.text(sw.smAllSitesSub), findsOneWidget);
      expect(
        find.text(localizedRole(sw, AppRole.safetyOfficer)),
        findsOneWidget,
      );
      expect(
        find.text(
          sw.smToRecord('${sw.smMissingSubject}, ${sw.smMissingAttendee}'),
        ),
        findsOneWidget,
      );

      await tester.enterText(
        find.widgetWithText(TextField, sw.smAnotherSubject),
        'Upungufu wa vifaa',
      );
      await tester.tap(find.text(sw.smAddSubject));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Sam Safety Officer'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, sw.smRecordMeeting));
      await tester.pumpAndSettle();
      expect(find.text(sw.smConfirmTitle), findsOneWidget);
      expect(find.text(sw.smCheckAgain), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.tap(find.widgetWithText(FilledButton, sw.smRecord));
      await tester.pumpAndSettle();

      expect(service.calls, [
        {
          'kind': SafetyMeetingKind.monthlySupervisory,
          'siteId': null,
          'date': '2026-10-15',
          'subjects': [
            {'title': 'Upungufu wa vifaa', 'points': <String>[]},
          ],
          'topics': ['Upungufu wa vifaa'],
          'attendeeUids': ['safety-officer-1'],
          'otherAttendees': <String>[],
          'attachments': <Object?>[],
          'meetingId': null,
          'minutes': null,
        },
      ]);
      expect(find.text(sw.smRecorded(sw.meetingKindMonthly)), findsOneWidget);
    });

    testWidgets('recording weekly in Kiswahili: typed subjects and visitor '
        'names are sent exactly as typed', (tester) async {
      swPhone(tester);
      await tester.pumpWidget(page(AppRole.safetyOfficer));
      await tester.pumpAndSettle();
      await tester.tap(find.text(sw.smRecordMeeting).first);
      await tester.pumpAndSettle();
      expect(find.text(sw.smOthersWeekly), findsOneWidget);
      await tester.tap(find.text(sw.smEveryoneAttended));
      await tester.enterText(
        find.widgetWithText(TextField, sw.smAnotherSubject),
        'Joto kali',
      );
      await tester.tap(find.text(sw.smAddSubject));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.widgetWithText(TextField, sw.smNameHint));
      await tester.enterText(
        find.widgetWithText(TextField, sw.smNameHint),
        'Fundi umeme mgeni',
      );
      await tester.ensureVisible(find.text(sw.smAddPerson));
      await tester.tap(find.text(sw.smAddPerson));
      await tester.pumpAndSettle();
      expect(find.text(sw.smRemove), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.tap(find.widgetWithText(FilledButton, sw.smRecordMeeting));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, sw.smRecord));
      await tester.pumpAndSettle();
      final call = service.calls.single;
      expect(call['subjects'], [
        {'title': 'Joto kali', 'points': <String>[]},
      ]);
      expect(call['topics'], ['Joto kali']);
      expect(call['otherAttendees'], ['Fundi umeme mgeni']);
    });
  });
}
