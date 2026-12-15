import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:jva_safety/core/services/firestore_service.dart';
import 'package:jva_safety/core/widgets/choice_list.dart';
import 'package:jva_safety/core/services/session_controller.dart';
import 'package:jva_safety/features/activities/data/activity_repository.dart';
import 'package:jva_safety/features/authentication/domain/account_status.dart';
import 'package:jva_safety/features/authentication/domain/app_role.dart';
import 'package:jva_safety/features/authentication/domain/membership.dart';
import 'package:jva_safety/features/authentication/domain/user_profile.dart';
import 'package:jva_safety/features/organizations/data/organization_repository.dart';
import 'package:jva_safety/features/organizations/data/project_repository.dart';
import 'package:jva_safety/features/organizations/domain/organization_record_status.dart';
import 'package:jva_safety/features/safety_meeting_points/data/safety_meeting_point_admin_service.dart';
import 'package:jva_safety/features/safety_meeting_points/data/safety_meeting_point_repository.dart';
import 'package:jva_safety/features/safety_meeting_points/presentation/my_safety_meeting_points_screen.dart';
import 'package:jva_safety/features/safety_meeting_points/presentation/safety_meeting_points_screen.dart';

import '../../helpers/test_locale.dart';

/// A fake admin service, subclassing the real one rather than mocking — the
/// repo's established pattern (see organizations_screen_test.dart's
/// `_FakeAdminService`).
class _FakeAdminService extends SafetyMeetingPointAdminService {
  final List<
    ({
      String organizationId,
      String title,
      String category,
      List<String> applicableActivities,
    })
  >
  createCalls = [];

  @override
  Future<String> createSafetyMeetingPoint({
    required String organizationId,
    required String title,
    required String category,
    String? description,
    List<String> applicableActivities = const [],
    List<String> applicableRisks = const [],
    OrganizationRecordStatus status = OrganizationRecordStatus.active,
  }) async {
    createCalls.add((
      organizationId: organizationId,
      title: title,
      category: category,
      applicableActivities: applicableActivities,
    ));
    return 'new-point-id';
  }
}

class _FakeSession extends SessionController {
  _FakeSession({
    required AppRole? role,
    this._organizationId = 'org-alpha',
    this.membership,
  }) : _profile = UserProfile(
         uid: 'admin-uid',
         name: 'Admin',
         email: 'admin@example.com',
         accountStatus: AccountStatus.active,
         platformRole: role,
       );

  final UserProfile _profile;
  final String? _organizationId;
  final Membership? membership;

  @override
  UserProfile? get profile => _profile;

  @override
  String? get activeOrganizationId => _organizationId;

  @override
  Membership? membershipFor(String organizationId) =>
      membership?.organizationId == organizationId ? membership : null;
}

void main() {
  late FakeFirebaseFirestore firestore;

  setUp(() {
    firestore = FakeFirebaseFirestore();
  });

  Future<void> seedActivity(String id, {String name = 'Roofing'}) async {
    await firestore.doc('organizations/org-alpha/activities/$id').set({
      'organizationId': 'org-alpha',
      'projectId': 'project-1',
      'siteId': 'site-1',
      'name': name,
      'code': 'CODE-$id',
      'status': 'active',
      'createdAt': Timestamp.now(),
      'updatedAt': Timestamp.now(),
    });
  }

  Widget wrap(_FakeAdminService adminService, {AppRole? role = AppRole.admin}) {
    return ChangeNotifierProvider<SessionController>(
      // The Safety Meeting Point library is admin-only (PROJECT_CONTEXT.md
      // §4, §12) — deliberately not delegated to Site Managers.
      create: (_) => _FakeSession(role: role),
      child: MaterialApp(
        locale: TestLocale.locale,
        supportedLocales: TestLocale.supported,
        localizationsDelegates: TestLocale.delegates,
        builder: TestLocale.builder,
        home: Scaffold(
          body: SafetyMeetingPointsScreen(
            organizationId: 'org-alpha',
            repository: SafetyMeetingPointRepository(
              firestoreService: FirestoreService(firestore: firestore),
              organizationId: 'org-alpha',
            ),
            activityRepository: ActivityRepository(
              firestoreService: FirestoreService(firestore: firestore),
              organizationId: 'org-alpha',
            ),
            projectRepository: ProjectRepository(
              firestoreService: FirestoreService(firestore: firestore),
              organizationId: 'org-alpha',
            ),
            adminService: adminService,
          ),
        ),
      ),
    );
  }

  group('SafetyMeetingPointsScreen (create dialog)', () {
    testWidgets('opens without a rendering exception', (tester) async {
      await tester.pumpWidget(wrap(_FakeAdminService()));
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Add meeting point'));
      await tester.pumpAndSettle();

      // A regression test for a bug where the dialog's content
      // (SingleChildScrollView with no bounding width) threw
      // "BoxConstraints forces an infinite width" and silently swallowed
      // the Create tap. No exception should be recorded by the test
      // framework, and the dialog's fields must actually be visible.
      expect(tester.takeException(), isNull);
      expect(find.widgetWithText(TextFormField, 'Title'), findsOneWidget);
      expect(find.widgetWithText(TextFormField, 'Category'), findsOneWidget);
    });

    testWidgets('creating with valid input calls the admin service and '
        'closes the dialog', (tester) async {
      final service = _FakeAdminService();

      await tester.pumpWidget(wrap(service));
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Add meeting point'));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.widgetWithText(TextFormField, 'Title'),
        'Working at Height',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Category'),
        'Safety',
      );
      await tester.tap(find.widgetWithText(ElevatedButton, 'Create'));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(service.createCalls, hasLength(1));
      expect(service.createCalls.single.organizationId, 'org-alpha');
      expect(service.createCalls.single.title, 'Working at Height');
      expect(service.createCalls.single.category, 'Safety');
      // The dialog is gone after a successful create.
      expect(find.text('Add Meeting Point'), findsNothing);
    });

    testWidgets('cannot submit without a title or category', (tester) async {
      final service = _FakeAdminService();

      await tester.pumpWidget(wrap(service));
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Add meeting point'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ElevatedButton, 'Create'));
      await tester.pumpAndSettle();

      expect(service.createCalls, isEmpty);
      expect(find.text('A title is required.'), findsOneWidget);
      expect(find.text('A category is required.'), findsOneWidget);
    });

    testWidgets(
      'the Applicable activities field is a picker of real activities, '
      'not free text — a regression test for recommendations silently '
      'never matching a typed activity name',
      (tester) async {
        await seedActivity('activity-1', name: 'Roofing');
        final service = _FakeAdminService();

        await tester.pumpWidget(wrap(service));
        await tester.pumpAndSettle();

        await tester.tap(find.byTooltip('Add meeting point'));
        await tester.pumpAndSettle();

        // The activity is offered by name, not as a free-text field the
        // administrator could mistype or enter a name into instead of an
        // id.
        expect(find.text('Applicable activities'), findsOneWidget);
        expect(find.text('Roofing'), findsOneWidget);
        expect(
          find.widgetWithText(TextFormField, 'Applicable activities'),
          findsNothing,
        );

        await tester.enterText(
          find.widgetWithText(TextFormField, 'Title'),
          'Working at Height',
        );
        await tester.enterText(
          find.widgetWithText(TextFormField, 'Category'),
          'Safety',
        );
        // The form is a full page now — bring the activity into view.
        final activity = find.widgetWithText(ChoiceTile, 'Roofing');
        await tester.ensureVisible(activity);
        await tester.pumpAndSettle();
        await tester.tap(activity);
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(ElevatedButton, 'Create'));
        await tester.pumpAndSettle();

        expect(service.createCalls, hasLength(1));
        // The stored value is the activity's real Firestore document id
        // ("activity-1"), never the typed/displayed name ("Roofing") — this
        // is exactly what `DailySafetyMeetingScreen`'s recommendation
        // matching (`applicableActivities.any(activityIds.contains)`)
        // requires to ever recommend this point for a Roofing meeting.
        expect(service.createCalls.single.applicableActivities, ['activity-1']);
      },
    );
  });

  group('SafetyMeetingPointsScreen (list)', () {
    testWidgets(
      'the card shows a linked activity by name, not its raw document id',
      (tester) async {
        await seedActivity('activity-1', name: 'Roofing');
        await firestore
            .doc('organizations/org-alpha/safety_meeting_points/point-1')
            .set({
              'organizationId': 'org-alpha',
              'title': 'Working at Height',
              'category': 'Safety',
              'status': 'active',
              'applicableActivities': ['activity-1'],
              'applicableRisks': <String>[],
              'createdAt': Timestamp.now(),
              'updatedAt': Timestamp.now(),
            });

        await tester.pumpWidget(wrap(_FakeAdminService()));
        await tester.pumpAndSettle();

        expect(find.textContaining('Roofing'), findsOneWidget);
        expect(find.textContaining('activity-1'), findsNothing);
      },
    );

    testWidgets('shows an existing point', (tester) async {
      await firestore
          .doc('organizations/org-alpha/safety_meeting_points/point-1')
          .set({
            'organizationId': 'org-alpha',
            'title': 'Ladder Safety',
            'category': 'Safety',
            'status': 'active',
            'applicableActivities': <String>[],
            'applicableRisks': <String>[],
            'createdAt': Timestamp.now(),
            'updatedAt': Timestamp.now(),
          });

      await tester.pumpWidget(wrap(_FakeAdminService()));
      await tester.pumpAndSettle();

      expect(find.text('Ladder Safety'), findsOneWidget);
    });

    testWidgets('renders an existing point\'s Edit/Activate card without a '
        'layout exception', (tester) async {
      // A regression test for a bug where the card's Edit/Activate action
      // row used Row (which hands its children unbounded width) instead of
      // Wrap (used by every other card in this codebase — SitesScreen,
      // OrganizationsScreen, ProjectsScreen), causing
      // "BoxConstraints forces an infinite width" as soon as any point
      // existed to render a card for. This crashed the whole screen before
      // the Add button could even be tapped.
      await firestore
          .doc('organizations/org-alpha/safety_meeting_points/point-1')
          .set({
            'organizationId': 'org-alpha',
            'title': 'Ladder Safety',
            'category': 'Safety',
            'status': 'active',
            'applicableActivities': <String>[],
            'applicableRisks': <String>[],
            'createdAt': Timestamp.now(),
            'updatedAt': Timestamp.now(),
          });

      await tester.pumpWidget(wrap(_FakeAdminService()));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.widgetWithText(OutlinedButton, 'Edit'), findsOneWidget);
      expect(find.widgetWithText(OutlinedButton, 'Deactivate'), findsOneWidget);

      await tester.tap(find.byTooltip('Add meeting point'));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('NEW MEETING POINT'), findsOneWidget);
    });
  });

  group('SafetyMeetingPointsScreen (Admin, no organizationId supplied)', () {
    // A regression test for a bug where an Admin who reached this screen
    // directly from the sidebar (no `extra`, so `organizationId` is null)
    // was refused with "You do not have permission to manage safety
    // meeting points" — `organizationId` fell back to
    // `SessionController.activeOrganizationId`, which is always null for
    // an Admin (org-less by construction), even though `isPlatformAdministrator`
    // plainly grants `canManage`. The sole organization is now resolved
    // silently instead, the same way AdminDashboardScreen/
    // DailySafetyMeetingsRouterScreen do.
    testWidgets('resolves the sole organization silently instead of refusing', (
      tester,
    ) async {
      await firestore.doc('organizations/org-alpha').set({
        'name': 'JV Alma CIS',
        'code': 'CODE-org-alpha',
        'status': 'active',
        'createdAt': Timestamp.now(),
        'updatedAt': Timestamp.now(),
      });

      await tester.pumpWidget(
        ChangeNotifierProvider<SessionController>(
          create: (_) =>
              _FakeSession(role: AppRole.admin, organizationId: null),
          child: MaterialApp(
            home: Scaffold(
              body: SafetyMeetingPointsScreen(
                adminService: _FakeAdminService(),
                organizationRepository: OrganizationRepository(
                  firestoreService: FirestoreService(firestore: firestore),
                ),
                repository: SafetyMeetingPointRepository(
                  firestoreService: FirestoreService(firestore: firestore),
                  organizationId: 'org-alpha',
                ),
                activityRepository: ActivityRepository(
                  firestoreService: FirestoreService(firestore: firestore),
                  organizationId: 'org-alpha',
                ),
                projectRepository: ProjectRepository(
                  firestoreService: FirestoreService(firestore: firestore),
                  organizationId: 'org-alpha',
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.text(
          'You do not have permission to manage safety meeting points.',
        ),
        findsNothing,
      );
      expect(find.text('Safety Meeting Points'), findsOneWidget);
    });

    testWidgets('with two organizations an Admin picks via the selector '
        'and operations are scoped to the pick (Demo)', (tester) async {
      await firestore.doc('organizations/org-alpha').set({
        'name': 'JV Alma CIS',
        'code': 'CODE-org-alpha',
        'status': 'active',
        'createdAt': Timestamp.now(),
        'updatedAt': Timestamp.now(),
      });
      await firestore.doc('organizations/demo').set({
        'name': 'Demo',
        'code': 'DEMO',
        'status': 'active',
        'createdAt': Timestamp.now(),
        'updatedAt': Timestamp.now(),
      });
      final service = _FakeAdminService();

      await tester.pumpWidget(
        ChangeNotifierProvider<SessionController>(
          create: (_) =>
              _FakeSession(role: AppRole.admin, organizationId: null),
          child: MaterialApp(
            localizationsDelegates: TestLocale.delegates,
            supportedLocales: TestLocale.supported,
            locale: TestLocale.locale,
            home: Scaffold(
              body: SafetyMeetingPointsScreen(
                adminService: service,
                organizationRepository: OrganizationRepository(
                  firestoreService: FirestoreService(firestore: firestore),
                ),
                repository: SafetyMeetingPointRepository(
                  firestoreService: FirestoreService(firestore: firestore),
                  organizationId: 'org-alpha',
                ),
                activityRepository: ActivityRepository(
                  firestoreService: FirestoreService(firestore: firestore),
                  organizationId: 'org-alpha',
                ),
                projectRepository: ProjectRepository(
                  firestoreService: FirestoreService(firestore: firestore),
                  organizationId: 'org-alpha',
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Two organizations: explicit choice, no "not set up" dead end.
      expect(find.text('Demo'), findsOneWidget);
      expect(find.textContaining('has been set up yet'), findsNothing);

      await tester.ensureVisible(find.text('Demo'));
      await tester.tap(find.text('Demo'));
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Add meeting point'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Title'),
        'Demo Point',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Category'),
        'Safety',
      );
      await tester.tap(find.widgetWithText(ElevatedButton, 'Create'));
      await tester.pumpAndSettle();

      expect(service.createCalls, hasLength(1));
      expect(service.createCalls.single.organizationId, 'demo');
      expect(tester.takeException(), isNull);
    });

    testWidgets('a Site Manager member stays scoped to their membership '
        'organization with no selector', (tester) async {
      await firestore.doc('organizations/org-alpha').set({
        'name': 'JV Alma CIS',
        'code': 'CODE-org-alpha',
        'status': 'active',
        'createdAt': Timestamp.now(),
        'updatedAt': Timestamp.now(),
      });
      await firestore.doc('organizations/demo').set({
        'name': 'Demo',
        'code': 'DEMO',
        'status': 'active',
        'createdAt': Timestamp.now(),
        'updatedAt': Timestamp.now(),
      });
      await firestore
          .doc('organizations/org-alpha/safety_meeting_points/point-1')
          .set({
            'organizationId': 'org-alpha',
            'title': 'Ladder Safety',
            'category': 'Safety',
            'status': 'active',
            'applicableActivities': <String>[],
            'applicableRisks': <String>[],
            'createdAt': Timestamp.now(),
            'updatedAt': Timestamp.now(),
          });

      await tester.pumpWidget(
        ChangeNotifierProvider<SessionController>(
          create: (_) => _FakeSession(
            role: AppRole.siteManager,
            organizationId: 'org-alpha',
            membership: Membership(
              organizationId: 'org-alpha',
              role: AppRole.siteManager,
              status: MembershipStatus.active,
            ),
          ),
          child: MaterialApp(
            localizationsDelegates: TestLocale.delegates,
            supportedLocales: TestLocale.supported,
            locale: TestLocale.locale,
            home: Scaffold(
              body: SafetyMeetingPointsScreen(
                adminService: _FakeAdminService(),
                organizationRepository: OrganizationRepository(
                  firestoreService: FirestoreService(firestore: firestore),
                ),
                repository: SafetyMeetingPointRepository(
                  firestoreService: FirestoreService(firestore: firestore),
                  organizationId: 'org-alpha',
                ),
                activityRepository: ActivityRepository(
                  firestoreService: FirestoreService(firestore: firestore),
                  organizationId: 'org-alpha',
                ),
                projectRepository: ProjectRepository(
                  firestoreService: FirestoreService(firestore: firestore),
                  organizationId: 'org-alpha',
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Demo'), findsNothing);
      expect(find.text('Ladder Safety'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('Kiswahili (PHASE 3c), 320px phone, large text', () {
    final sw = TestLocale.sw;

    void swPhone(WidgetTester tester) {
      TestLocale.use(const Locale('sw'), scale: 1.3);
      TestLocale.narrowPhone(tester, height: 4000);
    }

    Future<void> seedPoint() async {
      await seedActivity('activity-1', name: 'Roofing');
      await firestore
          .doc('organizations/org-alpha/safety_meeting_points/point-1')
          .set({
            'organizationId': 'org-alpha',
            'title': 'Working at Height',
            'category': 'Safety',
            'status': 'active',
            'applicableActivities': ['activity-1'],
            'applicableRisks': ['Falls'],
            'createdAt': Timestamp.now(),
            'updatedAt': Timestamp.now(),
          });
    }

    testWidgets('the library list: labels translated, the point as written', (
      tester,
    ) async {
      swPhone(tester);
      await seedPoint();
      await tester.pumpWidget(wrap(_FakeAdminService()));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text(sw.navSafetyMeetingPoints), findsOneWidget);
      expect(find.text(sw.ptSubtitle), findsOneWidget);
      expect(find.text('Working at Height'), findsOneWidget);
      expect(find.text('Safety'), findsOneWidget);
      expect(find.text(sw.ptActivities('Roofing')), findsOneWidget);
      expect(find.text(sw.ptRisks('Falls')), findsOneWidget);
      expect(find.text(sw.ptActive), findsOneWidget);
      expect(find.widgetWithText(OutlinedButton, sw.ptEdit), findsOneWidget);
      expect(
        find.widgetWithText(OutlinedButton, sw.ptDeactivate),
        findsOneWidget,
      );
      expect(find.byTooltip(sw.ptAddTooltip), findsOneWidget);
    });

    testWidgets('the form: validation in Kiswahili; typed values are '
        'stored exactly as typed', (tester) async {
      swPhone(tester);
      await seedActivity('activity-1', name: 'Roofing');
      final service = _FakeAdminService();
      await tester.pumpWidget(wrap(service));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip(sw.ptAddTooltip));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text(sw.ptNewEyebrow.toUpperCase()), findsOneWidget);
      expect(find.text(sw.ptDefaultTitle), findsOneWidget);
      expect(find.text(sw.ptEveryActivity), findsOneWidget);
      expect(find.text(sw.ptApplicable), findsOneWidget);
      expect(find.text(sw.ptActive), findsOneWidget);
      expect(find.text(sw.ptInactive), findsOneWidget);

      await tester.tap(find.widgetWithText(ElevatedButton, sw.ptCreate));
      await tester.pumpAndSettle();
      expect(service.createCalls, isEmpty);
      expect(find.text(sw.ptTitleRequired), findsOneWidget);
      expect(find.text(sw.ptCategoryRequired), findsOneWidget);

      await tester.enterText(
        find.widgetWithText(TextFormField, sw.ptTitleLabel),
        'Kufanya kazi juu',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, sw.ptCategory),
        'Usalama',
      );
      final activity = find.widgetWithText(ChoiceTile, 'Roofing');
      await tester.ensureVisible(activity);
      await tester.pumpAndSettle();
      await tester.tap(activity);
      await tester.pumpAndSettle();
      expect(find.text(sw.ptActivityCount(1)), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.tap(find.widgetWithText(ElevatedButton, sw.ptCreate));
      await tester.pumpAndSettle();
      expect(service.createCalls.single.title, 'Kufanya kazi juu');
      expect(service.createCalls.single.category, 'Usalama');
      expect(service.createCalls.single.applicableActivities, ['activity-1']);
    });

    testWidgets('someone who may not manage the library is told so', (
      tester,
    ) async {
      swPhone(tester);
      await tester.pumpWidget(wrap(_FakeAdminService(), role: null));
      await tester.pumpAndSettle();
      expect(find.text(sw.ptNoPermission), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets("the crew's read-only list: translated title; long "
        'categories wrap instead of overflowing', (tester) async {
      swPhone(tester);
      await firestore
          .doc('organizations/org-alpha/safety_meeting_points/point-1')
          .set({
            'organizationId': 'org-alpha',
            'title': 'Working at Height',
            'category':
                'Usalama wa kufanya kazi juu ya paa na ngazi ndefu sana kwa '
                'kikosi kizima',
            'status': 'active',
            'applicableActivities': <String>[],
            'applicableRisks': <String>[],
            'createdAt': Timestamp.now(),
            'updatedAt': Timestamp.now(),
          });
      await tester.pumpWidget(
        ChangeNotifierProvider<SessionController>(
          create: (_) => _FakeSession(role: null),
          child: MaterialApp(
            locale: TestLocale.locale,
            supportedLocales: TestLocale.supported,
            localizationsDelegates: TestLocale.delegates,
            builder: TestLocale.builder,
            home: Scaffold(
              body: MySafetyMeetingPointsScreen(
                repository: SafetyMeetingPointRepository(
                  firestoreService: FirestoreService(firestore: firestore),
                  organizationId: 'org-alpha',
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text(sw.navSafetyMeetingPoints), findsOneWidget);
      expect(find.text('Working at Height'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets("the crew's list with nothing yet says so in Kiswahili", (
      tester,
    ) async {
      swPhone(tester);
      await tester.pumpWidget(
        ChangeNotifierProvider<SessionController>(
          create: (_) => _FakeSession(role: null),
          child: MaterialApp(
            locale: TestLocale.locale,
            supportedLocales: TestLocale.supported,
            localizationsDelegates: TestLocale.delegates,
            builder: TestLocale.builder,
            home: Scaffold(
              body: MySafetyMeetingPointsScreen(
                repository: SafetyMeetingPointRepository(
                  firestoreService: FirestoreService(firestore: firestore),
                  organizationId: 'org-alpha',
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text(sw.ptNoneAvailable), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
