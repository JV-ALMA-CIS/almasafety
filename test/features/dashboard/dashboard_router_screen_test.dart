import 'package:jva_safety/l10n/l10n.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:jva_safety/core/services/firestore_service.dart';
import 'package:jva_safety/features/incidents/data/incident_repository.dart';
import 'package:jva_safety/core/services/session_controller.dart';
import 'package:jva_safety/features/analytics/data/analytics_repository.dart';
import 'package:jva_safety/features/authentication/data/account_approval_service.dart';
import 'package:jva_safety/features/authentication/domain/account_status.dart';
import 'package:jva_safety/features/authentication/domain/app_role.dart';
import 'package:jva_safety/features/authentication/domain/membership.dart';
import 'package:jva_safety/features/authentication/domain/organization_user.dart';
import 'package:jva_safety/features/authentication/domain/user_profile.dart';
import 'package:jva_safety/features/corrective_actions/data/corrective_action_repository.dart';
import 'package:jva_safety/features/daily_safety_meetings/data/daily_safety_meeting_repository.dart';
import 'package:jva_safety/features/daily_safety_meetings/data/meeting_attendance_repository.dart';
import 'package:jva_safety/features/dashboard/presentation/dashboard_router_screen.dart';
import 'package:jva_safety/features/hazards/data/hazard_repository.dart';
import 'package:jva_safety/features/organizations/data/organization_repository.dart';
import 'package:jva_safety/features/organizations/data/project_repository.dart';
import 'package:jva_safety/features/organizations/data/site_repository.dart';
import 'package:jva_safety/features/safety_alerts/data/safety_alert_repository.dart';
import 'package:jva_safety/features/stop_work/data/stop_work_repository.dart';

class _FakeSession extends SessionController {
  _FakeSession({
    required AppRole? role,
    String? organizationId,
    MembershipStatus membershipStatus = MembershipStatus.active,
  }) : _profile = UserProfile(
         uid: 'uid-1',
         name: 'Test User',
         email: 'user@example.com',
         accountStatus: AccountStatus.active,
         platformRole: role == AppRole.admin ? role : null,
       ),
       _membership =
           role == null || role == AppRole.admin || organizationId == null
           ? null
           : Membership(
               organizationId: organizationId,
               role: role,
               status: membershipStatus,
             );

  final UserProfile _profile;
  final Membership? _membership;

  @override
  UserProfile? get profile => _profile;

  @override
  String? get activeOrganizationId => _membership?.organizationId;

  @override
  Membership? get activeMembership => _membership;

  @override
  bool get membershipsLoaded => true;
}

class _FakeApprovalService extends AccountApprovalService {
  @override
  Future<List<OrganizationUser>> listUsers({
    AccountStatus status = AccountStatus.active,
    String? organizationId,
  }) async => const [];
}

void main() {
  late FakeFirebaseFirestore firestore;

  setUp(() {
    firestore = FakeFirebaseFirestore();
  });

  Future<void> seedOrg(String id) async {
    await firestore.doc('organizations/$id').set({
      'name': 'Org $id',
      'code': 'CODE-$id',
      'status': 'active',
      'createdAt': Timestamp.now(),
      'updatedAt': Timestamp.now(),
    });
  }

  Widget wrap({
    required AppRole? role,
    String? organizationId,
    MembershipStatus membershipStatus = MembershipStatus.active,
    Locale? locale,
    double textScale = 1,
  }) {
    final resolvedOrganizationId = organizationId ?? 'org-alpha';
    final firestoreService = FirestoreService(firestore: firestore);
    return ChangeNotifierProvider<SessionController>(
      create: (_) => _FakeSession(
        role: role,
        organizationId: organizationId,
        membershipStatus: membershipStatus,
      ),
      child: MaterialApp(
        // PHASE 3c: null keeps the original English-only harness.
        locale: locale,
        supportedLocales: locale == null
            ? const [Locale('en', 'US')]
            : AppLocalizations.supportedLocales,
        localizationsDelegates: locale == null
            ? null
            : appLocalizationsDelegates,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: Scaffold(
          body: DashboardRouterScreen(
            dailySafetyMeetingRepository: DailySafetyMeetingRepository(
              firestoreService: firestoreService,
              organizationId: resolvedOrganizationId,
            ),
            hazardRepository: HazardRepository(
              firestoreService: firestoreService,
              organizationId: resolvedOrganizationId,
            ),
            incidentRepository: IncidentRepository(
              firestoreService: firestoreService,
              organizationId: resolvedOrganizationId,
            ),
            correctiveActionRepository: CorrectiveActionRepository(
              firestoreService: firestoreService,
              organizationId: resolvedOrganizationId,
            ),
            meetingAttendanceRepositoryFor: (meetingId) =>
                MeetingAttendanceRepository(
                  firestoreService: firestoreService,
                  organizationId: resolvedOrganizationId,
                  meetingId: meetingId,
                ),
            analyticsRepository: AnalyticsRepository(
              firestoreService: firestoreService,
              organizationId: resolvedOrganizationId,
              accountApprovalService: _FakeApprovalService(),
            ),
            siteRepository: SiteRepository(
              firestoreService: firestoreService,
              organizationId: resolvedOrganizationId,
            ),
            projectRepository: ProjectRepository(
              firestoreService: firestoreService,
              organizationId: resolvedOrganizationId,
            ),
            organizationRepository: OrganizationRepository(
              firestoreService: firestoreService,
            ),
            safetyAlertRepository: SafetyAlertRepository(
              firestoreService: firestoreService,
              organizationId: resolvedOrganizationId,
            ),
            stopWorkRepository: StopWorkRepository(
              firestoreService: firestoreService,
              organizationId: resolvedOrganizationId,
            ),
          ),
        ),
      ),
    );
  }

  testWidgets('a worker sees the worker dashboard', (tester) async {
    await tester.pumpWidget(
      wrap(role: AppRole.worker, organizationId: 'org-alpha'),
    );
    await tester.pumpAndSettle();

    // WorkerDashboardScreen's own section titles — see
    // worker_dashboard_screen_test.dart for its full content coverage.
    expect(find.text('My Briefings'), findsOneWidget);
    expect(find.text("Today's Meeting"), findsOneWidget);
  });

  testWidgets('a foreman sees the foreman dashboard', (tester) async {
    await tester.pumpWidget(
      wrap(role: AppRole.foreman, organizationId: 'org-alpha'),
    );
    await tester.pumpAndSettle();

    // ForemanDashboardScreen's own "no site assigned" message — this
    // fake session carries no siteIds, which is enough to prove the
    // foreman-specific body (not worker/site manager/admin) rendered. See
    // foreman_dashboard_screen_test.dart for its full content coverage.
    expect(
      find.text('You have not been assigned to a site yet.'),
      findsOneWidget,
    );
  });

  testWidgets('a site manager sees the site manager dashboard', (tester) async {
    await tester.pumpWidget(
      wrap(role: AppRole.siteManager, organizationId: 'org-alpha'),
    );
    await tester.pumpAndSettle();

    // SiteManagerDashboardScreen's own section titles — see
    // site_manager_dashboard_screen_test.dart for its full content
    // coverage.
    expect(find.text('Site KPIs'), findsOneWidget);
  });

  testWidgets('R1: the system-only Admin sees system administration only — '
      'no safety data', (tester) async {
    await seedOrg('org-alpha');
    await firestore.doc('organizations/org-alpha/hazards/h1').set({
      'organizationId': 'org-alpha',
      'siteId': 'site-1',
      'category': 'electrical',
      'description': 'Exposed wire',
      'status': 'reported',
      'createdAt': Timestamp.now(),
    });

    await tester.pumpWidget(wrap(role: AppRole.admin, organizationId: null));
    await tester.pumpAndSettle();

    expect(find.text('System administration'), findsOneWidget);
    expect(find.text('Pending Approvals'), findsOneWidget);
    expect(find.text('Projects & Sites'), findsOneWidget);
    // None of the safety dashboards' content.
    expect(find.text('Organization KPIs'), findsNothing);
    expect(find.text("What's Due"), findsNothing);
    expect(find.text('Site KPIs'), findsNothing);
    expect(find.textContaining('Exposed wire'), findsNothing);
    expect(find.textContaining('Hazard'), findsNothing);
  });

  testWidgets(
    'a signed-in user with no membership yet sees an explanatory message, '
    'not a crash',
    (tester) async {
      await tester.pumpWidget(wrap(role: null, organizationId: null));
      await tester.pumpAndSettle();

      expect(find.textContaining('Your dashboard will appear'), findsOneWidget);
    },
  );

  testWidgets('an active Safety Officer sees the Phase 2 read-only overview '
      '— live counts that open the oversight screens — and no other role '
      'dashboard', (tester) async {
    tester.view.physicalSize = const Size(1200, 2600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await firestore.doc('organizations/org-alpha/hazards/h1').set({
      'organizationId': 'org-alpha',
      'projectId': 'project-1',
      'siteId': 'site-1',
      'reportedByUid': 'worker-1',
      'category': 'electrical',
      'description': 'Exposed wire',
      'status': 'reported',
      'createdAt': Timestamp.now(),
    });

    await tester.pumpWidget(
      wrap(role: AppRole.safetyOfficer, organizationId: 'org-alpha'),
    );
    await tester.pumpAndSettle();

    expect(find.text('Safety overview'), findsOneWidget);
    for (final label in [
      'open hazards',
      'open incidents',
      'open corrective actions',
      'overdue actions',
      'awaiting verification',
      'active alerts',
    ]) {
      expect(find.text(label), findsOneWidget, reason: label);
    }
    expect(find.text("Today's Pre-Start"), findsOneWidget);
    expect(find.text('Browse every JV project and site'), findsOneWidget);
    expect(find.text('Safety Officer'), findsWidgets); // the role badge
    // None of the other roles' dashboards rendered.
    expect(find.text('Site KPIs'), findsNothing);
    expect(find.text('Organization KPIs'), findsNothing);
    expect(find.text('Ready for Today'), findsNothing);
  });

  testWidgets('a suspended Safety Officer is not treated as active', (
    tester,
  ) async {
    await tester.pumpWidget(
      wrap(
        role: AppRole.safetyOfficer,
        organizationId: 'org-alpha',
        membershipStatus: MembershipStatus.suspended,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('currently suspended'), findsOneWidget);
    expect(find.text('Safety overview'), findsNothing);
    expect(find.text('open hazards'), findsNothing);
  });

  group('PHASE 3c: every role dashboard in Kiswahili', () {
    final sw = lookupAppLocalizations(const Locale('sw'));

    testWidgets('Worker', (tester) async {
      await tester.pumpWidget(
        wrap(
          role: AppRole.worker,
          organizationId: 'org-alpha',
          locale: const Locale('sw'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text(sw.dashMyBriefings), findsOneWidget);
      await tester.scrollUntilVisible(find.text(sw.dashTodaysMeeting), 200);
      expect(find.text(sw.dashTodaysMeeting), findsOneWidget);
      expect(find.text('My Briefings'), findsNothing);
    });

    testWidgets('Foreman', (tester) async {
      await tester.pumpWidget(
        wrap(
          role: AppRole.foreman,
          organizationId: 'org-alpha',
          locale: const Locale('sw'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text(sw.dashNoSite), findsOneWidget);
    });

    testWidgets('Site Manager', (tester) async {
      await tester.pumpWidget(
        wrap(
          role: AppRole.siteManager,
          organizationId: 'org-alpha',
          locale: const Locale('sw'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text(sw.dashSiteKpis), findsOneWidget);
    });

    testWidgets('Safety Officer, on a 320px phone with large text', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        wrap(
          role: AppRole.safetyOfficer,
          organizationId: 'org-alpha',
          locale: const Locale('sw'),
          textScale: 1.3,
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text(sw.roleSafetyOfficer), findsWidgets);
      await tester.scrollUntilVisible(find.text(sw.dashSafetyOverview), 200);
      expect(find.text(sw.dashSafetyOverview), findsOneWidget);
      for (final label in [
        sw.dashKpiOpenHazards,
        sw.dashKpiOpenIncidents,
        sw.dashKpiOpenCorrectiveActions,
        sw.dashKpiOverdueActions,
        sw.dashKpiAwaitingVerification,
        sw.dashKpiActiveAlerts,
        sw.dashTodaysPreStart,
      ]) {
        await tester.scrollUntilVisible(find.text(label), 200);
        expect(find.text(label), findsOneWidget, reason: label);
        expect(tester.takeException(), isNull, reason: label);
      }
      expect(find.text('Safety overview'), findsNothing);
    });

    testWidgets('a suspended Safety Officer', (tester) async {
      await tester.pumpWidget(
        wrap(
          role: AppRole.safetyOfficer,
          organizationId: 'org-alpha',
          membershipStatus: MembershipStatus.suspended,
          locale: const Locale('sw'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text(sw.dashSoSuspended), findsOneWidget);
    });

    testWidgets('Admin, on a 320px phone with large text', (tester) async {
      tester.view.physicalSize = const Size(320, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await seedOrg('org-alpha');
      await tester.pumpWidget(
        wrap(
          role: AppRole.admin,
          organizationId: null,
          locale: const Locale('sw'),
          textScale: 1.3,
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      for (final label in [
        sw.dashSystemAdministration,
        sw.dashPendingApprovals,
        sw.dashUsers,
        sw.dashProjectsAndSites,
      ]) {
        await tester.scrollUntilVisible(find.text(label), 200);
        expect(find.text(label), findsOneWidget, reason: label);
        expect(tester.takeException(), isNull, reason: label);
      }
    });

    testWidgets('no organization yet', (tester) async {
      await tester.pumpWidget(
        wrap(role: null, organizationId: null, locale: const Locale('sw')),
      );
      await tester.pumpAndSettle();
      expect(find.text(sw.dashNoOrganizationYet), findsOneWidget);
    });
  });
}
