import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:jva_safety/core/services/firestore_service.dart';
import 'package:jva_safety/core/services/session_controller.dart';
import 'package:jva_safety/features/authentication/data/account_approval_service.dart';
import 'package:jva_safety/features/authentication/domain/account_status.dart';
import 'package:jva_safety/features/authentication/domain/app_role.dart';
import 'package:jva_safety/features/authentication/domain/membership.dart';
import 'package:jva_safety/features/authentication/domain/organization_user.dart';
import 'package:jva_safety/features/authentication/domain/user_profile.dart';
import 'package:jva_safety/features/corrective_actions/data/corrective_action_repository.dart';
import 'package:jva_safety/features/hazards/data/hazard_repository.dart';
import 'package:jva_safety/features/hazards/presentation/hazards_management_screen.dart';
import 'package:jva_safety/features/organizations/data/organization_repository.dart';
import 'package:jva_safety/features/organizations/data/site_repository.dart';

import '../../helpers/test_locale.dart';

class _FakeSession extends SessionController {
  _FakeSession({required AppRole? role, String? organizationId})
    : _profile = UserProfile(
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
}

/// Returns a fixed set of organization users for the assignee picker.
class _FakeApprovalService extends AccountApprovalService {
  _FakeApprovalService(this.users);

  final List<OrganizationUser> users;

  @override
  Future<List<OrganizationUser>> listUsers({
    AccountStatus status = AccountStatus.active,
    String? organizationId,
  }) async => users;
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

  Future<void> seedHazard(
    String orgId,
    String id, {
    String category = 'electrical',
    String description = 'A hazard',
    String status = 'reported',
    String siteId = 'site-1',
    String? correctiveActionId,
    String? photoUrl,
    Map<String, Object?>? safetyPlanContext,
  }) async {
    await firestore.doc('organizations/$orgId/hazards/$id').set({
      'organizationId': orgId,
      'projectId': 'project-1',
      'siteId': siteId,
      'reportedByUid': 'worker-1',
      'category': category,
      'description': description,
      'photoUrl': photoUrl,
      'status': status,
      'correctiveActionId': correctiveActionId,
      'createdAt': Timestamp.now(),
      'updatedAt': Timestamp.now(),
      'safetyPlanContext': ?safetyPlanContext,
    });
  }

  Widget wrap({
    required AppRole? role,
    String? organizationId,
    AccountApprovalService? approvalService,
  }) {
    const fallbackOrganizationId = 'alpha';
    final resolvedOrganizationId = organizationId ?? fallbackOrganizationId;
    return ChangeNotifierProvider<SessionController>(
      create: (_) => _FakeSession(role: role, organizationId: organizationId),
      child: MaterialApp(
        locale: TestLocale.locale,
        supportedLocales: TestLocale.supported,
        localizationsDelegates: TestLocale.delegates,
        builder: TestLocale.builder,
        home: Scaffold(
          body: HazardsManagementScreen(
            repository: HazardRepository(
              firestoreService: FirestoreService(firestore: firestore),
              organizationId: resolvedOrganizationId,
            ),
            siteRepository: SiteRepository(
              firestoreService: FirestoreService(firestore: firestore),
              organizationId: resolvedOrganizationId,
            ),
            correctiveActionRepository: CorrectiveActionRepository(
              firestoreService: FirestoreService(firestore: firestore),
              organizationId: resolvedOrganizationId,
            ),
            organizationRepository: OrganizationRepository(
              firestoreService: FirestoreService(firestore: firestore),
            ),
            approvalService: approvalService,
          ),
        ),
      ),
    );
  }

  group('HazardsManagementScreen (reviewer)', () {
    testWidgets('shows every hazard across the organization', (tester) async {
      await seedOrg('alpha');
      await seedHazard('alpha', 'h1', description: 'Loose scaffolding');
      await seedHazard(
        'alpha',
        'h2',
        description: 'Live wire',
        status: 'closed',
      );

      await tester.pumpWidget(
        wrap(role: AppRole.siteManager, organizationId: 'alpha'),
      );
      await tester.pumpAndSettle();

      // Default filter is "Reported" — only h1 shows until "All" is picked.
      expect(find.text('Loose scaffolding'), findsOneWidget);
      expect(find.text('Live wire'), findsNothing);

      await tester.tap(find.text('All'));
      await tester.pumpAndSettle();

      expect(find.text('Loose scaffolding'), findsOneWidget);
      // The second hazard card can sit below the test screen's edge.
      await tester.scrollUntilVisible(
        find.text('Live wire'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Live wire'), findsOneWidget);
    });

    testWidgets('filtering by status narrows the list', (tester) async {
      await seedOrg('alpha');
      await seedHazard('alpha', 'h1', status: 'reported');
      await seedHazard('alpha', 'h2', status: 'closed');

      await tester.pumpWidget(
        wrap(role: AppRole.siteManager, organizationId: 'alpha'),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Closed'));
      await tester.pumpAndSettle();

      expect(find.byType(Card), findsOneWidget);
    });

    testWidgets('shows an empty state when there are no hazards', (
      tester,
    ) async {
      await seedOrg('alpha');

      await tester.pumpWidget(
        wrap(role: AppRole.siteManager, organizationId: 'alpha'),
      );
      await tester.pumpAndSettle();

      expect(find.text('No hazards have been reported yet.'), findsOneWidget);
    });

    testWidgets(
      'shows a filter-specific empty state when hazards exist but none '
      'match',
      (tester) async {
        await seedOrg('alpha');
        await seedHazard('alpha', 'h1', status: 'closed');

        await tester.pumpWidget(
          wrap(role: AppRole.siteManager, organizationId: 'alpha'),
        );
        await tester.pumpAndSettle();

        // Default filter is "Reported" — the one seeded hazard is closed.
        expect(find.text('No hazards match this filter.'), findsOneWidget);
      },
    );

    testWidgets(
      'a reported hazard offers Acknowledge, Create Corrective Action '
      'and Close Hazard',
      (tester) async {
        await seedOrg('alpha');
        await seedHazard('alpha', 'h1', status: 'reported');

        await tester.pumpWidget(
          wrap(role: AppRole.siteManager, organizationId: 'alpha'),
        );
        await tester.pumpAndSettle();

        expect(find.text('Acknowledge'), findsOneWidget);
        expect(find.text('Create Corrective Action'), findsOneWidget);
        expect(find.text('Close Hazard'), findsOneWidget);
      },
    );

    testWidgets('a closed hazard exposes no mutation actions', (tester) async {
      await seedOrg('alpha');
      await seedHazard('alpha', 'h1', status: 'closed');

      await tester.pumpWidget(
        wrap(role: AppRole.siteManager, organizationId: 'alpha'),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('All'));
      await tester.pumpAndSettle();

      expect(find.text('Acknowledge'), findsNothing);
      expect(find.text('Create Corrective Action'), findsNothing);
      expect(find.text('Close Hazard'), findsNothing);
      expect(find.text('Reopen'), findsNothing);
    });

    testWidgets('closing a hazard requires confirmation', (tester) async {
      await seedOrg('alpha');
      await seedHazard('alpha', 'h1', status: 'reported');

      await tester.pumpWidget(
        wrap(role: AppRole.siteManager, organizationId: 'alpha'),
      );
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Close Hazard'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Close Hazard'));
      await tester.pumpAndSettle();

      expect(find.text('Close Hazard?'), findsOneWidget);
      // Dismiss without confirming — the hazard must remain open.
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();

      final hazardDoc = await firestore
          .doc('organizations/alpha/hazards/h1')
          .get();
      expect(hazardDoc.data()!['status'], 'reported');
    });

    testWidgets('tapping a hazard opens its detail view', (tester) async {
      await seedOrg('alpha');
      await seedHazard(
        'alpha',
        'h1',
        description: 'Blocked fire exit',
        status: 'reported',
      );

      await tester.pumpWidget(
        wrap(role: AppRole.siteManager, organizationId: 'alpha'),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Blocked fire exit'));
      await tester.pumpAndSettle();

      expect(find.text('Blocked fire exit'), findsOneWidget);
      expect(find.text('Reported by'), findsOneWidget);
    });

    testWidgets('linked plan context is shown in the hazard detail view', (
      tester,
    ) async {
      await seedOrg('alpha');
      await seedHazard(
        'alpha',
        'h1',
        description: 'SYNTHETIC worker observed an unsecured edge',
        safetyPlanContext: {
          'planId': 'plan-1',
          'versionId': 'version-3',
          'versionNumber': 3,
          'activityItemId': 'activity-1',
          'activityName': 'SYNTHETIC roof work',
          'ahaItemId': 'aha-1',
          'ahaTitle': 'SYNTHETIC roof AHA',
          'hazardItemId': 'hazard-1',
          'hazardDescription': 'SYNTHETIC fall from roof',
          'riskRating': 'High',
        },
      );

      await tester.pumpWidget(
        wrap(role: AppRole.siteManager, organizationId: 'alpha'),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.text('SYNTHETIC worker observed an unsecured edge'),
      );
      await tester.pumpAndSettle();

      expect(
        find.textContaining(
          'Version 3 · SYNTHETIC roof work · SYNTHETIC roof AHA · '
          'SYNTHETIC fall from roof',
        ),
        findsOneWidget,
      );
    });

    testWidgets('detail view shows the linked corrective action reference', (
      tester,
    ) async {
      await seedOrg('alpha');
      await seedHazard(
        'alpha',
        'h1',
        status: 'correctiveActionCreated',
        correctiveActionId: 'action-1',
      );
      await firestore
          .doc('organizations/alpha/corrective_actions/action-1')
          .set({
            'organizationId': 'alpha',
            'projectId': 'project-1',
            'siteId': 'site-1',
            'hazardId': 'h1',
            'title': 'Fix the scaffolding',
            'description': 'Reinforce and inspect',
            'assignedTo': 'worker-2',
            'assignedBy': 'uid-1',
            'dueDate': Timestamp.fromDate(DateTime(2026, 10, 1)),
            'status': 'open',
            'evidenceRequired': false,
            'createdAt': Timestamp.now(),
            'updatedAt': Timestamp.now(),
          });

      await tester.pumpWidget(
        wrap(role: AppRole.siteManager, organizationId: 'alpha'),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('All'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('A hazard'));
      await tester.pumpAndSettle();

      expect(find.text('Fix the scaffolding'), findsOneWidget);
    });
  });

  group('HazardsManagementScreen (non-reviewer)', () {
    testWidgets('a worker is refused regardless of organization', (
      tester,
    ) async {
      await tester.pumpWidget(
        wrap(role: AppRole.worker, organizationId: 'alpha'),
      );
      await tester.pumpAndSettle();

      expect(
        find.text(
          'Hazard Management is available to Organization Administrators, '
          'Safety Managers and Foremen.',
        ),
        findsOneWidget,
      );
    });
  });

  group('HazardsManagementScreen (Safety Officer, Phase 2 read-only)', () {
    testWidgets('lists hazards org-wide but offers no Acknowledge, Create '
        'Corrective Action or Close', (tester) async {
      await seedOrg('alpha');
      await seedHazard('alpha', 'h1', description: 'Loose scaffolding');
      await seedHazard(
        'alpha',
        'h2',
        description: 'Open trench',
        status: 'acknowledged',
        siteId: 'site-2',
      );

      await tester.pumpWidget(
        wrap(role: AppRole.safetyOfficer, organizationId: 'alpha'),
      );
      await tester.pumpAndSettle();
      expect(find.text('Hazard Management'), findsOneWidget);
      expect(find.text('Loose scaffolding'), findsOneWidget);

      await tester.tap(find.text('All'));
      await tester.pumpAndSettle();
      expect(find.text('Acknowledge'), findsNothing);
      expect(find.text('Create Corrective Action'), findsNothing);
      expect(find.text('Close Hazard'), findsNothing);
    });
  });

  group('Create Corrective Action — assignee eligibility', () {
    OrganizationUser person(
      String uid,
      String name, {
      AppRole? role = AppRole.worker,
      MembershipStatus? membershipStatus = MembershipStatus.active,
      AccountStatus accountStatus = AccountStatus.active,
    }) => OrganizationUser(
      uid: uid,
      name: name,
      email: '$uid@example.com',
      accountStatus: accountStatus,
      role: role,
      membershipStatus: membershipStatus,
      organizationId: 'alpha',
      siteIds: const ['site-1'],
    );

    Future<void> openForm(
      WidgetTester tester,
      List<OrganizationUser> users,
    ) async {
      tester.view.physicalSize = const Size(1200, 2600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await seedOrg('alpha');
      await seedHazard('alpha', 'h1', status: 'reported');
      await tester.pumpWidget(
        wrap(
          role: AppRole.siteManager,
          organizationId: 'alpha',
          approvalService: _FakeApprovalService(users),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.text(
          TestLocale.locale == null
              ? 'Create Corrective Action'
              : TestLocale.sw.hzCreateCa,
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('offers only active, non-Safety-Officer members with a known '
        'role — Safety Officers, suspended or inactive memberships and '
        'incomplete records are absent', (tester) async {
      await openForm(tester, [
        person('w-ok', 'Wanjiru Active'),
        person('fm-ok', 'Fred Foreman', role: AppRole.foreman),
        person('so', 'Sofia Safety', role: AppRole.safetyOfficer),
        person(
          'w-susp',
          'Sam Suspended',
          membershipStatus: MembershipStatus.suspended,
        ),
        person(
          'w-inactive',
          'Ian Inactive',
          accountStatus: AccountStatus.suspended,
        ),
        person('w-nostatus', 'Mo NoStatus', membershipStatus: null),
        person('w-norole', 'Una Unknown', role: null),
      ]);

      expect(find.text('Wanjiru Active'), findsOneWidget);
      expect(find.text('Fred Foreman'), findsOneWidget);
      for (final hidden in [
        'Sofia Safety',
        'Sam Suspended',
        'Ian Inactive',
        'Mo NoStatus',
        'Una Unknown',
      ]) {
        expect(find.text(hidden), findsNothing, reason: hidden);
      }
    });

    testWidgets('with no eligible member, the form says so rather than '
        'offering an ineligible one', (tester) async {
      await openForm(tester, [
        person('so', 'Sofia Safety', role: AppRole.safetyOfficer),
        person(
          'w-susp',
          'Sam Suspended',
          membershipStatus: MembershipStatus.suspended,
        ),
      ]);

      expect(
        find.text('No eligible worker is assigned to this site yet.'),
        findsOneWidget,
      );
      expect(find.text('Sofia Safety'), findsNothing);
      expect(find.text('Sam Suspended'), findsNothing);
    });
    testWidgets('PHASE 3c: the assignment form is in Kiswahili; names stay '
        'as recorded', (tester) async {
      TestLocale.use(const Locale('sw'), scale: 1.3);
      await openForm(tester, [
        person('w-ok', 'Wanjiru Active'),
        person('fm-ok', 'Fred Foreman', role: AppRole.foreman),
      ]);
      final sw = TestLocale.sw;

      expect(find.text(sw.caNew), findsWidgets);
      expect(find.text(sw.caWhatNeedsDoing), findsOneWidget);
      expect(find.text(sw.caWhoAndWhen), findsOneWidget);
      expect(find.text(sw.caEvidenceRequiredTitle), findsOneWidget);
      expect(find.text('Wanjiru Active'), findsOneWidget);
      expect(find.text(sw.roleForeman), findsWidgets);
      expect(find.text('New Corrective Action'), findsNothing);
      expect(tester.takeException(), isNull);

      // And on a 320px phone.
      TestLocale.narrowPhone(tester, height: 2600);
      await tester.pumpAndSettle();
      expect(find.text(sw.caWhoAndWhen), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('PHASE 3c: with no eligible member the form says so in '
        'Kiswahili', (tester) async {
      TestLocale.use(const Locale('sw'), scale: 1.3);
      await openForm(tester, [
        person('so', 'Sofia Safety', role: AppRole.safetyOfficer),
      ]);

      expect(find.text(TestLocale.sw.caNoEligible), findsOneWidget);
      expect(find.text('Sofia Safety'), findsNothing);
    });
  });

  group('PHASE 3c: in Kiswahili', () {
    final sw = TestLocale.sw;

    testWidgets('a Site Manager sees the list, statuses and actions in '
        'Kiswahili at 320px and 1.3× text; descriptions stay as written', (
      tester,
    ) async {
      TestLocale.use(const Locale('sw'), scale: 1.3);
      TestLocale.narrowPhone(tester);
      await seedOrg('alpha');
      await seedHazard('alpha', 'h1', description: 'Loose scaffolding');

      await tester.pumpWidget(
        wrap(role: AppRole.siteManager, organizationId: 'alpha'),
      );
      await tester.pumpAndSettle();

      expect(find.text(sw.hzMgmtTitle), findsOneWidget);
      expect(find.text(sw.hzFilterAll), findsOneWidget);
      expect(find.text('Loose scaffolding'), findsOneWidget);
      expect(find.text(sw.hzAcknowledge), findsOneWidget);
      expect(find.text(sw.hzCreateCa), findsOneWidget);
      expect(find.text('Acknowledge'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('closing asks for confirmation in Kiswahili; cancelling '
        'leaves the hazard open', (tester) async {
      TestLocale.use(const Locale('sw'), scale: 1.3);
      TestLocale.narrowPhone(tester);
      await seedOrg('alpha');
      await seedHazard('alpha', 'h1');

      await tester.pumpWidget(
        wrap(role: AppRole.siteManager, organizationId: 'alpha'),
      );
      await tester.pumpAndSettle();

      final close = find.text(sw.hzClose);
      await tester.ensureVisible(close);
      await tester.pumpAndSettle();
      await tester.tap(close);
      await tester.pumpAndSettle();

      expect(find.text(sw.hzCloseConfirmTitle), findsOneWidget);
      expect(find.text(sw.hzCloseConfirmBody), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.tap(find.text(sw.commonCancel));
      await tester.pumpAndSettle();

      final doc = await firestore.doc('organizations/alpha/hazards/h1').get();
      expect(doc.data()!['status'], 'reported');
    });

    testWidgets('the empty and no-match states are in Kiswahili', (
      tester,
    ) async {
      TestLocale.use(const Locale('sw'));
      await seedOrg('alpha');

      await tester.pumpWidget(
        wrap(role: AppRole.siteManager, organizationId: 'alpha'),
      );
      await tester.pumpAndSettle();
      expect(find.text(sw.hzNoneYet), findsOneWidget);

      await seedHazard('alpha', 'h1', status: 'closed');
      await tester.pumpAndSettle();
      expect(find.text(sw.hzNoMatch), findsOneWidget);

      await tester.tap(find.text(sw.hazardStatusClosed).first);
      await tester.pumpAndSettle();
      expect(find.text('A hazard'), findsOneWidget);
    });

    testWidgets('the Safety Officer reads the list but gets no actions', (
      tester,
    ) async {
      TestLocale.use(const Locale('sw'), scale: 1.3);
      TestLocale.narrowPhone(tester);
      await seedOrg('alpha');
      await seedHazard('alpha', 'h1', description: 'Open trench');

      await tester.pumpWidget(
        wrap(role: AppRole.safetyOfficer, organizationId: 'alpha'),
      );
      await tester.pumpAndSettle();

      expect(find.text('Open trench'), findsOneWidget);
      expect(find.text(sw.hzAcknowledge), findsNothing);
      expect(find.text(sw.hzCreateCa), findsNothing);
      expect(find.text(sw.hzClose), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a worker is refused in Kiswahili', (tester) async {
      TestLocale.use(const Locale('sw'), scale: 1.3);
      TestLocale.narrowPhone(tester);
      await tester.pumpWidget(
        wrap(role: AppRole.worker, organizationId: 'alpha'),
      );
      await tester.pumpAndSettle();

      expect(find.text(sw.hzMgmtUnavailable), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the detail view labels are in Kiswahili', (tester) async {
      TestLocale.use(const Locale('sw'), scale: 1.3);
      TestLocale.narrowPhone(tester);
      await seedOrg('alpha');
      await seedHazard('alpha', 'h1', description: 'Blocked fire exit');

      await tester.pumpWidget(
        wrap(role: AppRole.siteManager, organizationId: 'alpha'),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Blocked fire exit'));
      await tester.pumpAndSettle();

      expect(find.text(sw.hzDetailsTitle), findsAtLeastNWidgets(1));
      expect(find.text('Blocked fire exit'), findsAtLeastNWidgets(1));
      expect(tester.takeException(), isNull);
    });
  });
}
