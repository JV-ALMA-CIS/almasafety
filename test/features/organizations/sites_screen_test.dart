import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:jva_safety/core/services/firestore_service.dart';
import 'package:jva_safety/core/services/session_controller.dart';
import 'package:jva_safety/features/authentication/domain/account_status.dart';
import 'package:jva_safety/features/authentication/domain/app_role.dart';
import 'package:jva_safety/features/authentication/domain/membership.dart';
import 'package:jva_safety/features/authentication/domain/user_profile.dart';
import 'package:jva_safety/features/organizations/data/organization_admin_service.dart';
import 'package:jva_safety/features/organizations/data/site_repository.dart';
import 'package:jva_safety/features/organizations/domain/organization.dart';
import 'package:jva_safety/features/organizations/domain/organization_record_status.dart';
import 'package:jva_safety/features/organizations/domain/project.dart';
import 'package:jva_safety/features/organizations/domain/site.dart';
import 'package:jva_safety/features/organizations/presentation/sites_screen.dart';

import '../../helpers/test_locale.dart';

class _FakeAdminService extends OrganizationAdminService {
  _FakeAdminService();

  final List<({String organizationId, String projectId, String name})>
  createCalls = [];

  @override
  Future<String> createSite({
    required String organizationId,
    required String projectId,
    required String name,
    required String code,
    String? location,
    String? description,
    OrganizationRecordStatus status = OrganizationRecordStatus.active,
  }) async {
    createCalls.add((
      organizationId: organizationId,
      projectId: projectId,
      name: name,
    ));
    return 'new-site-id';
  }

  final List<({String siteId, String timeZone})> timeZoneCalls = [];

  @override
  Future<void> updateSiteTimeZone(
    String organizationId,
    String id,
    String timeZone,
  ) async {
    timeZoneCalls.add((siteId: id, timeZone: timeZone));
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
  const project = Project(
    id: 'project-1',
    organizationId: 'org-alpha',
    name: 'Rosslyn Tower',
    code: 'ROSS-01',
    status: OrganizationRecordStatus.active,
  );

  setUp(() {
    firestore = FakeFirebaseFirestore();
  });

  Future<void> seedSite(
    String orgId,
    String id, {
    required String projectId,
    String? timeZone,
  }) async {
    await firestore.doc('organizations/$orgId/sites/$id').set({
      'organizationId': orgId,
      'projectId': projectId,
      'name': 'Site $id',
      'code': 'CODE-$id',
      'status': 'active',
      'timeZone': ?timeZone,
      'createdAt': Timestamp.now(),
      'updatedAt': Timestamp.now(),
    });
  }

  Widget wrap(
    _FakeAdminService adminService, {
    AppRole? reviewerRole = AppRole.admin,
    String? organizationId,
  }) {
    return ChangeNotifierProvider<SessionController>(
      create: (_) =>
          _FakeSession(role: reviewerRole, organizationId: organizationId),
      child: MaterialApp(
        locale: TestLocale.locale,
        supportedLocales: TestLocale.supported,
        localizationsDelegates: TestLocale.delegates,
        builder: TestLocale.builder,
        home: Scaffold(
          body: SitesScreen(
            organization: organization,
            project: project,
            repository: SiteRepository(
              firestoreService: FirestoreService(firestore: firestore),
              organizationId: organization.id,
            ),
            adminService: adminService,
          ),
        ),
      ),
    );
  }

  group('SitesScreen (Admin)', () {
    testWidgets('lists only this project\'s sites', (tester) async {
      await seedSite('org-alpha', 's1', projectId: 'project-1');
      await seedSite('org-alpha', 's2', projectId: 'project-2');

      await tester.pumpWidget(wrap(_FakeAdminService()));
      await tester.pumpAndSettle();

      expect(find.text('Sites'), findsOneWidget);
      expect(find.textContaining('JV Alma CIS'), findsOneWidget);
      expect(find.text('Site s1'), findsOneWidget);
      expect(find.text('Site s2'), findsNothing);
    });

    testWidgets('R2: no Add Site — even for the Admin; a new site comes '
        'only from a published Safety Plan', (tester) async {
      final service = _FakeAdminService();

      await tester.pumpWidget(wrap(service));
      await tester.pumpAndSettle();

      expect(find.text('Add Site'), findsNothing);
      expect(
        find.textContaining('approved Safety Plan baseline is published'),
        findsOneWidget,
      );
      expect(service.createCalls, isEmpty);
    });

    testWidgets('R2: no manual emergency-contact editing for anyone', (
      tester,
    ) async {
      await seedSite('org-alpha', 's1', projectId: 'project-1');
      for (final role in [AppRole.admin, AppRole.siteManager]) {
        await tester.pumpWidget(
          wrap(
            _FakeAdminService(),
            reviewerRole: role,
            organizationId: role == AppRole.admin ? null : 'org-alpha',
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Add emergency'), findsNothing);
        expect(find.text('Emergency'), findsNothing);
      }
    });

    testWidgets('shows an empty state when there are none', (tester) async {
      await tester.pumpWidget(wrap(_FakeAdminService()));
      await tester.pumpAndSettle();

      expect(find.text('No sites yet'), findsOneWidget);
    });
  });

  group('SitesScreen (Site Manager)', () {
    testWidgets('sees the same sites for their own organization', (
      tester,
    ) async {
      await seedSite('org-alpha', 's1', projectId: 'project-1');

      await tester.pumpWidget(
        wrap(
          _FakeAdminService(),
          reviewerRole: AppRole.siteManager,
          organizationId: 'org-alpha',
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Site s1'), findsOneWidget);
    });

    testWidgets('cannot manage another organization\'s sites', (tester) async {
      await seedSite('org-alpha', 's1', projectId: 'project-1');

      await tester.pumpWidget(
        wrap(
          _FakeAdminService(),
          reviewerRole: AppRole.siteManager,
          organizationId: 'org-beta',
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.text('You do not have permission to manage sites.'),
        findsOneWidget,
      );
      expect(find.text('Site s1'), findsNothing);
    });

    testWidgets('R2: is offered no Add Site — sites come from approved '
        'Safety Plans', (tester) async {
      await tester.pumpWidget(
        wrap(
          _FakeAdminService(),
          reviewerRole: AppRole.siteManager,
          organizationId: 'org-alpha',
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Add Site'), findsNothing);
    });

    testWidgets('R2: is offered no Edit, but keeps Workers; the retired '
        'manual Activities page is gone', (tester) async {
      await seedSite('org-alpha', 's1', projectId: 'project-1');

      await tester.pumpWidget(
        wrap(
          _FakeAdminService(),
          reviewerRole: AppRole.siteManager,
          organizationId: 'org-alpha',
        ),
      );
      await tester.pumpAndSettle();

      expect(find.widgetWithText(OutlinedButton, 'Edit'), findsNothing);
      expect(find.widgetWithText(ElevatedButton, 'Workers'), findsOneWidget);
      // A site's activities come from its published Safety Plan now.
      expect(find.text('Activities'), findsNothing);
    });
  });

  group('SitesScreen (system-only Admin, R1)', () {
    testWidgets('keeps people (Workers) but is offered no site editing (R2: '
        'identity comes from the published plan) and no safety action', (
      tester,
    ) async {
      await seedSite('org-alpha', 's1', projectId: 'project-1');

      await tester.pumpWidget(wrap(_FakeAdminService()));
      await tester.pumpAndSettle();

      expect(find.widgetWithText(OutlinedButton, 'Edit'), findsNothing);
      expect(find.widgetWithText(ElevatedButton, 'Workers'), findsOneWidget);
      expect(find.text('Activities'), findsNothing);
      expect(find.text('Add emergency'), findsNothing);
      expect(find.text('Emergency'), findsNothing);
    });
  });

  group('SitesScreen — site time zone (R3, Admin only)', () {
    testWidgets('shows the default and lets the Admin choose another zone', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1200, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await seedSite('org-alpha', 's1', projectId: 'project-1');
      final service = _FakeAdminService();

      await tester.pumpWidget(wrap(service));
      await tester.pumpAndSettle();
      expect(find.text('Time zone: Africa/Nairobi (default)'), findsOneWidget);

      await tester.tap(find.text('Time zone'));
      await tester.pumpAndSettle();
      expect(find.text('Site time zone'), findsOneWidget);
      // Saving the current zone unchanged sends nothing.
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(service.timeZoneCalls, isEmpty);

      await tester.tap(find.text('Time zone'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Africa/Kampala'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(service.timeZoneCalls, [
        (siteId: 's1', timeZone: 'Africa/Kampala'),
      ]);
    });

    testWidgets('accepts another IANA name typed by the Admin', (tester) async {
      tester.view.physicalSize = const Size(1200, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await seedSite('org-alpha', 's1', projectId: 'project-1');
      final service = _FakeAdminService();

      await tester.pumpWidget(wrap(service));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Time zone'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(
          TextField,
          'Other (IANA name, e.g. Africa/Kinshasa)',
        ),
        'Africa/Kinshasa',
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(service.timeZoneCalls, [
        (siteId: 's1', timeZone: 'Africa/Kinshasa'),
      ]);
    });

    testWidgets('shows a configured zone without "(default)"', (tester) async {
      await seedSite(
        'org-alpha',
        's1',
        projectId: 'project-1',
        timeZone: 'Africa/Kigali',
      );
      await tester.pumpWidget(wrap(_FakeAdminService()));
      await tester.pumpAndSettle();
      expect(find.text('Time zone: Africa/Kigali'), findsOneWidget);
    });

    testWidgets('a Site Manager or Safety Officer sees the zone but cannot '
        'change it', (tester) async {
      await seedSite('org-alpha', 's1', projectId: 'project-1');
      for (final role in [AppRole.siteManager, AppRole.safetyOfficer]) {
        await tester.pumpWidget(
          wrap(
            _FakeAdminService(),
            reviewerRole: role,
            organizationId: 'org-alpha',
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.text('Time zone: Africa/Nairobi (default)'),
          findsOneWidget,
          reason: '$role sees the zone',
        );
        expect(find.text('Time zone'), findsNothing, reason: '$role');
      }
    });
  });

  group('SitesScreen (non-administrator)', () {
    testWidgets('renders no content', (tester) async {
      await tester.pumpWidget(wrap(_FakeAdminService(), reviewerRole: null));
      await tester.pumpAndSettle();

      expect(
        find.text('You do not have permission to manage sites.'),
        findsOneWidget,
      );
    });
  });

  group('SitesScreen (Safety Officer, Phase 2 read-only)', () {
    testWidgets('sees every site, but cannot add, edit, change emergency '
        'contacts or manage workers', (tester) async {
      await seedSite('org-alpha', 's1', projectId: 'project-1');

      await tester.pumpWidget(
        wrap(
          _FakeAdminService(),
          reviewerRole: AppRole.safetyOfficer,
          organizationId: 'org-alpha',
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Site s1'), findsOneWidget);
      expect(find.text('Activities'), findsNothing);
      expect(find.text('Add Site'), findsNothing);
      expect(find.text('Edit'), findsNothing);
      expect(find.text('Workers'), findsNothing);
      expect(find.text('Add emergency'), findsNothing);
    });
  });

  group('SitesScreen in Kiswahili (320px, larger text)', () {
    for (final role in AppRole.values) {
      testWidgets('${role.name}: labels in Kiswahili, names as entered, '
          'role permissions unchanged', (tester) async {
        TestLocale.use(const Locale('sw'), scale: 1.3);
        TestLocale.narrowPhone(tester);
        final sw = TestLocale.sw;
        await seedSite('org-alpha', 's1', projectId: 'project-1');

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
            expect(find.text(sw.sitNoPermission), findsOneWidget);
            expect(find.text('Site s1'), findsNothing);
          case AppRole.admin || AppRole.siteManager || AppRole.safetyOfficer:
            expect(find.text(sw.navSites), findsOneWidget);
            expect(find.text('JV Alma CIS · Rosslyn Tower'), findsOneWidget);
            expect(find.text('Site s1'), findsOneWidget);
            expect(find.text(sw.orgActiveCount(1)), findsOneWidget);
            expect(find.text(sw.orgTotalCount(1)), findsOneWidget);
            expect(find.text(sw.orgRecordActive), findsOneWidget);
            expect(
              find.text(sw.sitTimeZoneDefaultLine(defaultSiteTimeZone)),
              findsOneWidget,
            );
            expect(find.text(sw.sitNoEmergency), findsOneWidget);
            // Only the Admin sets the time zone; the Safety Officer
            // never manages the workforce.
            expect(
              find.text(sw.sitTimeZone),
              role == AppRole.admin ? findsOneWidget : findsNothing,
            );
            expect(
              find.text(sw.sitWorkers),
              role == AppRole.safetyOfficer ? findsNothing : findsOneWidget,
            );
        }
      });
    }

    testWidgets('the Admin\'s time-zone dialog is in Kiswahili; zone names '
        'stay as IANA ids', (tester) async {
      TestLocale.use(const Locale('sw'), scale: 1.3);
      TestLocale.narrowPhone(tester);
      final sw = TestLocale.sw;
      await seedSite(
        'org-alpha',
        's1',
        projectId: 'project-1',
        timeZone: 'Africa/Kigali',
      );
      await tester.pumpWidget(wrap(_FakeAdminService()));
      await tester.pumpAndSettle();
      expect(find.text(sw.sitTimeZoneLine('Africa/Kigali')), findsOneWidget);

      await tester.tap(find.text(sw.sitTimeZone));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text(sw.sitTzTitle), findsOneWidget);
      expect(find.text(sw.sitTzBody(defaultSiteTimeZone)), findsOneWidget);
      expect(find.text(sw.sitTzDefault), findsOneWidget);
      expect(find.text(sw.sitTzOther), findsOneWidget);
      expect(find.text('Africa/Kigali'), findsWidgets);
      expect(find.text(sw.commonCancel), findsOneWidget);
      expect(find.text(sw.orgSave), findsOneWidget);
    });

    testWidgets('no sites: the empty state is in Kiswahili', (tester) async {
      TestLocale.use(const Locale('sw'));
      final sw = TestLocale.sw;
      await tester.pumpWidget(wrap(_FakeAdminService()));
      await tester.pumpAndSettle();
      expect(find.text(sw.sitEmpty), findsOneWidget);
      expect(find.text(sw.sitEmptyHint), findsOneWidget);
    });
  });
}
