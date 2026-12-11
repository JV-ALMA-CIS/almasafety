import 'package:cloud_firestore/cloud_firestore.dart';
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
import 'package:jva_safety/features/organizations/data/organization_admin_service.dart';
import 'package:jva_safety/features/organizations/data/project_repository.dart';
import 'package:jva_safety/features/organizations/domain/organization.dart';
import 'package:jva_safety/features/organizations/domain/organization_record_status.dart';
import 'package:jva_safety/features/organizations/domain/project.dart';
import 'package:jva_safety/features/organizations/presentation/projects_screen.dart';
import 'package:jva_safety/routing/app_routes.dart';

import '../../helpers/test_locale.dart';

class _FakeAdminService extends OrganizationAdminService {
  _FakeAdminService({this.createError});

  AppException? createError;

  final List<({String organizationId, String name, String code})> createCalls =
      [];

  @override
  Future<String> createProject({
    required String organizationId,
    required String name,
    required String code,
    String? description,
    OrganizationRecordStatus status = OrganizationRecordStatus.active,
    DateTime? startDate,
    DateTime? endDate,
  }) async {
    final error = createError;
    if (error != null) throw error;
    createCalls.add((organizationId: organizationId, name: name, code: code));
    return 'new-project-id';
  }
}

class _FakeSession extends SessionController {
  _FakeSession({required AppRole? role, String? organizationId})
    : _profile = UserProfile(
        uid: 'sysadmin-uid',
        name: 'Sysadmin',
        email: 'sysadmin@example.com',
        accountStatus: AccountStatus.active,
        platformRole: role == AppRole.admin ? role : null,
      ),
      _membership =
          role == null || role == AppRole.admin || organizationId == null
          ? null
          : Membership(
              organizationId: organizationId,
              role: role,
              status: MembershipStatus.active,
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
  Membership? membershipFor(String organizationId) =>
      _membership?.organizationId == organizationId ? _membership : null;
}

void main() {
  late FakeFirebaseFirestore firestore;

  const organization = Organization(
    id: 'org-alpha',
    name: 'JV Alma CIS',
    code: 'JV-ALMA-CIS',
    status: OrganizationRecordStatus.active,
  );

  setUp(() {
    firestore = FakeFirebaseFirestore();
  });

  Future<void> seedProject(String orgId, String id) async {
    await firestore.doc('organizations/$orgId/projects/$id').set({
      'organizationId': orgId,
      'name': 'Project $id',
      'code': 'CODE-$id',
      'status': 'active',
      'createdAt': Timestamp.now(),
      'updatedAt': Timestamp.now(),
    });
  }

  /// Captures whatever `extra` the last navigation to [AppRoutes.manageSites]
  /// carried, so a test can assert the brand-new project this screen routes
  /// into immediately after creation — see ProjectsScreen._openCreateDialog's
  /// doc comment.
  Object? lastManageSitesExtra;

  Widget wrap(
    _FakeAdminService adminService, {
    AppRole? reviewerRole = AppRole.admin,
    String? organizationId,
  }) {
    final router = GoRouter(
      initialLocation: AppRoutes.projects,
      routes: [
        GoRoute(
          path: AppRoutes.projects,
          builder: (context, state) => ProjectsScreen(
            organization: organization,
            repository: ProjectRepository(
              firestoreService: FirestoreService(firestore: firestore),
              organizationId: organization.id,
            ),
            adminService: adminService,
          ),
        ),
        GoRoute(
          path: AppRoutes.manageSites,
          builder: (context, state) {
            lastManageSitesExtra = state.extra;
            return const Scaffold(body: Text('Sites screen'));
          },
        ),
      ],
    );

    return ChangeNotifierProvider<SessionController>(
      create: (_) =>
          _FakeSession(role: reviewerRole, organizationId: organizationId),
      child: MaterialApp.router(
        locale: TestLocale.locale,
        supportedLocales: TestLocale.supported,
        localizationsDelegates: TestLocale.delegates,
        builder: TestLocale.builder,
        routerConfig: router,
      ),
    );
  }

  group('ProjectsScreen (Admin)', () {
    testWidgets('lists only this organization\'s projects', (tester) async {
      await seedProject('org-alpha', 'p1');
      await seedProject('org-beta', 'p2');

      await tester.pumpWidget(wrap(_FakeAdminService()));
      await tester.pumpAndSettle();

      expect(find.text('Projects'), findsOneWidget);
      expect(find.text('JV Alma CIS'), findsOneWidget);
      expect(find.text('Project p1'), findsOneWidget);
      expect(find.text('Project p2'), findsNothing);
    });

    testWidgets('creating supplies this organization\'s id, then navigates '
        'straight into the new project\'s Sites — the natural next step '
        'for a brand-new project with no sites yet', (tester) async {
      final service = _FakeAdminService();

      await tester.pumpWidget(wrap(service));
      await tester.pumpAndSettle();

      await tester.tap(
        find.widgetWithText(ElevatedButton, 'Add Project').first,
      );
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Name'),
        'Rosslyn Tower',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Code'),
        'ROSS-01',
      );
      await tester.tap(find.widgetWithText(ElevatedButton, 'Create'));
      await tester.pumpAndSettle();

      expect(service.createCalls, hasLength(1));
      expect(service.createCalls.single.organizationId, 'org-alpha');
      expect(service.createCalls.single.name, 'Rosslyn Tower');

      expect(find.text('Sites screen'), findsOneWidget);
      final extra = lastManageSitesExtra;
      expect(extra, isA<({Organization organization, Project project})>());
      extra as ({Organization organization, Project project});
      expect(extra.organization.id, 'org-alpha');
      expect(extra.project.id, 'new-project-id');
      expect(extra.project.name, 'Rosslyn Tower');
    });

    testWidgets('shows an empty state when there are none', (tester) async {
      await tester.pumpWidget(wrap(_FakeAdminService()));
      await tester.pumpAndSettle();

      expect(find.text('No projects yet'), findsOneWidget);
    });

    testWidgets('surfaces a refused create, e.g. a deleted organization', (
      tester,
    ) async {
      final service = _FakeAdminService(
        createError: const DataException('That organization does not exist.'),
      );

      await tester.pumpWidget(wrap(service));
      await tester.pumpAndSettle();

      await tester.tap(
        find.widgetWithText(ElevatedButton, 'Add Project').first,
      );
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Name'),
        'Rosslyn Tower',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Code'),
        'ROSS-01',
      );
      await tester.tap(find.widgetWithText(ElevatedButton, 'Create'));
      await tester.pumpAndSettle();

      expect(find.text('That organization does not exist.'), findsOneWidget);
    });
  });

  group('ProjectsScreen (Site Manager)', () {
    testWidgets('sees the same projects for their own organization', (
      tester,
    ) async {
      await seedProject('org-alpha', 'p1');

      await tester.pumpWidget(
        wrap(
          _FakeAdminService(),
          reviewerRole: AppRole.siteManager,
          organizationId: 'org-alpha',
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Project p1'), findsOneWidget);
    });

    testWidgets('cannot manage another organization\'s projects', (
      tester,
    ) async {
      await seedProject('org-alpha', 'p1');

      await tester.pumpWidget(
        wrap(
          _FakeAdminService(),
          reviewerRole: AppRole.siteManager,
          organizationId: 'org-beta',
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.text('You do not have permission to manage projects.'),
        findsOneWidget,
      );
      expect(find.text('Project p1'), findsNothing);
    });

    testWidgets('can see the Add project action for their own organization — '
        'createProject uses requireOrganizationScopedManager server-side '
        '(admin OR siteManager of the org), not admin-only', (tester) async {
      await tester.pumpWidget(
        wrap(
          _FakeAdminService(),
          reviewerRole: AppRole.siteManager,
          organizationId: 'org-alpha',
        ),
      );
      await tester.pumpAndSettle();

      expect(find.widgetWithText(ElevatedButton, 'Add Project'), findsWidgets);
    });

    testWidgets('can see the Edit action for their own organization, and can '
        'navigate to Sites — updateProject uses the same '
        'requireOrganizationScopedManager authorization as createProject', (
      tester,
    ) async {
      await seedProject('org-alpha', 'p1');

      await tester.pumpWidget(
        wrap(
          _FakeAdminService(),
          reviewerRole: AppRole.siteManager,
          organizationId: 'org-alpha',
        ),
      );
      await tester.pumpAndSettle();

      expect(find.widgetWithText(OutlinedButton, 'Edit'), findsOneWidget);
      expect(find.widgetWithText(ElevatedButton, 'Sites'), findsOneWidget);
    });
  });

  group('ProjectsScreen (non-administrator)', () {
    testWidgets('renders no content', (tester) async {
      await tester.pumpWidget(wrap(_FakeAdminService(), reviewerRole: null));
      await tester.pumpAndSettle();

      expect(
        find.text('You do not have permission to manage projects.'),
        findsOneWidget,
      );
    });
  });

  group('ProjectsScreen (Safety Officer, Phase 2 read-only)', () {
    testWidgets('sees every project of her organization, can open its '
        'sites, but cannot add or edit', (tester) async {
      await seedProject('org-alpha', 'p1');
      await seedProject('org-alpha', 'p2');

      await tester.pumpWidget(
        wrap(
          _FakeAdminService(),
          reviewerRole: AppRole.safetyOfficer,
          organizationId: 'org-alpha',
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Project p1'), findsOneWidget);
      expect(find.text('Project p2'), findsOneWidget);
      expect(find.text('Add Project'), findsNothing);
      expect(find.text('Edit'), findsNothing);
      expect(find.text('Sites'), findsWidgets);
    });

    testWidgets('a Safety Officer of ANOTHER organization is refused', (
      tester,
    ) async {
      await seedProject('org-alpha', 'p1');
      await tester.pumpWidget(
        wrap(
          _FakeAdminService(),
          reviewerRole: AppRole.safetyOfficer,
          organizationId: 'org-beta',
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.text('You do not have permission to manage projects.'),
        findsOneWidget,
      );
      expect(find.text('Project p1'), findsNothing);
    });
  });

  group('ProjectsScreen in Kiswahili (320px, larger text)', () {
    for (final role in AppRole.values) {
      testWidgets('${role.name}: labels in Kiswahili, names as entered, '
          'role permissions unchanged', (tester) async {
        TestLocale.use(const Locale('sw'), scale: 1.3);
        TestLocale.narrowPhone(tester);
        final sw = TestLocale.sw;
        await seedProject('org-alpha', 'p1');

        await tester.pumpWidget(
          wrap(
            _FakeAdminService(),
            reviewerRole: role,
            organizationId: role == AppRole.admin ? null : 'org-alpha',
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        switch (role) {
          case AppRole.foreman || AppRole.worker:
            expect(find.text(sw.prjNoPermission), findsOneWidget);
            expect(find.text('Project p1'), findsNothing);
          case AppRole.admin || AppRole.siteManager || AppRole.safetyOfficer:
            final manage = role != AppRole.safetyOfficer;
            expect(find.text(sw.navProjects), findsOneWidget);
            expect(find.text('Project p1'), findsOneWidget);
            expect(find.text('CODE-p1'), findsOneWidget);
            expect(find.text(sw.orgActiveCount(1)), findsOneWidget);
            expect(find.text(sw.orgTotalCount(1)), findsOneWidget);
            expect(find.text(sw.orgRecordActive), findsOneWidget);
            expect(find.text(sw.prjSites), findsOneWidget);
            expect(
              find.text(sw.prjAdd),
              manage ? findsOneWidget : findsNothing,
            );
            expect(
              find.text(sw.orgEdit),
              manage ? findsOneWidget : findsNothing,
            );
        }
      });
    }

    testWidgets('the project form, its validation and status choices are in '
        'Kiswahili; nothing is created until it is valid', (tester) async {
      TestLocale.use(const Locale('sw'), scale: 1.3);
      TestLocale.narrowPhone(tester);
      final sw = TestLocale.sw;
      final service = _FakeAdminService();

      await tester.pumpWidget(wrap(service));
      await tester.pumpAndSettle();
      expect(find.text(sw.prjEmpty), findsOneWidget);
      expect(find.text(sw.prjEmptyHint), findsOneWidget);

      await tester.tap(find.widgetWithText(ElevatedButton, sw.prjAdd).first);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text(sw.orgNew.toUpperCase()), findsOneWidget);
      expect(find.text(sw.prjNoCode), findsOneWidget);
      expect(find.text(sw.prjAbout), findsOneWidget);
      expect(find.text(sw.orgStatus), findsOneWidget);
      expect(find.text(sw.orgRecordActive), findsOneWidget);
      expect(find.text(sw.orgRecordInactive), findsOneWidget);

      await tester.tap(find.widgetWithText(ElevatedButton, sw.orgCreate));
      await tester.pumpAndSettle();
      expect(find.text(sw.orgNameRequired), findsOneWidget);
      expect(find.text(sw.orgCodeRequired), findsOneWidget);
      expect(service.createCalls, isEmpty);

      await tester.enterText(
        find.widgetWithText(TextFormField, sw.orgName),
        'Mradi wa Rosslyn',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, sw.orgCode),
        'ROSS-01',
      );
      await tester.tap(find.widgetWithText(ElevatedButton, sw.orgCreate));
      await tester.pumpAndSettle();
      expect(service.createCalls.single.name, 'Mradi wa Rosslyn');
      expect(service.createCalls.single.code, 'ROSS-01');
      expect(tester.takeException(), isNull);
    });

    testWidgets('a refused create shows the Kiswahili error', (tester) async {
      TestLocale.use(const Locale('sw'));
      final sw = TestLocale.sw;
      final service = _FakeAdminService(
        createError: const PermissionDeniedException('Not allowed.'),
      );
      await tester.pumpWidget(wrap(service));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ElevatedButton, sw.prjAdd).first);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextFormField, sw.orgName),
        'X',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, sw.orgCode),
        'X',
      );
      await tester.tap(find.widgetWithText(ElevatedButton, sw.orgCreate));
      await tester.pumpAndSettle();
      expect(find.text(sw.errorPermissionDenied), findsOneWidget);
    });
  });
}
