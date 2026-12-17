import 'dart:async';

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
import 'package:jva_safety/features/authentication/domain/officer_title.dart';
import 'package:jva_safety/features/authentication/domain/membership.dart';
import 'package:jva_safety/features/authentication/domain/pending_account.dart';
import 'package:jva_safety/features/authentication/domain/user_profile.dart';
import 'package:jva_safety/features/authentication/domain/worker_type.dart';
import 'package:jva_safety/features/authentication/presentation/pending_approvals_screen.dart';
import 'package:jva_safety/features/organizations/data/organization_repository.dart';
import 'package:jva_safety/features/organizations/data/site_repository.dart';

import '../../helpers/test_locale.dart';

/// A fake approval service.
///
/// Subclasses the real service rather than introducing a mocking package,
/// following the repo's existing pattern of injectable services whose
/// Firebase dependency resolves lazily ([AuthService], [FirestoreService]).
/// The superclass constructor is invoked with no FirebaseFunctions, which is
/// safe precisely because that resolution is lazy — nothing here touches
/// Firebase.
class _FakeApprovalService extends AccountApprovalService {
  _FakeApprovalService({
    this.accounts = const [],
    this.listError,
    this.decisionError,
  });

  List<PendingAccount> accounts;
  AppException? listError;
  AppException? decisionError;

  /// When set, the list call waits on this instead of returning at once, so
  /// a test can observe the in-flight frame.
  Completer<List<PendingAccount>>? listGate;

  final List<String> rejectedUids = [];
  final List<
    ({
      String uid,
      AppRole role,
      WorkerType? workerType,
      String? organizationId,
      List<String>? siteIds,
    })
  >
  approvedCalls = [];
  int listCallCount = 0;

  @override
  Future<List<PendingAccount>> listPendingApprovals() async {
    listCallCount++;
    final error = listError;
    if (error != null) throw error;
    final gate = listGate;
    if (gate != null) return gate.future;
    return accounts;
  }

  OfficerTitle? approvedTitle;

  @override
  Future<void> approve(
    String uid, {
    required AppRole role,
    WorkerType? workerType,
    String? organizationId,
    List<String>? siteIds,
    OfficerTitle? officerTitle,
  }) async {
    approvedTitle = officerTitle;
    final error = decisionError;
    if (error != null) throw error;
    approvedCalls.add((
      uid: uid,
      role: role,
      workerType: workerType,
      organizationId: organizationId,
      siteIds: siteIds,
    ));
  }

  @override
  Future<void> reject(String uid) async {
    final error = decisionError;
    if (error != null) throw error;
    rejectedUids.add(uid);
  }
}

/// A session controller reporting a fixed profile/membership, so the
/// screen's own capability check can be exercised without Firebase.
class _FakeSession extends SessionController {
  _FakeSession({
    required AppRole? role,
    bool noActiveOrganization = false,
    List<String>? extraOrganizationIds,
    List<String> reviewerSiteIds = const [],
  }) : _profile = UserProfile(
         uid: 'approver-uid',
         name: 'Approver',
         email: 'approver@example.com',
         accountStatus: AccountStatus.active,
         // platformRole is admin-only now; every other role lives on the
         // active Membership instead — except a Site Manager approved with
         // no organization yet, signalled by this transient marker (see
         // account_approval.ts's approveAccount), which
         // [noActiveOrganization] simulates for a siteManager role.
         platformRole: role == AppRole.admin
             ? role
             : (noActiveOrganization && role == AppRole.siteManager
                   ? AppRole.siteManager
                   : null),
       ),
       // An Admin has no organization of its own — matching the real
       // bootstrap shape, and exercising that the screen does not assume
       // every reviewer has one. [noActiveOrganization] additionally forces
       // this for a non-Admin role, to exercise the "reviewer has a role
       // but genuinely no organization to act in yet" case.
       _memberships =
           role == null || role == AppRole.admin || noActiveOrganization
           ? const []
           : [
               Membership(
                 organizationId: 'jv-alma-cis',
                 role: role,
                 status: MembershipStatus.active,
                 siteIds: reviewerSiteIds,
               ),
               // Simulates a reviewer holding the same authorized role in a
               // second organization, for the org-picker's "which of my
               // organizations" case.
               for (final organizationId in extraOrganizationIds ?? const [])
                 Membership(
                   organizationId: organizationId,
                   role: role,
                   status: MembershipStatus.active,
                 ),
             ];

  final UserProfile _profile;
  final List<Membership> _memberships;

  Membership? get _membership =>
      _memberships.isEmpty ? null : _memberships.first;

  @override
  UserProfile? get profile => _profile;

  @override
  String? get activeOrganizationId => _membership?.organizationId;

  @override
  Membership? get activeMembership => _membership;

  @override
  List<Membership> get memberships => _memberships;

  @override
  Membership? membershipFor(String organizationId) {
    for (final membership in _memberships) {
      if (membership.organizationId == organizationId) return membership;
    }
    return null;
  }
}

void main() {
  late FakeFirebaseFirestore firestore;

  setUp(() {
    firestore = FakeFirebaseFirestore();
  });

  PendingAccount account(String uid, {String? name}) {
    return PendingAccount(
      uid: uid,
      name: name ?? 'Pending $uid',
      email: '$uid@example.com',
      phone: '+254700000000',
      submittedAt: DateTime(2026, 5, 4),
    );
  }

  Future<void> seedOrg(
    String id, {
    String name = 'Org',
    String code = 'CODE',
  }) async {
    await firestore.doc('organizations/$id').set({
      'name': name,
      'code': code,
      'status': 'active',
      'createdAt': Timestamp.now(),
      'updatedAt': Timestamp.now(),
    });
  }

  Future<void> seedSite(
    String organizationId,
    String id, {
    String name = 'Site',
    String projectId = 'project-1',
  }) async {
    await firestore.doc('organizations/$organizationId/sites/$id').set({
      'organizationId': organizationId,
      'projectId': projectId,
      'name': name,
      'code': 'CODE-$id',
      'status': 'active',
      'createdAt': Timestamp.now(),
      'updatedAt': Timestamp.now(),
    });
  }

  Widget wrap(
    AccountApprovalService service, {
    AppRole? reviewerRole = AppRole.siteManager,
    bool noActiveOrganization = false,
    List<String>? extraOrganizationIds,
    List<String> reviewerSiteIds = const [],
  }) {
    return ChangeNotifierProvider<SessionController>(
      create: (_) => _FakeSession(
        role: reviewerRole,
        noActiveOrganization: noActiveOrganization,
        extraOrganizationIds: extraOrganizationIds,
        reviewerSiteIds: reviewerSiteIds,
      ),
      child: MaterialApp(
        locale: TestLocale.locale,
        supportedLocales: TestLocale.supported,
        localizationsDelegates: TestLocale.delegates,
        builder: TestLocale.builder,
        home: Scaffold(
          body: PendingApprovalsScreen(
            service: service,
            organizationRepository: OrganizationRepository(
              firestoreService: FirestoreService(firestore: firestore),
            ),
            siteRepositoryFor: (organizationId) => SiteRepository(
              firestoreService: FirestoreService(firestore: firestore),
              organizationId: organizationId,
            ),
          ),
        ),
      ),
    );
  }

  /// Taps Approve on the first matching card, then confirms the role dialog
  /// with its default selection (or picks [role] first if given).
  Future<void> approveViaDialog(WidgetTester tester, {AppRole? role}) async {
    await tester.tap(find.widgetWithText(ElevatedButton, 'Approve').first);
    await tester.pumpAndSettle();

    if (role != null) {
      await tester.ensureVisible(find.text(role.label).last);
      await tester.tap(find.text(role.label).last);
      await tester.pumpAndSettle();
    }

    await tester.tap(find.widgetWithText(ElevatedButton, 'Approve').last);
    await tester.pumpAndSettle();
  }

  group('PendingApprovalsScreen (no active organization)', () {
    testWidgets('a Site Manager with no active organization yet sees a clear '
        'message instead of a failed round-trip when attempting to '
        'approve — regression test for organizationId silently omitted '
        'from the request, surfacing only as a generic server error', (
      tester,
    ) async {
      final service = _FakeApprovalService(accounts: [account('alice')]);

      await tester.pumpWidget(wrap(service, noActiveOrganization: true));
      await tester.pumpAndSettle();

      // The transient-marker fallback lets them see the queue at all —
      // this is not the "no permission" case.
      expect(
        find.text('You do not have permission to review accounts.'),
        findsNothing,
      );
      expect(find.text('Pending Approvals'), findsOneWidget);

      await approveViaDialog(tester);

      expect(
        find.textContaining('No organisation has been set up yet'),
        findsOneWidget,
      );
      expect(service.approvedCalls, isEmpty);
    });
  });

  group('PendingApprovalsScreen (approver)', () {
    testWidgets('lists each pending account with the review details', (
      tester,
    ) async {
      final service = _FakeApprovalService(
        accounts: [account('alice'), account('bob')],
      );

      await tester.pumpWidget(wrap(service));
      await tester.pumpAndSettle();

      expect(find.text('Pending Approvals'), findsOneWidget);
      expect(find.text('Pending alice'), findsOneWidget);
      expect(find.text('alice@example.com'), findsOneWidget);
      expect(find.text('Pending bob'), findsOneWidget);
      expect(find.textContaining('Submitted 2026-05-04'), findsNWidgets(2));
    });

    testWidgets('shows an empty state when nothing awaits review', (
      tester,
    ) async {
      await tester.pumpWidget(wrap(_FakeApprovalService()));
      await tester.pumpAndSettle();

      expect(find.text('No accounts are waiting for review.'), findsOneWidget);
    });

    testWidgets('shows a loading indicator while the queue loads', (
      tester,
    ) async {
      // Held open explicitly so the in-flight frame is observable; the other
      // fakes resolve immediately and would never render one.
      final gate = Completer<List<PendingAccount>>();
      final service = _FakeApprovalService()..listGate = gate;

      await tester.pumpWidget(wrap(service));
      await tester.pump();

      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.text('No accounts are waiting for review.'), findsNothing);

      gate.complete([account('alice')]);
      await tester.pumpAndSettle();

      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.text('Pending alice'), findsOneWidget);
    });

    testWidgets(
      'approving opens a role dialog, then calls the callable with that '
      "account's uid and the chosen role",
      (tester) async {
        final service = _FakeApprovalService(accounts: [account('alice')]);

        await tester.pumpWidget(wrap(service));
        await tester.pumpAndSettle();

        await approveViaDialog(tester, role: AppRole.foreman);

        expect(service.approvedCalls, hasLength(1));
        expect(service.approvedCalls.single.uid, 'alice');
        expect(service.approvedCalls.single.role, AppRole.foreman);
        expect(service.rejectedUids, isEmpty);
        // The decided account leaves the queue.
        expect(find.text('Pending alice'), findsNothing);
      },
    );

    testWidgets('cancelling the role dialog leaves the account in the queue', (
      tester,
    ) async {
      final service = _FakeApprovalService(accounts: [account('alice')]);

      await tester.pumpWidget(wrap(service));
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(ElevatedButton, 'Approve').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();

      expect(service.approvedCalls, isEmpty);
      expect(find.text('Pending alice'), findsOneWidget);
    });

    testWidgets(
      'a Site Manager reviewer is only offered Foreman, never their own or '
      'a higher role',
      (tester) async {
        final service = _FakeApprovalService(accounts: [account('alice')]);

        await tester.pumpWidget(
          wrap(service, reviewerRole: AppRole.siteManager),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.widgetWithText(ElevatedButton, 'Approve').first);
        await tester.pumpAndSettle();
        // Every grantable role is listed in the dialog itself.
        expect(find.text(AppRole.admin.label), findsNothing);
        expect(find.text(AppRole.siteManager.label), findsNothing);
        expect(find.text(AppRole.worker.label), findsNothing);
        expect(find.text(AppRole.foreman.label), findsWidgets);
      },
    );

    testWidgets(
      'a Site Manager approving a Foreman is offered a site picker, and '
      'the checked site(s) are sent alongside the approval — regression '
      'test for a Foreman approved with no site, who could never open '
      'Daily Safety Meetings (DailySafetyMeetingScreen requires a '
      'non-empty membership.siteIds)',
      (tester) async {
        await seedOrg('jv-alma-cis', name: 'JV Alma CIS', code: 'JV-1');
        await seedSite('jv-alma-cis', 'site-1', name: 'North Yard');
        await seedSite('jv-alma-cis', 'site-2', name: 'South Yard');
        final service = _FakeApprovalService(accounts: [account('alice')]);

        await tester.pumpWidget(
          wrap(service, reviewerRole: AppRole.siteManager),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(ElevatedButton, 'Approve').first);
        await tester.pumpAndSettle();

        // The role dropdown already defaults to the only grantable role
        // (Foreman) for a Site Manager, so the site picker should already
        // be showing without any extra interaction.
        expect(find.text('North Yard'), findsOneWidget);
        expect(find.text('South Yard'), findsOneWidget);

        await tester.tap(find.text('North Yard'));
        await tester.pumpAndSettle();

        await tester.tap(find.widgetWithText(ElevatedButton, 'Approve').last);
        await tester.pumpAndSettle();

        expect(service.approvedCalls.single.siteIds, ['site-1']);
      },
    );

    testWidgets(
      'a Foreman approving a Worker is offered a site picker scoped to '
      'the Foreman\'s OWN site(s) only, never every site in the '
      'organization — regression test for a Worker approved with no '
      'site, who could never be assigned to any activity '
      '(assignWorkerToActivity requires the worker\'s own siteIds to '
      'already contain the activity\'s site)',
      (tester) async {
        await seedOrg('jv-alma-cis', name: 'JV Alma CIS', code: 'JV-1');
        await seedSite('jv-alma-cis', 'site-1', name: 'North Yard');
        await seedSite('jv-alma-cis', 'site-2', name: 'South Yard');
        final service = _FakeApprovalService(accounts: [account('alice')]);

        await tester.pumpWidget(
          wrap(
            service,
            reviewerRole: AppRole.foreman,
            reviewerSiteIds: ['site-1'],
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(ElevatedButton, 'Approve').first);
        await tester.pumpAndSettle();

        // The role dropdown already defaults to the only grantable role
        // (Worker) for a Foreman, so the site picker should already be
        // showing without any extra interaction — scoped to only the
        // Foreman's own site, never South Yard.
        expect(find.text('North Yard'), findsOneWidget);
        expect(find.text('South Yard'), findsNothing);

        await tester.tap(find.text('North Yard'));
        await tester.pumpAndSettle();

        await tester.tap(find.widgetWithText(ElevatedButton, 'Approve').last);
        await tester.pumpAndSettle();

        expect(service.approvedCalls.single.siteIds, ['site-1']);
      },
    );

    testWidgets('the site picker is not shown when approving a role other than '
        'Foreman', (tester) async {
      await seedSite('jv-alma-cis', 'site-1', name: 'North Yard');
      final service = _FakeApprovalService(accounts: [account('alice')]);

      // An Admin approving Site Manager never needs a site picker — only
      // a Foreman grant does.
      await tester.pumpWidget(wrap(service, reviewerRole: AppRole.admin));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ElevatedButton, 'Approve').first);
      await tester.pumpAndSettle();

      expect(find.text('North Yard'), findsNothing);
    });

    testWidgets('rejecting calls the callable with that account\'s uid', (
      tester,
    ) async {
      final service = _FakeApprovalService(accounts: [account('bob')]);

      await tester.pumpWidget(wrap(service));
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(OutlinedButton, 'Reject'));
      await tester.pumpAndSettle();

      expect(service.rejectedUids, ['bob']);
      expect(service.approvedCalls, isEmpty);
    });

    testWidgets('approving one row leaves the others alone', (tester) async {
      final service = _FakeApprovalService(
        accounts: [account('alice'), account('bob')],
      );

      await tester.pumpWidget(wrap(service));
      await tester.pumpAndSettle();

      await approveViaDialog(tester);

      expect(service.approvedCalls.map((c) => c.uid), ['alice']);
      expect(find.text('Pending bob'), findsOneWidget);
    });

    testWidgets('surfaces a load failure without crashing', (tester) async {
      final service = _FakeApprovalService(
        listError: const NetworkException('Network error. Try again.'),
      );

      await tester.pumpWidget(wrap(service));
      await tester.pumpAndSettle();

      expect(find.text('Network error. Try again.'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('surfaces a refused decision and keeps the row', (
      tester,
    ) async {
      final service = _FakeApprovalService(
        accounts: [account('alice')],
        decisionError: const PermissionDeniedException(
          'You do not have permission to do that.',
        ),
      );

      await tester.pumpWidget(wrap(service));
      await tester.pumpAndSettle();

      await approveViaDialog(tester);

      expect(
        find.text('You do not have permission to do that.'),
        findsOneWidget,
      );
      // A refused approval must not optimistically remove the account.
      expect(find.text('Pending alice'), findsOneWidget);
    });

    testWidgets('refresh re-queries the queue', (tester) async {
      final service = _FakeApprovalService(accounts: [account('alice')]);

      await tester.pumpWidget(wrap(service));
      await tester.pumpAndSettle();
      expect(service.listCallCount, 1);

      await tester.tap(find.byTooltip('Refresh'));
      await tester.pumpAndSettle();

      expect(service.listCallCount, 2);
    });

    testWidgets('action buttons meet the 48px field touch target', (
      tester,
    ) async {
      final service = _FakeApprovalService(accounts: [account('alice')]);

      await tester.pumpWidget(wrap(service));
      await tester.pumpAndSettle();

      expect(
        tester.getSize(find.widgetWithText(ElevatedButton, 'Approve')).height,
        greaterThanOrEqualTo(48),
      );
      expect(
        tester.getSize(find.widgetWithText(OutlinedButton, 'Reject')).height,
        greaterThanOrEqualTo(48),
      );
    });

    testWidgets('lays out without overflow on a small mobile viewport', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final service = _FakeApprovalService(
        accounts: [account('alice'), account('bob')],
      );

      await tester.pumpWidget(wrap(service));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
    });
  });

  group('PendingApprovalsScreen (Admin reviewer)', () {
    testWidgets(
      'is prompted for an organization, unlike an org-scoped reviewer',
      (tester) async {
        await seedOrg('org-1', name: 'Test Org', code: '12345');
        final service = _FakeApprovalService(accounts: [account('alice')]);

        await tester.pumpWidget(wrap(service, reviewerRole: AppRole.admin));
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(ElevatedButton, 'Approve').first);
        await tester.pumpAndSettle();

        expect(find.text('Organization (optional)'), findsOneWidget);
        expect(find.text('Organization ID'), findsNothing);
      },
    );

    testWidgets(
      'an org-scoped reviewer with a single membership sees no organization '
      'picker at all — PHASE 1 (single-company model): the choice is '
      'resolved silently rather than shown as a picker with one, pointless '
      'option, unlike the Admin\'s optional picker over every organization',
      (tester) async {
        await seedOrg('jv-alma-cis', name: 'JV Alma CIS', code: 'JV-1');
        final service = _FakeApprovalService(accounts: [account('alice')]);

        await tester.pumpWidget(
          wrap(service, reviewerRole: AppRole.siteManager),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(ElevatedButton, 'Approve').first);
        await tester.pumpAndSettle();

        expect(find.text('Organization (optional)'), findsNothing);
        expect(find.text('Organization'), findsNothing);
        expect(find.text('JV Alma CIS'), findsNothing);
      },
    );

    testWidgets(
      'a Site Manager of two organizations can pick either one, and the '
      'chosen organization id — not whichever happened to be active — is '
      'what gets sent to the callable',
      (tester) async {
        await seedOrg('jv-alma-cis', name: 'JV Alma CIS', code: 'JV-1');
        await seedOrg('jv-second-site', name: 'JV Second Site', code: 'JV-2');
        final service = _FakeApprovalService(accounts: [account('alice')]);

        await tester.pumpWidget(
          wrap(
            service,
            reviewerRole: AppRole.siteManager,
            extraOrganizationIds: const ['jv-second-site'],
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(ElevatedButton, 'Approve').first);
        await tester.pumpAndSettle();

        // Defaults to the first (here, also the "active") organization.
        expect(find.text('JV Alma CIS'), findsOneWidget);

        expect(find.text('JV Second Site'), findsOneWidget);
        await tester.ensureVisible(find.text('JV Second Site').last);
        await tester.tap(find.text('JV Second Site').last);
        await tester.pumpAndSettle();

        await tester.tap(find.widgetWithText(ElevatedButton, 'Approve').last);
        await tester.pumpAndSettle();

        expect(service.approvedCalls.single.organizationId, 'jv-second-site');
      },
    );

    testWidgets('the dropdown shows organization name and code, never a '
        'raw Firestore document id', (tester) async {
      await seedOrg('aImNf59EoZ99hNQms2YR', name: 'Test Org', code: '12345');
      final service = _FakeApprovalService(accounts: [account('alice')]);

      await tester.pumpWidget(wrap(service, reviewerRole: AppRole.admin));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ElevatedButton, 'Approve').first);
      await tester.pumpAndSettle();

      // Every organization is listed: its name, with its code in the
      // badge and on the line underneath.
      expect(find.text('Test Org'), findsOneWidget);
      expect(find.text('12345'), findsWidgets);
      expect(find.text('aImNf59EoZ99hNQms2YR'), findsNothing);
    });

    testWidgets('approving with no organization selected leaves organizationId '
        'unset — the common case for an Admin who does not know which '
        'organization a Site Manager belongs to', (tester) async {
      final service = _FakeApprovalService(accounts: [account('alice')]);

      await tester.pumpWidget(wrap(service, reviewerRole: AppRole.admin));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ElevatedButton, 'Approve').first);
      await tester.pumpAndSettle();

      // No organization picked; submitting still succeeds.
      await tester.tap(find.widgetWithText(ElevatedButton, 'Approve').last);
      await tester.pumpAndSettle();

      expect(service.approvedCalls, hasLength(1));
      expect(service.approvedCalls.single.organizationId, isNull);
    });

    testWidgets(
      'approving supplies the selected organization\'s Firestore document '
      'id, never its code or name',
      (tester) async {
        await seedOrg('aImNf59EoZ99hNQms2YR', name: 'Test Org', code: '12345');
        final service = _FakeApprovalService(accounts: [account('alice')]);

        await tester.pumpWidget(wrap(service, reviewerRole: AppRole.admin));
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(ElevatedButton, 'Approve').first);
        await tester.pumpAndSettle();

        await tester.ensureVisible(find.text('Test Org').last);
        await tester.tap(find.text('Test Org').last);
        await tester.pumpAndSettle();

        await tester.tap(find.widgetWithText(ElevatedButton, 'Approve').last);
        await tester.pumpAndSettle();

        expect(service.approvedCalls, hasLength(1));
        expect(
          service.approvedCalls.single.organizationId,
          'aImNf59EoZ99hNQms2YR',
        );
        expect(service.approvedCalls.single.organizationId, isNot('12345'));
      },
    );

    testWidgets(
      'choosing a different organization from the dropdown sends that '
      "organization's document id",
      (tester) async {
        await seedOrg('org-alpha', name: 'Alpha Org', code: 'ALPHA');
        await seedOrg('org-beta', name: 'Beta Org', code: 'BETA');
        final service = _FakeApprovalService(accounts: [account('alice')]);

        await tester.pumpWidget(wrap(service, reviewerRole: AppRole.admin));
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(ElevatedButton, 'Approve').first);
        await tester.pumpAndSettle();

        await tester.ensureVisible(find.text('Beta Org').last);
        await tester.tap(find.text('Beta Org').last);
        await tester.pumpAndSettle();

        await tester.tap(find.widgetWithText(ElevatedButton, 'Approve').last);
        await tester.pumpAndSettle();

        expect(service.approvedCalls, hasLength(1));
        expect(service.approvedCalls.single.organizationId, 'org-beta');
      },
    );

    testWidgets('may grant Site Manager, but never Admin itself', (
      tester,
    ) async {
      final service = _FakeApprovalService(accounts: [account('alice')]);

      await tester.pumpWidget(wrap(service, reviewerRole: AppRole.admin));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ElevatedButton, 'Approve').first);
      await tester.pumpAndSettle();
      expect(find.text(AppRole.siteManager.label), findsWidgets);
      expect(find.text(AppRole.foreman.label), findsNothing);
      expect(find.text(AppRole.worker.label), findsNothing);
      expect(find.text(AppRole.admin.label), findsNothing);
    });

    testWidgets('may grant Safety Officer, which requires an organization and '
        'sends no sites', (tester) async {
      await seedOrg('org-jv', name: 'JV ALMA CIS', code: 'JVA');
      final service = _FakeApprovalService(accounts: [account('alice')]);

      await tester.pumpWidget(wrap(service, reviewerRole: AppRole.admin));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ElevatedButton, 'Approve').first);
      await tester.pumpAndSettle();

      expect(find.text(AppRole.safetyOfficer.label), findsOneWidget);
      await tester.ensureVisible(find.text(AppRole.safetyOfficer.label));
      await tester.tap(find.text(AppRole.safetyOfficer.label));
      await tester.pumpAndSettle();

      // No organization picked: the dialog refuses to submit.
      await tester.tap(find.widgetWithText(ElevatedButton, 'Approve').last);
      await tester.pumpAndSettle();
      expect(service.approvedCalls, isEmpty);
      expect(
        find.text('Choose the organization this Safety Officer covers.'),
        findsOneWidget,
      );

      await tester.ensureVisible(find.text('JV ALMA CIS').last);
      await tester.tap(find.text('JV ALMA CIS').last);
      await tester.pumpAndSettle();

      // No title chosen yet: still refused.
      await tester.tap(find.widgetWithText(ElevatedButton, 'Approve').last);
      await tester.pumpAndSettle();
      expect(service.approvedCalls, isEmpty);

      final title = find.text('Safety Officer (Site Engineer)');
      await tester.ensureVisible(title);
      await tester.tap(title);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ElevatedButton, 'Approve').last);
      await tester.pumpAndSettle();

      expect(service.approvedCalls, hasLength(1));
      expect(service.approvedTitle, OfficerTitle.siteEngineer);
      final call = service.approvedCalls.single;
      expect(call.role, AppRole.safetyOfficer);
      expect(call.organizationId, 'org-jv');
      expect(call.siteIds ?? const <String>[], isEmpty);
    });
  });

  group('PendingApprovalsScreen (Safety Officer grant is Admin-only)', () {
    for (final reviewerRole in [AppRole.siteManager, AppRole.foreman]) {
      testWidgets('a ${reviewerRole.name} is never offered Safety Officer', (
        tester,
      ) async {
        final service = _FakeApprovalService(accounts: [account('alice')]);
        await tester.pumpWidget(
          wrap(
            service,
            reviewerRole: reviewerRole,
            reviewerSiteIds: const ['site-1'],
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(ElevatedButton, 'Approve').first);
        await tester.pumpAndSettle();

        expect(find.text(AppRole.safetyOfficer.label), findsNothing);
      });
    }
  });

  group('PendingApprovalsScreen (non-reviewer)', () {
    testWidgets('renders no queue and never calls the callable', (
      tester,
    ) async {
      // Defence in depth behind the router guard: even if an unauthorized
      // user somehow renders this widget, it must not fetch or display the
      // queue.
      final service = _FakeApprovalService(accounts: [account('alice')]);

      await tester.pumpWidget(wrap(service, reviewerRole: null));
      await tester.pumpAndSettle();

      expect(find.text('Pending alice'), findsNothing);
      expect(find.text('Pending Approvals'), findsNothing);
      expect(find.widgetWithText(ElevatedButton, 'Approve'), findsNothing);
      expect(
        find.text('You do not have permission to review accounts.'),
        findsOneWidget,
      );
    });

    testWidgets(
      'a Worker role renders no queue either — role alone must be authorized',
      (tester) async {
        final service = _FakeApprovalService(accounts: [account('alice')]);

        await tester.pumpWidget(wrap(service, reviewerRole: AppRole.worker));
        await tester.pumpAndSettle();

        expect(
          find.text('You do not have permission to review accounts.'),
          findsOneWidget,
        );
      },
    );
  });

  group('PendingApprovalsScreen in Kiswahili at 320px with larger text', () {
    final sw = TestLocale.sw;

    void kiswahili(WidgetTester tester) {
      TestLocale.use(const Locale('sw'), scale: 1.3);
      TestLocale.narrowPhone(tester, height: 2400);
    }

    testWidgets('a Site Manager reviews the queue and approves a Foreman '
        'with a worker type; the stored role and type are unchanged', (
      tester,
    ) async {
      kiswahili(tester);
      final service = _FakeApprovalService(accounts: [account('alice')]);
      await tester.pumpWidget(wrap(service));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text(sw.navPendingApprovals), findsOneWidget);
      expect(find.text(sw.paWaiting(1)), findsOneWidget);
      expect(find.text(sw.paPending), findsOneWidget);
      expect(find.textContaining(sw.paSubmitted('')), findsOneWidget);
      // Names, emails and phone numbers stay as registered.
      expect(find.text('Pending alice'), findsOneWidget);
      expect(find.text('alice@example.com'), findsOneWidget);

      await tester.tap(find.widgetWithText(ElevatedButton, sw.paApprove));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text(sw.paApproveTitle('Pending alice')), findsOneWidget);
      expect(find.text(sw.paHelp), findsOneWidget);
      expect(find.text(sw.paRole), findsOneWidget);
      await tester.ensureVisible(find.text(sw.roleForeman).last);
      await tester.tap(find.text(sw.roleForeman).last);
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text(sw.workerTypeContractor));
      await tester.tap(find.text(sw.workerTypeContractor));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.tap(find.widgetWithText(ElevatedButton, sw.paApprove).last);
      await tester.pumpAndSettle();

      expect(service.approvedCalls.single.role, AppRole.foreman);
      expect(service.approvedCalls.single.workerType, WorkerType.contractor);
      expect(
        find.text(sw.paApproved('Pending alice', sw.roleForeman)),
        findsOneWidget,
      );
      expect(find.text(sw.paNone), findsOneWidget);
    });

    testWidgets('rejecting shows the result in Kiswahili', (tester) async {
      kiswahili(tester);
      final service = _FakeApprovalService(accounts: [account('alice')]);
      await tester.pumpWidget(wrap(service));
      await tester.pumpAndSettle();
      await tester.tap(find.text(sw.paReject));
      await tester.pumpAndSettle();
      expect(service.rejectedUids, ['alice']);
      expect(find.text(sw.paRejected('Pending alice')), findsOneWidget);
    });

    testWidgets('a refused decision is explained in Kiswahili and the row '
        'stays', (tester) async {
      kiswahili(tester);
      final service = _FakeApprovalService(
        accounts: [account('alice')],
        decisionError: const DataException(
          'That account has already changed. Refresh to see its current '
          'status.',
        ),
      );
      await tester.pumpWidget(wrap(service));
      await tester.pumpAndSettle();
      await tester.tap(find.text(sw.paReject));
      await tester.pumpAndSettle();
      expect(find.text(sw.accountChanged), findsOneWidget);
      expect(find.text('Pending alice'), findsOneWidget);
    });

    testWidgets('an Admin is told the organization is optional', (
      tester,
    ) async {
      kiswahili(tester);
      await seedOrg('jv-alma-cis', name: 'JV ALMA CIS');
      final service = _FakeApprovalService(accounts: [account('alice')]);
      await tester.pumpWidget(wrap(service, reviewerRole: AppRole.admin));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ElevatedButton, sw.paApprove));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text(sw.paAdminHelp), findsOneWidget);
      expect(find.text(sw.paWorkerType), findsOneWidget);
    });

    testWidgets('an empty queue reads in Kiswahili', (tester) async {
      kiswahili(tester);
      await tester.pumpWidget(wrap(_FakeApprovalService()));
      await tester.pumpAndSettle();
      expect(find.text(sw.paNone), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a non-reviewer is told in Kiswahili', (tester) async {
      kiswahili(tester);
      final service = _FakeApprovalService();
      await tester.pumpWidget(wrap(service, reviewerRole: AppRole.worker));
      await tester.pumpAndSettle();
      expect(find.text(sw.paNoPermission), findsOneWidget);
    });
  });
}
