import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import '../../helpers/test_locale.dart';
import 'package:jva_safety/core/services/firestore_service.dart';
import 'package:jva_safety/core/services/session_controller.dart';
import 'package:jva_safety/features/authentication/domain/account_status.dart';
import 'package:jva_safety/features/authentication/domain/app_role.dart';
import 'package:jva_safety/features/authentication/domain/membership.dart';
import 'package:jva_safety/features/authentication/domain/user_profile.dart';
import 'package:jva_safety/features/organizations/data/site_repository.dart';
import 'package:jva_safety/features/work_schedule/data/schedule_service.dart';
import 'package:jva_safety/features/work_schedule/domain/schedule_models.dart';
import 'package:jva_safety/features/work_schedule/presentation/work_schedule_screen.dart';
import 'package:jva_safety/routing/app_router.dart';
import 'package:jva_safety/routing/app_routes.dart';

/// R3 work schedule screen. ALL MATERIAL IS SYNTHETIC. The fake service
/// stands in for the R3 callables; the screen holds no rules, so these
/// tests check what each role is OFFERED and that the server's clearance,
/// outstanding briefings, make-safe status and switch-over state are shown
/// as given — never presented as "cleared" when the server says otherwise.

const _org = 'org-alpha';
const _week = '2026-11-30';

class _Session extends SessionController {
  _Session(this.role);
  final AppRole role;
  static const siteIds = ['site-1'];

  @override
  UserProfile? get profile => UserProfile(
    uid: 'user-1',
    name: 'User',
    email: 'user@example.com',
    accountStatus: AccountStatus.active,
    platformRole: role == AppRole.admin ? role : null,
  );

  Membership? get _membership => role == AppRole.admin
      ? null
      : Membership(
          organizationId: _org,
          role: role,
          status: MembershipStatus.active,
          siteIds: siteIds,
        );

  @override
  String? get activeOrganizationId => _membership?.organizationId;

  @override
  Membership? get activeMembership => _membership;
}

Map<String, Object?> _entry({
  String id = 'e-1',
  String kind = 'normal',
  bool executable = false,
  List<String> reasons = const [],
  List<String> outstanding = const [],
  Map<String, Object?>? review,
}) => {
  'entryId': id,
  'activityItemId': 'a-1',
  'activityName': 'SYNTHETIC formwork',
  'kind': kind,
  'days': ['2026-12-01'],
  'foremanUid': 'f-1',
  'crewUids': ['w-1'],
  'trade': 'Carpentry',
  'requirements': {
    'ppe': ['Helmet'],
    'hazards': [
      {'description': 'SYNTHETIC fall'},
    ],
    'controls': [
      {'description': 'SYNTHETIC guardrail'},
    ],
  },
  'status': 'scheduled',
  if (kind == 'urgentMakeSafe') 'makeSafeReason': 'SYNTHETIC loose panel',
  'makeSafeReview': ?review,
  'clearance': {
    'executable': executable,
    'reasons': reasons,
    'outstandingBriefings': outstanding,
  },
};

Map<String, Object?> _view({
  bool canSchedule = false,
  bool hasWeek = true,
  bool onCurrentBaseline = true,
  Map<String, Object?>? rebase,
  List<Map<String, Object?>> entries = const [],
}) => {
  'siteId': 'site-1',
  'weekStart': _week,
  'timeZone': 'Africa/Nairobi',
  'today': '2026-11-30',
  'days': ['2026-11-30', for (var d = 1; d <= 6; d++) '2026-12-0$d'],
  'canSchedule': canSchedule,
  'week': hasWeek
      ? {
          'scheduleId': 'site-1_$_week',
          'status': 'draft',
          'baselineVersionNumber': 1,
          'onCurrentBaseline': onCurrentBaseline,
        }
      : null,
  'currentBaseline': {'versionNumber': onCurrentBaseline ? 1 : 2},
  'scheduleRebase': ?rebase,
  'entries': entries,
  'names': {'f-1': 'Faith Foreman', 'w-1': 'Wanjiru Worker'},
};

class _FakeService extends ScheduleService {
  _FakeService(
    this.view, {
    this.records = const [],
    this.catalogueData = const {
      'baseline': {'versionNumber': 1},
      'activities': [
        {
          'activityItemId': 'a-1',
          'name': 'SYNTHETIC formwork',
          'blockMessages': [],
          'requirements': {
            'workPackageName': 'SYNTHETIC structure',
            'trade': 'Carpentry',
          },
        },
      ],
    },
  });
  final Map<String, Object?> view;
  final List<Map<String, Object?>> records;
  final Map<String, Object?> catalogueData;
  final calls = <String>[];

  @override
  Future<ScheduleWeekView> weekView(String o, String s, String w) async =>
      ScheduleWeekView.fromMap(view);

  @override
  Future<ScheduleCatalogue> catalogue(String o, String s) async =>
      ScheduleCatalogue.fromMap(catalogueData);

  @override
  Future<List<MakeSafeRecord>> makeSafeRecords(String org) async => [
    for (final r in records) MakeSafeRecord.fromMap(r),
  ];

  @override
  Future<void> retrySwitchOver(String org, String siteId) async {
    calls.add('retry:$siteId');
  }

  @override
  Future<void> openWeek(String org, String siteId, String weekStart) async {
    calls.add('open:$weekStart');
  }

  @override
  Future<void> scheduleActivity({
    required String organizationId,
    required String scheduleId,
    required String activityItemId,
    required List<String> days,
    String? foremanUid,
    required List<String> crewUids,
    String? ganttRunId,
    String? ganttProposalId,
    bool makeSafe = false,
    String? reason,
  }) async {
    calls.add('schedule:$activityItemId:${days.join(",")}:$foremanUid');
  }
}

Future<void> _pump(
  WidgetTester tester,
  AppRole role,
  _FakeService service, {
  bool narrow = false,
}) async {
  if (narrow) {
    TestLocale.narrowPhone(tester, height: 4000);
  } else {
    tester.view.physicalSize = const Size(1200, 3000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
  }
  final firestore = FakeFirebaseFirestore();
  await firestore.doc('organizations/$_org/sites/site-1').set({
    'organizationId': _org,
    'projectId': 'p-1',
    'name': 'SYNTHETIC Site One',
    'code': 'S1',
    'status': 'active',
  });
  await tester.pumpWidget(
    ChangeNotifierProvider<SessionController>.value(
      value: _Session(role),
      child: MaterialApp(
        locale: TestLocale.locale,
        supportedLocales: TestLocale.supported,
        localizationsDelegates: TestLocale.delegates,
        builder: TestLocale.builder,
        home: Scaffold(
          body: WorkScheduleScreen(
            service: service,
            siteRepository: SiteRepository(
              firestoreService: FirestoreService(firestore: firestore),
              organizationId: _org,
            ),
            initialWeekStart: _week,
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  test('planning any day opens the next full work week', () {
    expect(initialScheduleWeekOf(DateTime(2026, 12, 6)), '2026-12-07');
    expect(initialScheduleWeekOf(DateTime(2026, 12, 5)), '2026-12-07');
    expect(initialScheduleWeekOf(DateTime(2026, 12, 2)), '2026-12-07');
    expect(initialScheduleWeekOf(DateTime(2026, 12, 4)), '2026-12-07');
  });

  testWidgets('the Site Manager gets the planner actions', (tester) async {
    final service = _FakeService(
      _view(canSchedule: true, entries: [_entry(executable: true)]),
    );
    await _pump(tester, AppRole.siteManager, service);
    expect(find.text('Schedule another activity'), findsOneWidget);
    expect(find.text('Issue the week'), findsOneWidget);
    expect(find.text('Change'), findsOneWidget);
    expect(find.text('Cancel'), findsOneWidget);
    expect(find.text('Cleared for work'), findsOneWidget);
    expect(
      find.text('Site time zone: Africa/Nairobi · today 2026-11-30'),
      findsOneWidget,
    );
  });

  testWidgets(
    'activity catalogue reflects scheduled work in the selected week',
    (tester) async {
      final service = _FakeService(
        _view(canSchedule: true, entries: [_entry(executable: true)]),
      );
      await _pump(tester, AppRole.siteManager, service);
      expect(find.text('Activities for this week'), findsOneWidget);
      expect(find.textContaining('Scheduled this week'), findsOneWidget);
      expect(find.widgetWithText(Chip, 'Scheduled'), findsOneWidget);
      expect(find.widgetWithText(Chip, 'Not scheduled'), findsNothing);
    },
  );

  testWidgets('the week label opens a calendar date picker', (tester) async {
    final service = _FakeService(_view(canSchedule: true));
    await _pump(tester, AppRole.siteManager, service);
    await tester.tap(find.text('Week of $_week'));
    await tester.pumpAndSettle();
    expect(find.byType(DatePickerDialog), findsOneWidget);
  });

  testWidgets(
    'the Site Manager sees published baseline activities before opening a week',
    (tester) async {
      final service = _FakeService(_view(canSchedule: true, hasWeek: false));
      await _pump(tester, AppRole.siteManager, service);
      expect(find.text('Activities for this week'), findsOneWidget);
      expect(find.byKey(const ValueKey('catalogue-a-1')), findsOneWidget);
      expect(find.text('SYNTHETIC formwork'), findsOneWidget);
      expect(find.textContaining('Published baseline v1'), findsOneWidget);
      expect(find.text('Open this week'), findsOneWidget);
    },
  );

  testWidgets('the Site Manager can open an empty week', (tester) async {
    final service = _FakeService(_view(canSchedule: true, hasWeek: false));
    await _pump(tester, AppRole.siteManager, service);
    await tester.tap(find.text('Open this week'));
    await tester.pumpAndSettle();
    expect(service.calls, ['open:$_week']);
  });

  testWidgets('the Site Manager can save a draft activity before a Foreman '
      'is available, and sees that assignment is needed before issuing', (
    tester,
  ) async {
    final service = _FakeService(
      _view(canSchedule: true),
      catalogueData: const {
        'baseline': {'versionNumber': 1},
        'foremen': [],
        'workers': [],
        'activities': [
          {
            'activityItemId': 'a-1',
            'name': 'SYNTHETIC formwork',
            'blockMessages': [],
            'requirements': {'workPackageName': 'SYNTHETIC structure'},
          },
        ],
      },
    );
    await _pump(tester, AppRole.siteManager, service);
    await tester.tap(find.text('Schedule an activity'));
    await tester.pumpAndSettle();
    final dialog = find.byType(AlertDialog);
    await tester.tap(
      find.descendant(of: dialog, matching: find.text('SYNTHETIC formwork')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('schedule-day-2026-11-30')));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('assign a site Foreman before issuing'),
      findsOneWidget,
    );
    final scheduleButton = tester.widget<ElevatedButton>(
      find.widgetWithText(ElevatedButton, 'Schedule'),
    );
    expect(scheduleButton.onPressed, isNotNull);
    await tester.tap(find.widgetWithText(ElevatedButton, 'Schedule'));
    await tester.pumpAndSettle();
    expect(service.calls, ['schedule:a-1:2026-11-30:null']);
  });

  testWidgets('the Site Manager can select and schedule multiple activities', (
    tester,
  ) async {
    final service = _FakeService(
      _view(canSchedule: true),
      catalogueData: {
        'baseline': {'versionNumber': 1},
        'activities': [
          {
            'activityItemId': 'a-1',
            'name': 'SYNTHETIC formwork',
            'blockMessages': [],
            'requirements': {'workPackageName': 'SYNTHETIC structure'},
          },
          {
            'activityItemId': 'a-2',
            'name': 'SYNTHETIC rebar',
            'blockMessages': [],
            'requirements': {'workPackageName': 'SYNTHETIC structure'},
          },
        ],
      },
    );
    await _pump(tester, AppRole.siteManager, service);
    await tester.tap(find.text('Schedule an activity'));
    await tester.pumpAndSettle();
    final dialog = find.byType(AlertDialog);
    await tester.tap(
      find.descendant(of: dialog, matching: find.text('SYNTHETIC formwork')),
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(of: dialog, matching: find.text('SYNTHETIC rebar')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('schedule-day-2026-11-30')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('schedule-day-2026-12-01')));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<ElevatedButton>(
            find.widgetWithText(ElevatedButton, 'Schedule 2 activities'),
          )
          .onPressed,
      isNotNull,
    );
    await tester.tap(
      find.widgetWithText(ElevatedButton, 'Schedule 2 activities'),
    );
    await tester.pumpAndSettle();
    expect(service.calls, [
      'schedule:a-1:2026-11-30,2026-12-01:null',
      'schedule:a-2:2026-11-30,2026-12-01:null',
    ]);
  });

  for (final role in [AppRole.foreman, AppRole.worker]) {
    testWidgets('a ${role.name} sees assigned work read-only', (tester) async {
      final service = _FakeService(_view(entries: [_entry(executable: true)]));
      await _pump(tester, role, service);
      expect(find.text('SYNTHETIC formwork'), findsOneWidget);
      expect(find.text('Foreman: Faith Foreman'), findsOneWidget);
      expect(find.text('PPE: Helmet'), findsOneWidget);
      for (final action in [
        'Schedule an activity',
        'Issue the week',
        'Change',
        'Cancel',
        'Open this week',
        'Retry switch-over',
      ]) {
        expect(find.text(action), findsNothing, reason: action);
      }
      expect(find.text('Urgent make-safe records'), findsNothing);
    });
  }

  testWidgets('outstanding briefings are shown and never "cleared"', (
    tester,
  ) async {
    final service = _FakeService(
      _view(
        canSchedule: true,
        entries: [
          _entry(
            outstanding: ['w-1'],
            reasons: ['1 assigned people have a briefing still outstanding.'],
          ),
        ],
      ),
    );
    await _pump(tester, AppRole.siteManager, service);
    expect(find.text('Cleared for work'), findsNothing);
    expect(find.text('Not cleared'), findsOneWidget);
    expect(find.text('1 briefing(s) outstanding'), findsOneWidget);
    expect(find.text('Briefing still needed: Wanjiru Worker'), findsOneWidget);
    expect(
      find.text('1 assigned people have a briefing still outstanding.'),
      findsOneWidget,
    );
  });

  testWidgets('a stale week shows the switch-over banner, locks planning '
      'and offers the Site Manager a retry', (tester) async {
    final service = _FakeService(
      _view(
        canSchedule: true,
        onCurrentBaseline: false,
        rebase: {'status': 'failed', 'error': 'SYNTHETIC failure'},
        entries: [_entry()],
      ),
    );
    await _pump(tester, AppRole.siteManager, service);
    expect(
      find.text('This week was planned against a superseded baseline'),
      findsOneWidget,
    );
    expect(find.textContaining('SYNTHETIC failure'), findsOneWidget);
    expect(find.text('Schedule an activity'), findsNothing);
    expect(find.text('Issue the week'), findsNothing);
    expect(find.text('Change'), findsNothing);
    await tester.tap(find.text('Retry switch-over'));
    await tester.pumpAndSettle();
    expect(service.calls, ['retry:site-1']);
  });

  testWidgets('the Safety Officer sees schedules read-only and the '
      'make-safe review queue', (tester) async {
    final service = _FakeService(
      _view(
        entries: [
          _entry(kind: 'urgentMakeSafe', review: {'status': 'pendingReview'}),
        ],
      ),
      records: [
        {
          'scheduleId': 'site-1_$_week',
          'entryId': 'e-1',
          'siteId': 'site-1',
          'activityName': 'SYNTHETIC formwork',
          'days': ['2026-12-01'],
          'reason': 'SYNTHETIC loose panel',
          'review': {'status': 'pendingReview'},
        },
      ],
    );
    await _pump(tester, AppRole.safetyOfficer, service);
    expect(find.text('Schedule an activity'), findsNothing);
    expect(find.text('Cancel'), findsNothing);
    expect(find.text('Urgent make-safe records'), findsOneWidget);
    expect(find.text('Awaiting your review'), findsOneWidget);
    expect(
      find.text('Urgent make-safe · awaiting Safety Officer review'),
      findsOneWidget,
    );
    expect(find.text('Cleared for work'), findsNothing);
    expect(find.text('Review'), findsOneWidget);
  });

  testWidgets('the Admin is told schedules are not part of its role', (
    tester,
  ) async {
    final service = _FakeService(_view());
    await _pump(tester, AppRole.admin, service);
    expect(find.textContaining('not part of the system'), findsOneWidget);
    expect(find.text('SYNTHETIC formwork'), findsNothing);
  });

  group('the work schedule route', () {
    test('the Admin is redirected away', () {
      expect(
        authRedirect(
          AuthStatus.authenticated,
          AppRoutes.workSchedule,
          isPlatformAdministrator: true,
        ),
        AppRoutes.dashboard,
      );
      expect(
        systemAdministratorRoutes,
        isNot(contains(AppRoutes.workSchedule)),
      );
    });

    test('Safety Officer, Site Manager, Foreman and Worker reach it', () {
      expect(
        authRedirect(
          AuthStatus.authenticated,
          AppRoutes.workSchedule,
          isSafetyOfficer: true,
        ),
        isNull,
      );
      expect(
        authRedirect(
          AuthStatus.authenticated,
          AppRoutes.workSchedule,
          canManageOrgContent: true,
        ),
        isNull,
      );
      expect(
        authRedirect(AuthStatus.authenticated, AppRoutes.workSchedule),
        isNull,
      );
    });
  });

  test('the week view parses the server payload', () {
    final view = ScheduleWeekView.fromMap(
      _view(
        onCurrentBaseline: false,
        rebase: {'status': 'pending'},
        entries: [
          _entry(outstanding: ['w-1']),
        ],
      ),
    );
    expect(view.hasWeek, isTrue);
    expect(view.onCurrentBaseline, isFalse);
    expect(view.currentBaselineVersion, 2);
    expect(view.rebaseStatus, 'pending');
    expect(view.entries.single.clearance.executable, isFalse);
    expect(view.entries.single.clearance.outstandingBriefings, ['w-1']);
    expect(view.nameOf('w-1'), 'Wanjiru Worker');
  });

  group('P1 weekly safety review on the schedule', () {
    Map<String, Object?> reviewed(Map<String, Object?> e) => {
      ...e,
      'safetyReview': {'status': 'pending', 'openBlocking': 1},
    };

    testWidgets('the Site Manager sees the review state and can open it', (
      tester,
    ) async {
      await _pump(
        tester,
        AppRole.siteManager,
        _FakeService(_view(canSchedule: true, entries: [reviewed(_entry())])),
      );
      expect(find.text('Awaiting safety review'), findsOneWidget);
      expect(find.text('1 blocking finding(s)'), findsOneWidget);
      expect(find.text('Safety review'), findsOneWidget);
    });

    testWidgets('crews see neither the review state nor the action', (
      tester,
    ) async {
      // The server omits `safetyReview` for crews; only clearance reasons.
      await _pump(
        tester,
        AppRole.worker,
        _FakeService(
          _view(
            entries: [
              _entry(reasons: ["Awaiting the Safety Officer's safety review."]),
            ],
          ),
        ),
      );
      expect(find.text('Safety review'), findsNothing);
      expect(find.text('Awaiting safety review'), findsNothing);
      expect(
        find.text("Awaiting the Safety Officer's safety review."),
        findsOneWidget,
      );
    });
  });

  testWidgets('P1: a historical entry shows the review as not required', (
    tester,
  ) async {
    await _pump(
      tester,
      AppRole.siteManager,
      _FakeService(
        _view(
          canSchedule: true,
          entries: [
            {
              ..._entry(),
              'status': 'cancelled',
              'safetyReview': {'status': 'pending', 'applies': false},
            },
          ],
        ),
      ),
    );
    expect(
      find.text('Safety review not required (past week or not scheduled)'),
      findsOneWidget,
    );
    expect(find.text('Awaiting safety review'), findsNothing);
    // Its records stay readable.
    expect(find.text('Safety review'), findsOneWidget);
  });

  group('Kiswahili (Phase 3c)', () {
    testWidgets('the Site Manager plans in Kiswahili at 320px, large text', (
      tester,
    ) async {
      TestLocale.use(const Locale('sw'), scale: 1.3);
      final service = _FakeService(
        _view(canSchedule: true, entries: [_entry(executable: true)]),
      );
      await _pump(tester, AppRole.siteManager, service, narrow: true);
      final sw = TestLocale.sw;
      for (final label in [
        sw.wsTitle,
        sw.wsScheduleAnother,
        sw.wsIssueWeek,
        sw.wsChange,
        sw.wsCancel,
        sw.wsCleared,
        sw.wsActivitiesTitle,
        sw.wsWeekOf(_week),
      ]) {
        expect(find.text(label), findsWidgets, reason: label);
      }
      expect(find.text('Issue the week'), findsNothing);
      // Activity names and people stay as stored.
      expect(find.text('SYNTHETIC formwork'), findsWidgets);
      expect(find.text(sw.wsForeman('Faith Foreman')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the schedule dialog is translated', (tester) async {
      TestLocale.use(const Locale('sw'), scale: 1.3);
      final service = _FakeService(
        _view(canSchedule: true, entries: [_entry(executable: true)]),
      );
      await _pump(tester, AppRole.siteManager, service, narrow: true);
      final sw = TestLocale.sw;
      await tester.ensureVisible(find.text(sw.wsScheduleAnother));
      await tester.tap(find.text(sw.wsScheduleAnother));
      await tester.pumpAndSettle();
      expect(find.text(sw.sdScheduleWork), findsOneWidget);
      expect(find.text(sw.sdEntryType), findsOneWidget);
      expect(find.text(sw.sdMakeSafe), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.tap(find.text(sw.commonCancel).last);
      await tester.pumpAndSettle();
    });

    for (final role in [AppRole.foreman, AppRole.worker]) {
      testWidgets('a ${role.name} sees assigned work read-only in Kiswahili', (
        tester,
      ) async {
        TestLocale.use(const Locale('sw'), scale: 1.3);
        final service = _FakeService(
          _view(entries: [_entry(executable: true)]),
        );
        await _pump(tester, role, service, narrow: true);
        final sw = TestLocale.sw;
        expect(find.text(sw.wsSubCrew), findsOneWidget);
        expect(find.text(sw.wsPpe('Helmet')), findsOneWidget);
        for (final action in [
          sw.wsScheduleOne,
          sw.wsIssueWeek,
          sw.wsChange,
          sw.wsCancel,
        ]) {
          expect(find.text(action), findsNothing, reason: action);
        }
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('the Safety Officer sees the make-safe queue in Kiswahili', (
      tester,
    ) async {
      TestLocale.use(const Locale('sw'), scale: 1.3);
      final service = _FakeService(
        _view(
          entries: [
            _entry(kind: 'urgentMakeSafe', review: {'status': 'pendingReview'}),
          ],
        ),
        records: [
          {
            'scheduleId': 'site-1_$_week',
            'entryId': 'e-1',
            'siteId': 'site-1',
            'activityName': 'SYNTHETIC formwork',
            'days': ['2026-12-01'],
            'reason': 'SYNTHETIC loose panel',
            'review': {'status': 'pendingReview'},
          },
        ],
      );
      await _pump(tester, AppRole.safetyOfficer, service, narrow: true);
      final sw = TestLocale.sw;
      expect(find.text(sw.wsMakeSafeRecords), findsOneWidget);
      expect(find.text(sw.wsAwaitingYourReview), findsOneWidget);
      expect(find.text(sw.wsReview), findsOneWidget);
      expect(find.text(sw.wsScheduleOne), findsNothing);
      expect(find.text('SYNTHETIC loose panel'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the Admin is told in Kiswahili that schedules are not its '
        'role', (tester) async {
      TestLocale.use(const Locale('sw'), scale: 1.3);
      await _pump(tester, AppRole.admin, _FakeService(_view()), narrow: true);
      expect(find.text(TestLocale.sw.wsNotForAdmin), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
