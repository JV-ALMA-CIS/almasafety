import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:jva_safety/l10n/l10n.dart';
import 'package:provider/provider.dart';
import 'package:jva_safety/core/services/firestore_service.dart';
import 'package:jva_safety/features/incidents/data/incident_repository.dart';
import 'package:jva_safety/core/services/session_controller.dart';
import 'package:jva_safety/features/authentication/domain/account_status.dart';
import 'package:jva_safety/features/authentication/domain/app_role.dart';
import 'package:jva_safety/features/authentication/domain/membership.dart';
import 'package:jva_safety/features/authentication/domain/user_profile.dart';
import 'package:jva_safety/features/corrective_actions/data/corrective_action_repository.dart';
import 'package:jva_safety/features/daily_safety_meetings/data/daily_safety_meeting_repository.dart';
import 'package:jva_safety/features/daily_safety_meetings/data/meeting_attendance_repository.dart';
import 'package:jva_safety/features/dashboard/presentation/worker_dashboard_screen.dart';
import 'package:jva_safety/features/hazards/data/hazard_repository.dart';
import 'package:jva_safety/routing/app_routes.dart';

class _FakeSession extends SessionController {
  _FakeSession({List<String> siteIds = const []})
    : _profile = const UserProfile(
        uid: 'worker-1',
        name: 'Test Worker',
        email: 'worker@example.com',
        accountStatus: AccountStatus.active,
      ),
      _membership = Membership(
        organizationId: 'org-alpha',
        role: AppRole.worker,
        siteIds: siteIds,
        status: MembershipStatus.active,
      );

  final UserProfile _profile;
  final Membership _membership;

  @override
  UserProfile? get profile => _profile;

  @override
  String? get activeOrganizationId => 'org-alpha';

  @override
  Membership? get activeMembership => _membership;
}

void main() {
  late FakeFirebaseFirestore firestore;

  setUp(() {
    firestore = FakeFirebaseFirestore();
  });

  Widget wrap({
    List<String> siteIds = const ['site-1'],
    Locale? locale,
    double textScale = 1,
  }) {
    final firestoreService = FirestoreService(firestore: firestore);
    final router = GoRouter(
      initialLocation: AppRoutes.dashboard,
      routes: [
        GoRoute(
          path: AppRoutes.dashboard,
          builder: (context, state) => WorkerDashboardScreen(
            dailySafetyMeetingRepository: DailySafetyMeetingRepository(
              firestoreService: firestoreService,
              organizationId: 'org-alpha',
            ),
            hazardRepository: HazardRepository(
              firestoreService: firestoreService,
              organizationId: 'org-alpha',
            ),
            incidentRepository: IncidentRepository(
              firestoreService: firestoreService,
              organizationId: 'org-alpha',
            ),
            correctiveActionRepository: CorrectiveActionRepository(
              firestoreService: firestoreService,
              organizationId: 'org-alpha',
            ),
            meetingAttendanceRepositoryFor: (meetingId) =>
                MeetingAttendanceRepository(
                  firestoreService: firestoreService,
                  organizationId: 'org-alpha',
                  meetingId: meetingId,
                ),
          ),
        ),
        GoRoute(
          path: AppRoutes.briefings,
          builder: (context, state) =>
              const Scaffold(body: Text('Briefings screen')),
        ),
        GoRoute(
          path: AppRoutes.hazards,
          builder: (context, state) =>
              const Scaffold(body: Text('Hazards screen')),
        ),
        GoRoute(
          path: AppRoutes.correctiveActions,
          builder: (context, state) =>
              const Scaffold(body: Text('Corrective Actions screen')),
        ),
      ],
    );

    return ChangeNotifierProvider<SessionController>(
      create: (_) => _FakeSession(siteIds: siteIds),
      child: MaterialApp.router(
        routerConfig: router,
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
      ),
    );
  }

  Future<void> seedHazard(String id, {String status = 'reported'}) async {
    await firestore.doc('organizations/org-alpha/hazards/$id').set({
      'organizationId': 'org-alpha',
      'projectId': 'project-1',
      'siteId': 'site-1',
      'reportedByUid': 'worker-1',
      'category': 'electrical',
      'description': 'A hazard',
      'status': status,
      'createdAt': Timestamp.now(),
      'updatedAt': Timestamp.now(),
    });
  }

  Future<void> seedCorrectiveAction(String id, {String status = 'open'}) async {
    await firestore.doc('organizations/org-alpha/corrective_actions/$id').set({
      'organizationId': 'org-alpha',
      'projectId': 'project-1',
      'siteId': 'site-1',
      'meetingId': 'meeting-1',
      'concernId': null,
      'title': 'Action $id',
      'description': 'Description',
      'assignedTo': 'worker-1',
      'assignedBy': 'foreman-1',
      'dueDate': Timestamp.fromDate(DateTime(2026, 9, 1)),
      'status': status,
      'evidenceRequired': false,
      'createdAt': Timestamp.now(),
      'updatedAt': Timestamp.now(),
    });
  }

  testWidgets('renders the dashboard heading and section titles', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 1800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(wrap());
    await tester.pumpAndSettle();

    expect(find.text('Dashboard'), findsOneWidget);
    // Briefings for the worker's scheduled work replace the retired
    // standalone learning cards (2026-12-02).
    expect(find.text('My Briefings'), findsOneWidget);
    expect(find.text('Ready for Today'), findsNothing);
    expect(find.text('All My Learning'), findsNothing);
    expect(find.text("Today's Meeting"), findsOneWidget);
    await tester.scrollUntilVisible(find.text('My Safety Reports'), 200);
    expect(find.text('My Safety Reports'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('My Corrective Actions'), 200);
    expect(find.text('My Corrective Actions'), findsOneWidget);
    expect(find.text('Report a Safety Issue'), findsOneWidget);
  });

  group('PHASE 3c: in Kiswahili', () {
    testWidgets('headings, sections, counts and empty states are translated', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(800, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await seedHazard('h1');
      await seedCorrectiveAction('ca1');
      await tester.pumpWidget(wrap(locale: const Locale('sw')));
      await tester.pumpAndSettle();

      expect(find.text('Dashibodi'), findsOneWidget);
      expect(find.text('Mfanyakazi'), findsOneWidget, reason: 'role badge');
      expect(find.text('Maelekezo yangu'), findsOneWidget);
      expect(find.text('Mkutano wa leo'), findsOneWidget);
      expect(
        find.text('Hakuna mkutano uliorekodiwa katika eneo lako leo.'),
        findsOneWidget,
      );
      await tester.scrollUntilVisible(find.text('hatari iliyo wazi'), 200);
      expect(find.text('Ripoti zangu za usalama'), findsOneWidget);
      await tester.scrollUntilVisible(find.text('hatua iliyo wazi'), 200);
      expect(find.text('Hatua zangu za marekebisho'), findsOneWidget);
      // English section names are gone.
      for (final english in [
        'Dashboard',
        'My Briefings',
        "Today's Meeting",
        'My Safety Reports',
        'My Corrective Actions',
      ]) {
        expect(find.text(english), findsNothing, reason: english);
      }
    });

    testWidgets('fits a 320px phone with large text', (tester) async {
      tester.view.physicalSize = const Size(320, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await seedHazard('h1');
      await tester.pumpWidget(wrap(locale: const Locale('sw'), textScale: 1.3));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.scrollUntilVisible(find.text('hatari iliyo wazi'), 200);
      expect(tester.takeException(), isNull);
    });

    testWidgets('no assigned site: the empty state is translated', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(800, 1800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        wrap(siteIds: const [], locale: const Locale('sw')),
      );
      await tester.pumpAndSettle();
      expect(find.text('Bado hujapangiwa eneo la kazi.'), findsOneWidget);
    });

    testWidgets('English stays English with the same harness', (tester) async {
      tester.view.physicalSize = const Size(800, 1800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(wrap(locale: const Locale('en')));
      await tester.pumpAndSettle();
      expect(find.text('Dashboard'), findsOneWidget);
      expect(find.text('My Briefings'), findsOneWidget);
    });
  });

  testWidgets('My Briefings opens the briefings for scheduled work', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 1800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(wrap());
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('my-briefings')));
    await tester.pumpAndSettle();
    expect(find.text('Briefings screen'), findsOneWidget);
  });

  testWidgets('shows a message when the worker has no assigned site', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 1800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(wrap(siteIds: const []));
    await tester.pumpAndSettle();

    expect(find.text('You are not yet assigned to a site.'), findsOneWidget);
  });

  testWidgets('shows no meeting recorded when none exists today', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 1800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(wrap());
    await tester.pumpAndSettle();

    expect(
      find.text('No meeting recorded at your site today.'),
      findsOneWidget,
    );
  });

  testWidgets('shows the open hazard count from watchReportedBy', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 1800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await seedHazard('h1', status: 'reported');
    await seedHazard('h2', status: 'closed');

    await tester.pumpWidget(wrap());
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('open hazard'), 200);

    // One still open (the closed one doesn't count).
    expect(find.text('open hazard'), findsOneWidget);
    expect(find.text('1'), findsWidgets);
  });

  testWidgets('shows the open corrective action count from watchForAssignee', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 1800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await seedCorrectiveAction('ca1', status: 'open');
    await seedCorrectiveAction('ca2', status: 'completed');

    await tester.pumpWidget(wrap());
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(find.text('action open'), 200);
    expect(find.text('action open'), findsOneWidget);
  });

  testWidgets('Report a Safety Issue opens the chooser, which opens the '
      'right form', (tester) async {
    tester.view.physicalSize = const Size(800, 1800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(wrap());
    await tester.pumpAndSettle();

    await tester.tap(find.text('Report a Safety Issue'));
    await tester.pumpAndSettle();

    expect(find.text('Something COULD happen'), findsOneWidget);
    expect(find.text('Something NEARLY happened'), findsOneWidget);
    expect(find.text('Something ACTUALLY happened'), findsOneWidget);

    await tester.tap(find.text('Something COULD happen'));
    await tester.pumpAndSettle();
    expect(find.text('Report a Hazard'), findsAtLeastNWidgets(1));
  });
}
