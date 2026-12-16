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

/// R3 work schedule screen — READ-ONLY since Upgrade Phase 1 (the Site
/// Manager plans in the Weekly Planner, see weekly_planner_screen_test).
/// ALL MATERIAL IS SYNTHETIC. These tests check that no role is offered a
/// planning action here, that the Safety Officer sees "This Week on Site"
/// with no make-safe queue (G4), and that the server's clearance,
/// outstanding briefings and switch-over state are shown as given — never
/// presented as "cleared" when the server says otherwise.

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

/// Every write records itself: the read-only screen must send none.
class _FakeService extends ScheduleService {
  _FakeService(this.view);
  final Map<String, Object?> view;
  final calls = <String>[];

  @override
  Future<ScheduleWeekView> weekView(String o, String s, String w) async =>
      ScheduleWeekView.fromMap(view);

  @override
  Future<ScheduleCatalogue> catalogue(String o, String s) async {
    calls.add('catalogue');
    return ScheduleCatalogue.fromMap(const {});
  }

  @override
  Future<SiteCrews> siteCrews(String o, String s) async => const SiteCrews(
    siteId: 'site-1',
    projectId: 'p-1',
    foremen: [
      SchedulePerson(uid: 'user-1', name: 'User'),
      SchedulePerson(uid: 'f-1', name: 'Faith Foreman'),
    ],
    workers: [
      CrewWorker(uid: 'w-1', name: 'Wanjiru', primaryForemanUid: 'f-1'),
      CrewWorker(uid: 'w-2', name: 'Wekesa', primaryForemanUid: 'user-1'),
      CrewWorker(uid: 'w-3', name: 'Wairimu'),
    ],
  );

  @override
  Future<void> setForemanCrew({
    required String organizationId,
    required String siteId,
    required String foremanUid,
    required List<String> workerUids,
  }) async {
    calls.add('crew:$siteId:$foremanUid:${workerUids.join("+")}');
  }

  @override
  Future<void> setManualControls({
    required String organizationId,
    required String scheduleId,
    required String entryId,
    required String controls,
  }) async {
    calls.add('controls:$scheduleId:$entryId:$controls');
  }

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

const _planningActions = [
  'Publish week',
  'Assign Foreman',
  'Change Foreman',
  'Adjust crew',
  'Schedule work',
  'Crews',
  'Schedule an activity',
  'Schedule another activity',
  'Issue the week',
  'Change',
  'Cancel',
  'Open this week',
  'Retry switch-over',
  'Review',
];

void main() {
  test('planning any day opens the current week ("schedule it for Friday")', () {
    expect(initialScheduleWeekOf(DateTime(2026, 12, 6)), '2026-11-30');
    expect(initialScheduleWeekOf(DateTime(2026, 12, 5)), '2026-11-30');
    expect(initialScheduleWeekOf(DateTime(2026, 12, 2)), '2026-11-30');
    expect(initialScheduleWeekOf(DateTime(2026, 12, 4)), '2026-11-30');
    expect(initialScheduleWeekOf(DateTime(2026, 12, 7)), '2026-12-07');
  });

  test('"This Week on Site" opens the current week', () {
    expect(currentWeekOf(DateTime(2026, 12, 6)), '2026-11-30');
    expect(currentWeekOf(DateTime(2026, 12, 7)), '2026-12-07');
  });

  test('catalogue activities sort by natural work-package order (WP-01 '
      'first), duplicate WP-01 items both kept and adjacent', () {
    CatalogueActivity activity(String id, String wp, String name) =>
        CatalogueActivity(
          activityItemId: id,
          name: name,
          blockMessages: const [],
          requirements: ActivityRequirements(workPackageName: wp),
        );
    final activities = [
      activity('a-3', 'WP-03', 'Steel fixing'),
      activity('a-10', 'WP-10', 'Painting'),
      activity('a-1b', 'WP-01', 'Formwork'),
      activity('a-2', 'WP-02', 'Rebar'),
      activity('a-1a', 'WP-01', 'Excavation'),
    ]..sort(compareCatalogueActivities);
    expect(
      [for (final a in activities) a.activityItemId],
      ['a-1a', 'a-1b', 'a-2', 'a-3', 'a-10'],
    );
    expect(compareNatural('WP-2', 'WP-10'), isNegative);
    expect(compareNatural('WP-01', 'WP-01'), 0);
  });

  testWidgets('the week label opens a calendar date picker', (tester) async {
    await _pump(tester, AppRole.safetyOfficer, _FakeService(_view()));
    await tester.tap(find.text('Week of $_week'));
    await tester.pumpAndSettle();
    expect(find.byType(DatePickerDialog), findsOneWidget);
  });

  for (final role in [AppRole.foreman, AppRole.worker]) {
    testWidgets('a ${role.name} sees assigned work read-only', (tester) async {
      final service = _FakeService(_view(entries: [_entry(executable: true)]));
      await _pump(tester, role, service);
      expect(find.text('SYNTHETIC formwork'), findsOneWidget);
      expect(find.text('Foreman: Faith Foreman'), findsOneWidget);
      expect(find.text('PPE: Helmet'), findsOneWidget);
      expect(find.text('Cleared for work'), findsOneWidget);
      for (final action in _planningActions) {
        expect(find.text(action), findsNothing, reason: action);
      }
      expect(find.text('Urgent make-safe records'), findsNothing);
      expect(service.calls, isEmpty);
    });
  }

  testWidgets('outstanding briefings are shown and never "cleared"', (
    tester,
  ) async {
    final service = _FakeService(
      _view(
        entries: [
          _entry(
            outstanding: ['w-1'],
            reasons: ['1 assigned people have a briefing still outstanding.'],
          ),
        ],
      ),
    );
    await _pump(tester, AppRole.safetyOfficer, service);
    expect(find.text('Cleared for work'), findsNothing);
    expect(find.text('Not cleared'), findsOneWidget);
    expect(find.text('1 briefing(s) outstanding'), findsOneWidget);
    expect(find.text('Briefing still needed: Wanjiru Worker'), findsOneWidget);
    expect(
      find.text('1 assigned people have a briefing still outstanding.'),
      findsOneWidget,
    );
  });

  testWidgets('a stale week shows the switch-over banner with no retry '
      'action (the Site Manager retries from the Weekly Planner)', (
    tester,
  ) async {
    final service = _FakeService(
      _view(
        onCurrentBaseline: false,
        rebase: {'status': 'failed', 'error': 'SYNTHETIC failure'},
        entries: [_entry()],
      ),
    );
    await _pump(tester, AppRole.safetyOfficer, service);
    expect(
      find.text('This week was planned against a superseded baseline'),
      findsOneWidget,
    );
    expect(find.textContaining('SYNTHETIC failure'), findsOneWidget);
    expect(find.text('Retry switch-over'), findsNothing);
    expect(service.calls, isEmpty);
  });

  testWidgets('G4: the Safety Officer sees "This Week on Site" read-only, '
      'with no make-safe queue or review action', (tester) async {
    final service = _FakeService(
      _view(
        entries: [
          _entry(kind: 'urgentMakeSafe', review: {'status': 'pendingReview'}),
        ],
      ),
    );
    await _pump(tester, AppRole.safetyOfficer, service);
    expect(find.text('This Week on Site'), findsOneWidget);
    expect(find.text("Each site's planned work, read-only"), findsOneWidget);
    for (final action in _planningActions) {
      expect(find.text(action), findsNothing, reason: action);
    }
    expect(find.text('Urgent make-safe records'), findsNothing);
    expect(find.text('Awaiting your review'), findsNothing);
    // The make-safe entry stays visible, and never as "cleared".
    expect(find.text('Urgent make-safe'), findsOneWidget);
    expect(find.text('SYNTHETIC formwork'), findsOneWidget);
    expect(
      find.text('Make-safe reason: SYNTHETIC loose panel'),
      findsOneWidget,
    );
    expect(find.text('Cleared for work'), findsNothing);
    expect(service.calls, isEmpty);
  });

  testWidgets('a make-safe review recorded before G4 stays visible as '
      'history', (tester) async {
    await _pump(
      tester,
      AppRole.safetyOfficer,
      _FakeService(
        _view(
          entries: [
            _entry(
              kind: 'urgentMakeSafe',
              review: {'status': 'reviewed', 'outcome': 'acceptable'},
            ),
          ],
        ),
      ),
    );
    expect(find.textContaining('Urgent make-safe · reviewed'), findsOneWidget);
  });

  testWidgets('the Admin is told schedules are not part of its role', (
    tester,
  ) async {
    final service = _FakeService(_view());
    await _pump(tester, AppRole.admin, service);
    expect(find.textContaining('not part of the system'), findsOneWidget);
    expect(find.text('SYNTHETIC formwork'), findsNothing);
  });

  testWidgets('a Foreman sets their own crew, without taking another '
      "Foreman's worker", (tester) async {
    final service = _FakeService(_view());
    await _pump(tester, AppRole.foreman, service);
    await tester.tap(find.byKey(const ValueKey('my-crew')));
    await tester.pumpAndSettle();
    expect(find.text('Wanjiru'), findsNothing);
    await tester.tap(find.text('Wairimu'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save crew (2)'));
    await tester.pumpAndSettle();
    expect(service.calls.single, 'crew:site-1:user-1:w-2+w-3');
  });

  testWidgets('work outside the Safety Plan shows its controls; only the '
      'Safety Officer sets them', (tester) async {
    Map<String, Object?> manual([Map<String, Object?>? check]) => _view(
      entries: [
        {
          ..._entry(kind: 'manual'),
          'urgent': true,
          'subActivities': ['SYNTHETIC step'],
          'manualCheck': check,
        },
      ],
    );
    await _pump(
      tester,
      AppRole.worker,
      _FakeService(manual({'controls': 'SYNTHETIC gloves'})),
    );
    expect(find.text('Controls: SYNTHETIC gloves'), findsOneWidget);
    expect(find.text('Sub-activities: SYNTHETIC step'), findsOneWidget);
    expect(find.text('Urgent'), findsOneWidget);
    expect(find.text('Not in the Safety Plan'), findsOneWidget);
    expect(find.text('Change controls'), findsNothing);

    await tester.pumpWidget(const SizedBox());
    final service = _FakeService(manual());
    await _pump(tester, AppRole.safetyOfficer, service);
    expect(
      find.text('The Safety Officer has not set the controls yet'),
      findsOneWidget,
    );
    await tester.tap(find.text('Set controls'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'SYNTHETIC gloves');
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ElevatedButton, 'Save'));
    await tester.pumpAndSettle();
    expect(service.calls, ['controls:site-1_$_week:e-1:SYNTHETIC gloves']);
  });

  group('the schedule routes', () {
    test('the Admin is redirected away from every schedule route', () {
      for (final route in [
        AppRoutes.workSchedule,
        AppRoutes.thisWeekOnSite,
        AppRoutes.reviews,
      ]) {
        expect(
          authRedirect(
            AuthStatus.authenticated,
            route,
            isPlatformAdministrator: true,
          ),
          AppRoutes.dashboard,
          reason: route,
        );
        expect(systemAdministratorRoutes, isNot(contains(route)));
      }
    });

    test('G4: the Safety Officer reaches "This Week on Site" and Reviews, '
        'never the planning route', () {
      expect(
        authRedirect(
          AuthStatus.authenticated,
          AppRoutes.workSchedule,
          isSafetyOfficer: true,
        ),
        AppRoutes.dashboard,
      );
      expect(safetyOfficerRoutes, isNot(contains(AppRoutes.workSchedule)));
      for (final route in [AppRoutes.thisWeekOnSite, AppRoutes.reviews]) {
        expect(
          authRedirect(AuthStatus.authenticated, route, isSafetyOfficer: true),
          isNull,
          reason: route,
        );
      }
    });

    test('Site Manager, Foreman and Worker reach the work schedule but '
        'not the Safety Officer pages', () {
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
      for (final route in [AppRoutes.thisWeekOnSite, AppRoutes.reviews]) {
        expect(
          authRedirect(
            AuthStatus.authenticated,
            route,
            canManageOrgContent: true,
          ),
          AppRoutes.dashboard,
          reason: route,
        );
        expect(
          authRedirect(AuthStatus.authenticated, route),
          AppRoutes.dashboard,
          reason: route,
        );
      }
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

    testWidgets('the Safety Officer sees the review state and can open '
        'it', (tester) async {
      await _pump(
        tester,
        AppRole.safetyOfficer,
        _FakeService(_view(entries: [reviewed(_entry())])),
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
      AppRole.safetyOfficer,
      _FakeService(
        _view(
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
    testWidgets('the Safety Officer sees "This Week on Site" in Kiswahili '
        'at 320px, large text', (tester) async {
      TestLocale.use(const Locale('sw'), scale: 1.3);
      final service = _FakeService(
        _view(
          entries: [
            _entry(executable: true),
            _entry(id: 'e-2', kind: 'urgentMakeSafe'),
          ],
        ),
      );
      await _pump(tester, AppRole.safetyOfficer, service, narrow: true);
      final sw = TestLocale.sw;
      for (final label in [
        sw.twTitle,
        sw.twSubtitle,
        sw.wsCleared,
        sw.wpMakeSafe,
        sw.wsWeekOf(_week),
      ]) {
        expect(find.text(label), findsWidgets, reason: label);
      }
      expect(find.text('This Week on Site'), findsNothing);
      expect(find.text(sw.wsMakeSafeRecords), findsNothing);
      expect(find.text(sw.wsReview), findsNothing);
      // Activity names and people stay as stored.
      expect(find.text('SYNTHETIC formwork'), findsWidgets);
      expect(find.text(sw.wsForeman('Faith Foreman')), findsWidgets);
      expect(tester.takeException(), isNull);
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
          sw.wpPublishWeek,
          sw.wpAssignForeman,
          sw.pwTitle,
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

    testWidgets('the Admin is told in Kiswahili that schedules are not its '
        'role', (tester) async {
      TestLocale.use(const Locale('sw'), scale: 1.3);
      await _pump(tester, AppRole.admin, _FakeService(_view()), narrow: true);
      expect(find.text(TestLocale.sw.wsNotForAdmin), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
