import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:jva_safety/core/errors/app_exception.dart';
import 'package:jva_safety/core/services/firestore_service.dart';
import 'package:jva_safety/core/services/session_controller.dart';
import 'package:jva_safety/features/authentication/domain/account_status.dart';
import 'package:jva_safety/features/authentication/domain/app_role.dart';
import 'package:jva_safety/features/authentication/domain/membership.dart';
import 'package:jva_safety/features/authentication/domain/user_profile.dart';
import 'package:jva_safety/features/corrective_actions/data/corrective_action_repository.dart';
import 'package:jva_safety/features/dashboard/presentation/safety_officer_dashboard_screen.dart';
import 'package:jva_safety/features/hazards/data/hazard_repository.dart';
import 'package:jva_safety/features/incidents/data/incident_repository.dart';
import 'package:jva_safety/features/organizations/data/site_repository.dart';
import 'package:jva_safety/features/safety_alerts/data/safety_alert_repository.dart';
import 'package:jva_safety/features/safety_plans/data/safety_plan_service.dart';
import 'package:jva_safety/features/safety_plans/domain/safety_plan_models.dart';
import 'package:jva_safety/features/stop_work/data/stop_work_repository.dart';
import 'package:jva_safety/features/work_schedule/data/safety_review_service.dart';
import 'package:jva_safety/features/work_schedule/domain/safety_review_models.dart';
import 'package:jva_safety/features/work_schedule/presentation/reviews_inbox_screen.dart';
import 'package:jva_safety/routing/app_routes.dart';

import '../../helpers/test_locale.dart';

/// UPGRADE PHASE 1 — the Safety Officer's dashboard puts her work in
/// priority order: Safety Plan Reviews first, then Crew Briefings, the
/// Reviews inbox and "This Week on Site", then the existing oversight.
/// ALL MATERIAL IS SYNTHETIC. It offers no adopt, publish or schedule
/// action: those stay with the Admin and the Site Manager.

const _org = 'org-alpha';

PlanVersionSummary _version(
  String id,
  int number,
  int unverified, {
  List<String> notes = const [],
}) => PlanVersionSummary(
  advisoryNotes: notes.length,
  advisoryNoteTexts: notes,
  planId: 'plan-$id',
  versionId: 'v-$id',
  versionNumber: number,
  planTitle: 'SYNTHETIC plan $id',
  status: PlanVersionStatus.inReview,
  isAmendment: false,
  activeItems: 10,
  unverifiedItems: unverified,
  disputedItems: 0,
  outdatedItems: 0,
  openIssues: 0,
  documents: 1,
  awaitingImpactDetermination: false,
  approvalEvidenceRecorded: false,
  reviewBlockers: const [],
  publishBlockers: const [],
);

ReviewQueueItem _weekly(String id) => ReviewQueueItem.fromMap({
  'scheduleId': 'site-1_2026-11-30',
  'entryId': id,
  'siteName': 'SYNTHETIC Site One',
  'weekStart': '2026-11-30',
  'activityName': 'SYNTHETIC activity $id',
  'days': ['2026-12-01'],
  'reviewStatus': 'pending',
  'openBlocking': id == 'e-1' ? 1 : 0,
});

class _FakePlans extends SafetyPlanService {
  _FakePlans(this.waiting, {this.fails = false});
  final List<PlanVersionSummary> waiting;
  final bool fails;

  @override
  Future<List<PlanVersionSummary>> reviewQueue(String organizationId) async {
    if (fails) throw const DataException('SYNTHETIC failure');
    return waiting;
  }
}

class _FakeReviews extends SafetyReviewService {
  _FakeReviews(this.items);
  final List<ReviewQueueItem> items;

  @override
  Future<List<ReviewQueueItem>> queue(
    String org, {
    bool includeReviewed = false,
  }) async => items;
}

class _Session extends SessionController {
  @override
  UserProfile? get profile => const UserProfile(
    uid: 'so-1',
    name: 'Sara Officer',
    email: 'so@example.com',
    accountStatus: AccountStatus.active,
  );

  @override
  String? get activeOrganizationId => _org;

  @override
  Membership? get activeMembership => const Membership(
    organizationId: _org,
    role: AppRole.safetyOfficer,
    status: MembershipStatus.active,
  );
}

Future<GoRouter> _pump(
  WidgetTester tester, {
  List<PlanVersionSummary> waiting = const [],
  bool plansFail = false,
  List<ReviewQueueItem> weekly = const [],
  bool narrow = false,
}) async {
  if (narrow) {
    TestLocale.narrowPhone(tester, height: 3200);
  } else {
    tester.view.physicalSize = const Size(1200, 3200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
  }
  final firestore = FirestoreService(firestore: FakeFirebaseFirestore());
  Widget page(String name) => Scaffold(body: Text('PAGE $name'));
  final router = GoRouter(
    initialLocation: AppRoutes.dashboard,
    routes: [
      GoRoute(
        path: AppRoutes.dashboard,
        builder: (_, _) => Scaffold(
          body: SafetyOfficerDashboardScreen(
            membershipStatus: MembershipStatus.active,
            organizationId: _org,
            userName: 'Sara Officer',
            hazardRepository: HazardRepository(
              firestoreService: firestore,
              organizationId: _org,
            ),
            incidentRepository: IncidentRepository(
              firestoreService: firestore,
              organizationId: _org,
            ),
            correctiveActionRepository: CorrectiveActionRepository(
              firestoreService: firestore,
              organizationId: _org,
            ),
            safetyAlertRepository: SafetyAlertRepository(
              firestoreService: firestore,
              organizationId: _org,
            ),
            stopWorkRepository: StopWorkRepository(
              firestoreService: firestore,
              organizationId: _org,
            ),
            siteRepository: SiteRepository(
              firestoreService: firestore,
              organizationId: _org,
            ),
            safetyPlanService: _FakePlans(waiting, fails: plansFail),
            safetyReviewService: _FakeReviews(weekly),
          ),
        ),
      ),
      for (final route in [
        AppRoutes.safetyPlans,
        AppRoutes.safetyPlanVersion,
        AppRoutes.briefings,
        AppRoutes.reviews,
        AppRoutes.thisWeekOnSite,
      ])
        GoRoute(path: route, builder: (_, _) => page(route)),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(
    MaterialApp.router(
      routerConfig: router,
      locale: TestLocale.locale,
      supportedLocales: TestLocale.supported,
      localizationsDelegates: TestLocale.delegates,
      builder: TestLocale.builder,
    ),
  );
  await tester.pumpAndSettle();
  return router;
}

double _top(WidgetTester tester, Key key) =>
    tester.getTopLeft(find.byKey(key)).dy;

void main() {
  testWidgets('advisory notes come first on the plan review card', (
    tester,
  ) async {
    await _pump(
      tester,
      waiting: [
        _version('a', 1, 4, notes: ['SYNTHETIC two wardens or four?']),
      ],
    );
    expect(find.text('SYNTHETIC two wardens or four?'), findsOneWidget);
    expect(
      find.textContaining('1 advisory note(s) need your decision first'),
      findsOneWidget,
    );
    expect(find.text('Decide the notes'), findsOneWidget);
  });

  testWidgets('her work is in priority order: Safety Plan Reviews, Crew '
      'Briefings, Reviews, This Week on Site, then the oversight', (
    tester,
  ) async {
    await _pump(
      tester,
      waiting: [_version('a', 2, 5), _version('b', 1, 0)],
      weekly: [_weekly('e-1'), _weekly('e-2'), _weekly('e-3')],
    );
    final order = [
      _top(tester, const ValueKey('so-plan-reviews')),
      _top(tester, const ValueKey('so-crew-briefings')),
      _top(tester, const ValueKey('so-reviews')),
      _top(tester, const ValueKey('so-this-week')),
      tester.getTopLeft(find.text('Safety overview')).dy,
    ];
    expect(order, [...order]..sort());
    expect(find.text('Safety Plan Reviews'), findsOneWidget);
    expect(find.text('2 waiting'), findsOneWidget);
    expect(
      find.text('SYNTHETIC plan a · v2 · 5 items to verify'),
      findsOneWidget,
    );
    expect(
      find.text('SYNTHETIC plan b · v1 · nothing to verify'),
      findsOneWidget,
    );
    expect(find.text('3 weekly reviews waiting'), findsOneWidget);
    expect(find.text('This Week on Site'), findsOneWidget);
    // She verifies; she never adopts, publishes or schedules.
    for (final action in [
      'Adopt',
      'Publish',
      'Publish week',
      'Publish baseline',
      'Weekly Planner',
      'Schedules & Make-safe',
    ]) {
      expect(find.text(action), findsNothing, reason: action);
    }
  });

  testWidgets('with several versions waiting, the card opens the review '
      'list', (tester) async {
    final router = await _pump(
      tester,
      waiting: [_version('a', 2, 5), _version('b', 1, 3)],
    );
    expect(find.text('Review now'), findsNothing);
    await tester.tap(find.text('Open Safety Plan Reviews'));
    await tester.pumpAndSettle();
    expect(
      router.routerDelegate.currentConfiguration.uri.path,
      AppRoutes.safetyPlans,
    );
  });

  testWidgets('with one version waiting, "Review now" opens its extracted '
      'information directly', (tester) async {
    final router = await _pump(tester, waiting: [_version('a', 3, 4)]);
    expect(find.text('1 waiting'), findsOneWidget);
    await tester.tap(find.text('Review now'));
    await tester.pumpAndSettle();
    final uri = router.routerDelegate.currentConfiguration.uri;
    expect(uri.path, AppRoutes.safetyPlanVersion);
    expect(uri.queryParameters, {
      'org': _org,
      'plan': 'plan-a',
      'version': 'v-a',
    });
  });

  testWidgets('nothing waiting, or a failed load, is said plainly', (
    tester,
  ) async {
    await _pump(tester);
    expect(find.text('Nothing waiting'), findsWidgets);
    expect(
      find.text('No Safety Plan is waiting for your review.'),
      findsOneWidget,
    );
    expect(find.text('Open Safety Plan Reviews'), findsOneWidget);
  });

  testWidgets('a failed Safety Plan review load is not shown as "nothing '
      'waiting"', (tester) async {
    await _pump(tester, plansFail: true);
    expect(
      find.text('Could not load the Safety Plan reviews. Please try again.'),
      findsOneWidget,
    );
    expect(
      find.text('No Safety Plan is waiting for your review.'),
      findsNothing,
    );
  });

  testWidgets('each priority tile opens its page', (tester) async {
    for (final (key, route) in [
      ('so-crew-briefings', AppRoutes.briefings),
      ('so-reviews', AppRoutes.reviews),
      ('so-this-week', AppRoutes.thisWeekOnSite),
    ]) {
      final router = await _pump(tester);
      await tester.tap(find.byKey(ValueKey(key)));
      await tester.pumpAndSettle();
      expect(
        router.routerDelegate.currentConfiguration.uri.path,
        route,
        reason: key,
      );
    }
  });

  testWidgets('Kiswahili at 320px with large text', (tester) async {
    TestLocale.use(const Locale('sw'), scale: 1.3);
    await _pump(
      tester,
      waiting: [_version('a', 2, 5)],
      weekly: [_weekly('e-1')],
      narrow: true,
    );
    final sw = TestLocale.sw;
    for (final label in [
      sw.navSafetyPlanReviews,
      sw.dashSoPlanReviewsWaiting(1),
      sw.dashSoPlanReviewItem(5, 'SYNTHETIC plan a', 2),
      sw.dashSoPlanReviewOpen,
      sw.navCrewBriefings,
      sw.navReviews,
      sw.dashSoReviewsWaiting(1),
      sw.navThisWeekOnSite,
    ]) {
      expect(find.text(label), findsWidgets, reason: label);
    }
    expect(find.text('Review now'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  group('the Reviews inbox', () {
    Future<void> pumpInbox(
      WidgetTester tester,
      List<ReviewQueueItem> items,
    ) async {
      TestLocale.narrowPhone(tester, height: 2400);
      await tester.pumpWidget(
        ChangeNotifierProvider<SessionController>.value(
          value: _Session(),
          child: MaterialApp(
            locale: TestLocale.locale,
            supportedLocales: TestLocale.supported,
            localizationsDelegates: TestLocale.delegates,
            builder: TestLocale.builder,
            home: Scaffold(
              body: ReviewsInboxScreen(service: _FakeReviews(items)),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('lists the weekly safety reviews waiting for her', (
      tester,
    ) async {
      await pumpInbox(tester, [_weekly('e-1'), _weekly('e-2')]);
      expect(find.text('Reviews'), findsOneWidget);
      expect(find.text('Weekly safety review'), findsOneWidget);
      expect(find.text('SYNTHETIC activity e-1'), findsOneWidget);
      expect(find.text('SYNTHETIC activity e-2'), findsOneWidget);
      // The inbox reviews; it never schedules or publishes.
      expect(find.text('Publish week'), findsNothing);
      expect(find.text('Assign Foreman'), findsNothing);
    });

    testWidgets('says so when nothing waits, in Kiswahili', (tester) async {
      TestLocale.use(const Locale('sw'), scale: 1.3);
      await pumpInbox(tester, const []);
      final sw = TestLocale.sw;
      expect(find.text(sw.inboxTitle), findsOneWidget);
      expect(find.text(sw.inboxSubtitle), findsOneWidget);
      expect(find.text(sw.srNothingAwaits), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
