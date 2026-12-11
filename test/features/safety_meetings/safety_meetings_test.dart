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
  Future<String> record({
    required String organizationId,
    required SafetyMeetingKind kind,
    required String? siteId,
    required DateTime date,
    required List<String> topics,
    required List<String> attendeeUids,
    List<String> otherAttendees = const [],
    List<String> concerns = const [],
    String? notes,
  }) async {
    calls.add({
      'kind': kind,
      'siteId': siteId,
      'date': meetingDateId(date),
      'topics': topics,
      'attendeeUids': attendeeUids,
      'otherAttendees': otherAttendees,
    });
    return 'new-id';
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
    testWidgets('a Site Manager sees both meetings due and can record both', (
      tester,
    ) async {
      tall(tester);
      await tester.pumpWidget(page(AppRole.siteManager));
      await tester.pumpAndSettle();

      expect(find.text('Not recorded this week'), findsOneWidget);
      expect(find.text('Not recorded this month'), findsOneWidget);
      expect(find.text('Record meeting'), findsNWidgets(2));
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

    testWidgets('a Foreman can record only the weekly meeting', (tester) async {
      tall(tester);
      await tester.pumpWidget(page(AppRole.foreman));
      await tester.pumpAndSettle();
      expect(find.text('Record meeting'), findsOneWidget);
    });

    testWidgets('a Worker cannot use the page', (tester) async {
      await tester.pumpWidget(page(AppRole.worker));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('recorded by Foremen and Site Managers'),
        findsOneWidget,
      );
    });

    testWidgets('a Safety Officer (Phase 2) sees every meeting but records '
        'none', (tester) async {
      tall(tester);
      await seedMeeting(
        'm1',
        SafetyMeetingKind.weeklyEmployee,
        '2026-10-05',
        siteId: 'site-9',
      );
      await tester.pumpWidget(page(AppRole.safetyOfficer));
      await tester.pumpAndSettle();
      expect(find.text('Record meeting'), findsNothing);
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
      expect(find.text('PPE'), findsOneWidget);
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

    testWidgets('monthly: all sites by default, supervisors listed, sent '
        'once confirmed', (tester) async {
      await openForm(
        tester,
        AppRole.siteManager,
        SafetyMeetingKind.monthlySupervisory,
      );

      // The Safety Officer is a platform role; PM and QA/QC attendees
      // remain names only because the platform does not add those roles.
      expect(find.text('Sam Safety Officer'), findsOneWidget);
      expect(find.text('Fred Foreman'), findsNothing);
      expect(find.text('Wanjiru Worker'), findsNothing);
      expect(recordButton(tester).onPressed, isNull);
      expect(find.textContaining('tick at least one subject'), findsOneWidget);

      await tester.tap(
        find.text('Incidents reported this month and their review status'),
      );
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
          'topics': ['Incidents reported this month and their review status'],
          'attendeeUids': ['safety-officer-1'],
          'otherAttendees': <String>[],
        },
      ]);
      expect(
        find.text('Monthly project safety meeting recorded.'),
        findsOneWidget,
      );
    });

    testWidgets("weekly: the site's people, 'everyone attended', extra "
        'subjects and visitors', (tester) async {
      await openForm(tester, AppRole.foreman, SafetyMeetingKind.weeklyEmployee);

      // A Foreman with one site has it chosen for them.
      await tester.pumpAndSettle();
      expect(find.text('Fred Foreman'), findsOneWidget);
      expect(find.text('Sam Safety Officer'), findsOneWidget);
      expect(find.text('Wanjiru Worker'), findsNothing);
      expect(find.text('Other Site Otieno'), findsNothing);

      await tester.tap(find.text('Everyone listed attended'));
      await tester.enterText(
        find.widgetWithText(TextField, 'Another subject'),
        'Heat stress',
      );
      await tester.tap(find.text('Add subject'));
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
      expect(call['topics'], ['Heat stress']);
      expect((call['attendeeUids']! as List).toSet(), {
        'foreman-1',
        'safety-officer-1',
      });
      expect(call['otherAttendees'], ['Visiting electrician']);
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
      expect(find.text(sw.smRecordMeeting), findsNWidgets(2));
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
      expect(
        find.text('${sw.smAttendedCount(2)} · ${sw.smSubjectCount(1)}'),
        findsOneWidget,
      );
      await tester.tap(find.text(sw.smRunBy('Fred Foreman')));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text(sw.mtgDetailsTitle), findsOneWidget);
      expect(find.text(sw.smSubjects), findsOneWidget);
      expect(find.text(sw.smAttended), findsOneWidget);
      expect(find.text('PPE'), findsOneWidget);
      expect(find.text('Sam Safety Officer'), findsOneWidget);
    });

    for (final (role, records) in [
      (AppRole.foreman, 1),
      (AppRole.safetyOfficer, 0),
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

    testWidgets('recording monthly in Kiswahili: subjects shown translated '
        'but stored in the canonical English; roles translated', (
      tester,
    ) async {
      swPhone(tester);
      await tester.pumpWidget(page(AppRole.siteManager));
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
      expect(find.text(sw.meetingTopicMonthly1), findsOneWidget);
      expect(
        find.text('Incidents reported this month and their review status'),
        findsNothing,
      );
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

      await tester.tap(find.text(sw.meetingTopicMonthly1));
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
          'topics': ['Incidents reported this month and their review status'],
          'attendeeUids': ['safety-officer-1'],
          'otherAttendees': <String>[],
        },
      ]);
      expect(find.text(sw.smRecorded(sw.meetingKindMonthly)), findsOneWidget);
    });

    testWidgets('recording weekly in Kiswahili: typed subjects and visitor '
        'names are sent exactly as typed', (tester) async {
      swPhone(tester);
      await tester.pumpWidget(page(AppRole.foreman));
      await tester.pumpAndSettle();
      await tester.tap(find.text(sw.smRecordMeeting));
      await tester.pumpAndSettle();
      expect(find.text(sw.smOthersWeekly), findsOneWidget);
      await tester.tap(find.text(sw.smEveryoneAttended));
      await tester.enterText(
        find.widgetWithText(TextField, sw.smAnotherSubject),
        'Joto kali',
      );
      await tester.tap(find.text(sw.smAddSubject));
      await tester.enterText(
        find.widgetWithText(TextField, sw.smNameHint),
        'Fundi umeme mgeni',
      );
      await tester.tap(find.text(sw.smAddPerson));
      await tester.pumpAndSettle();
      expect(find.text(sw.smRemove), findsNWidgets(2));
      expect(tester.takeException(), isNull);
      await tester.tap(find.widgetWithText(FilledButton, sw.smRecordMeeting));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, sw.smRecord));
      await tester.pumpAndSettle();
      final call = service.calls.single;
      expect(call['topics'], ['Joto kali']);
      expect(call['otherAttendees'], ['Fundi umeme mgeni']);
    });
  });
}
