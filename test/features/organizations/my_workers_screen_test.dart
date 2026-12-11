import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:jva_safety/core/errors/app_exception.dart';
import 'package:jva_safety/core/services/firestore_service.dart';
import 'package:jva_safety/core/services/session_controller.dart';
import 'package:jva_safety/features/authentication/data/account_approval_service.dart';
import 'package:jva_safety/features/authentication/domain/account_status.dart';
import 'package:jva_safety/features/authentication/domain/app_role.dart';
import 'package:jva_safety/features/authentication/domain/membership.dart';
import 'package:jva_safety/features/authentication/domain/organization_user.dart';
import 'package:jva_safety/features/authentication/domain/user_profile.dart';
import 'package:jva_safety/features/authentication/domain/worker_type.dart';
import 'package:jva_safety/features/organizations/data/site_repository.dart';
import 'package:jva_safety/features/organizations/presentation/my_workers_screen.dart';

import '../../helpers/test_locale.dart';

/// A fake user-listing service, subclassing the real one rather than mocking
/// — the repo's established pattern (see site_workers_screen_test.dart's
/// `_FakeApprovalService`).
class _FakeApprovalService extends AccountApprovalService {
  _FakeApprovalService({this.users = const [], this.listError});

  List<OrganizationUser> users;
  AppException? listError;

  @override
  Future<List<OrganizationUser>> listUsers({
    AccountStatus status = AccountStatus.active,
    String? organizationId,
  }) async {
    final error = listError;
    if (error != null) throw error;
    return users;
  }
}

class _FakeSession extends SessionController {
  _FakeSession({
    required AppRole? role,
    String? organizationId = 'org-alpha',
    List<String> siteIds = const [],
  }) : _profile = UserProfile(
         uid: 'foreman-uid',
         name: 'Foreman',
         email: 'foreman@example.com',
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
               siteIds: siteIds,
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

  setUp(() {
    firestore = FakeFirebaseFirestore();
  });

  Future<void> seedSite(String id, {String name = 'Site'}) async {
    await firestore.doc('organizations/org-alpha/sites/$id').set({
      'organizationId': 'org-alpha',
      'projectId': 'project-1',
      'name': name,
      'code': 'CODE-$id',
      'status': 'active',
      'createdAt': Timestamp.now(),
      'updatedAt': Timestamp.now(),
    });
  }

  OrganizationUser worker(
    String uid, {
    String name = 'Worker',
    List<String> siteIds = const ['site-1'],
    WorkerType? workerType = WorkerType.subcontractor,
  }) {
    return OrganizationUser(
      uid: uid,
      name: name,
      email: '$uid@example.com',
      accountStatus: AccountStatus.active,
      role: AppRole.worker,
      workerType: workerType,
      organizationId: 'org-alpha',
      siteIds: siteIds,
    );
  }

  Widget wrap(
    _FakeApprovalService service, {
    AppRole? role = AppRole.foreman,
    String? organizationId = 'org-alpha',
    List<String> siteIds = const ['site-1'],
  }) {
    return ChangeNotifierProvider<SessionController>(
      create: (_) => _FakeSession(
        role: role,
        organizationId: organizationId,
        siteIds: siteIds,
      ),
      child: MaterialApp(
        locale: TestLocale.locale,
        supportedLocales: TestLocale.supported,
        localizationsDelegates: TestLocale.delegates,
        builder: TestLocale.builder,
        home: Scaffold(
          body: MyWorkersScreen(
            approvalService: service,
            siteRepositoryFor: (orgId) => SiteRepository(
              firestoreService: FirestoreService(firestore: firestore),
              organizationId: orgId,
            ),
          ),
        ),
      ),
    );
  }

  group('MyWorkersScreen (authorization)', () {
    testWidgets('a Foreman with no assigned site sees a clear message, not an '
        'empty list — regression test for the underlying bug this screen '
        'exists to surface: a Foreman approved with no site cannot use '
        'Daily Safety Meetings either', (tester) async {
      await tester.pumpWidget(wrap(_FakeApprovalService(), siteIds: const []));
      await tester.pumpAndSettle();

      expect(
        find.text(
          'You have not been assigned to a site yet. Ask your Site '
          'Manager to assign you one from Operations → your project → '
          'your site → Workforce.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('a Site Manager sees the same permission message', (
      tester,
    ) async {
      await tester.pumpWidget(
        wrap(_FakeApprovalService(), role: AppRole.siteManager),
      );
      await tester.pumpAndSettle();

      expect(
        find.text('My Workers is available to a Foreman assigned to a site.'),
        findsOneWidget,
      );
    });

    testWidgets('a Worker sees the same permission message', (tester) async {
      await tester.pumpWidget(
        wrap(_FakeApprovalService(), role: AppRole.worker),
      );
      await tester.pumpAndSettle();

      expect(
        find.text('My Workers is available to a Foreman assigned to a site.'),
        findsOneWidget,
      );
    });
  });

  group('MyWorkersScreen (list content)', () {
    testWidgets('shows a worker assigned to the Foreman\'s own site', (
      tester,
    ) async {
      await seedSite('site-1', name: 'North Yard');
      final service = _FakeApprovalService(
        users: [worker('worker-1', name: 'Alice')],
      );

      await tester.pumpWidget(wrap(service));
      await tester.pumpAndSettle();

      expect(find.text('Alice'), findsOneWidget);
      expect(find.textContaining('North Yard'), findsOneWidget);
    });

    testWidgets('does not show a worker assigned to a DIFFERENT site than the '
        'Foreman\'s own', (tester) async {
      final service = _FakeApprovalService(
        users: [
          worker('worker-1', name: 'Alice', siteIds: const ['site-2']),
        ],
      );

      await tester.pumpWidget(wrap(service));
      await tester.pumpAndSettle();

      expect(find.text('Alice'), findsNothing);
    });

    testWidgets('does not show a non-Worker role (e.g. another Foreman)', (
      tester,
    ) async {
      final service = _FakeApprovalService(
        users: [
          OrganizationUser(
            uid: 'foreman-2',
            name: 'Other Foreman',
            email: 'other@example.com',
            accountStatus: AccountStatus.active,
            role: AppRole.foreman,
            organizationId: 'org-alpha',
            siteIds: const ['site-1'],
          ),
        ],
      );

      await tester.pumpWidget(wrap(service));
      await tester.pumpAndSettle();

      expect(find.text('Other Foreman'), findsNothing);
    });

    testWidgets('shows an empty state when no workers are assigned', (
      tester,
    ) async {
      await tester.pumpWidget(wrap(_FakeApprovalService()));
      await tester.pumpAndSettle();

      expect(
        find.textContaining('No workers are assigned to your site'),
        findsOneWidget,
      );
    });
  });

  group('MyWorkersScreen (assigning a worker to an activity)', () {});

  group('MyWorkersScreen (list content, continued)', () {
    testWidgets('is a read-only roster: the retired manual-activity '
        'assignment section is gone', (tester) async {
      await tester.pumpWidget(wrap(_FakeApprovalService()));
      await tester.pumpAndSettle();
      expect(find.text('Activities'), findsNothing);
      expect(find.textContaining('Tap an activity'), findsNothing);
      expect(find.textContaining("Site Manager's schedule"), findsOneWidget);
    });

    testWidgets('surfaces a load failure without crashing', (tester) async {
      final service = _FakeApprovalService(
        listError: const DataException('Could not load workers.'),
      );

      await tester.pumpWidget(wrap(service));
      await tester.pumpAndSettle();

      expect(find.text('Could not load workers.'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('MyWorkersScreen in Kiswahili (320px, larger text)', () {
    testWidgets('a Foreman sees their workers with Kiswahili labels; names '
        'and site names stay as entered', (tester) async {
      TestLocale.use(const Locale('sw'), scale: 1.3);
      TestLocale.narrowPhone(tester);
      final sw = TestLocale.sw;
      await seedSite('site-1', name: 'Rosslyn');
      final service = _FakeApprovalService(
        users: [
          worker('w1', name: 'Amina Ali'),
          worker('w2', name: 'Peter Mwangi', workerType: WorkerType.contractor),
        ],
      );
      await tester.pumpWidget(wrap(service));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text(sw.navMyWorkers), findsOneWidget);
      expect(find.text(sw.mwSubtitle), findsOneWidget);
      expect(find.text(sw.orgWorkerCount(2)), findsOneWidget);
      expect(find.text(sw.mwAll), findsOneWidget);
      expect(find.text(sw.mwEverySite), findsOneWidget);
      expect(find.text('Amina Ali'), findsOneWidget);
      expect(
        find.text('${sw.workerTypeSubcontractor} · Rosslyn'),
        findsOneWidget,
      );
      expect(find.text('${sw.workerTypeContractor} · Rosslyn'), findsOneWidget);
    });

    for (final role in AppRole.values) {
      testWidgets('${role.name}: the right Kiswahili message when the screen '
          'does not apply', (tester) async {
        TestLocale.use(const Locale('sw'), scale: 1.3);
        TestLocale.narrowPhone(tester);
        final sw = TestLocale.sw;
        await tester.pumpWidget(
          wrap(
            _FakeApprovalService(),
            role: role,
            siteIds: role == AppRole.foreman ? const [] : const ['site-1'],
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(
          find.text(role == AppRole.foreman ? sw.mwNoSite : sw.mwForemanOnly),
          findsOneWidget,
        );
      });
    }

    testWidgets('no workers yet: the empty state is in Kiswahili', (
      tester,
    ) async {
      TestLocale.use(const Locale('sw'));
      await seedSite('site-1');
      await tester.pumpWidget(wrap(_FakeApprovalService()));
      await tester.pumpAndSettle();
      expect(find.text(TestLocale.sw.mwEmpty), findsOneWidget);
      expect(find.text(TestLocale.sw.orgWorkerCount(0)), findsOneWidget);
    });
  });
}
