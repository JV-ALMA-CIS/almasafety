import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:jva_safety/core/errors/app_exception.dart';
import 'package:jva_safety/core/widgets/choice_list.dart';
import 'package:jva_safety/core/services/firestore_service.dart';
import 'package:jva_safety/core/services/session_controller.dart';
import 'package:jva_safety/features/authentication/data/account_approval_service.dart';
import 'package:jva_safety/features/authentication/domain/account_status.dart';
import 'package:jva_safety/features/authentication/domain/app_role.dart';
import 'package:jva_safety/features/authentication/domain/officer_title.dart';
import 'package:jva_safety/features/authentication/domain/membership.dart';
import 'package:jva_safety/features/authentication/domain/organization_user.dart';
import 'package:jva_safety/features/authentication/domain/user_profile.dart';
import 'package:jva_safety/features/authentication/domain/worker_type.dart';
import 'package:jva_safety/features/authentication/presentation/organization_users_screen.dart';
import 'package:jva_safety/features/organizations/data/organization_repository.dart';
import 'package:jva_safety/features/organizations/data/site_assignment_service.dart';
import 'package:jva_safety/features/organizations/data/site_repository.dart';
import 'package:jva_safety/features/organizations/domain/organization.dart';
import 'package:jva_safety/features/organizations/domain/organization_record_status.dart';
import 'package:jva_safety/features/organizations/domain/site.dart';

import '../../helpers/test_locale.dart';

/// A fake approval service.
///
/// Subclasses the real service rather than introducing a mocking package,
/// following the repo's existing pattern (see pending_approvals_screen_test).
class _FakeApprovalService extends AccountApprovalService {
  _FakeApprovalService({
    this.usersByStatus = const {},
    this.listError,
    this.decisionError,
  });

  /// Users returned for each requested status.
  Map<AccountStatus, List<OrganizationUser>> usersByStatus;
  AppException? listError;
  AppException? decisionError;

  /// When set, the first list call waits on this instead of returning at
  /// once, so a test can observe the in-flight frame.
  Completer<List<OrganizationUser>>? listGate;

  final List<String> suspendedUids = [];
  final List<String> reinstatedUids = [];
  final List<({String uid, String organizationId})> suspendedMemberships = [];
  final List<({String uid, String organizationId})> reinstatedMemberships = [];
  int listCallCount = 0;

  @override
  Future<List<OrganizationUser>> listUsers({
    AccountStatus status = AccountStatus.active,
    String? organizationId,
  }) async {
    listCallCount++;
    final error = listError;
    if (error != null) throw error;
    final gate = listGate;
    if (gate != null && listCallCount == 1) return gate.future;
    return usersByStatus[status] ?? const [];
  }

  @override
  Future<void> suspend(String uid) async {
    final error = decisionError;
    if (error != null) throw error;
    suspendedUids.add(uid);
  }

  @override
  Future<void> reinstate(String uid) async {
    final error = decisionError;
    if (error != null) throw error;
    reinstatedUids.add(uid);
  }

  @override
  Future<void> suspendMembership(
    String uid, {
    required String organizationId,
  }) async {
    final error = decisionError;
    if (error != null) throw error;
    suspendedMemberships.add((uid: uid, organizationId: organizationId));
  }

  @override
  Future<void> reinstateMembership(
    String uid, {
    required String organizationId,
  }) async {
    final error = decisionError;
    if (error != null) throw error;
    reinstatedMemberships.add((uid: uid, organizationId: organizationId));
  }

  final List<({String uid, String organizationId, AppRole role})> roleChanges =
      [];

  @override
  Future<void> changeMembershipRole(
    String uid, {
    required String organizationId,
    required AppRole role,
  }) async {
    final error = decisionError;
    if (error != null) throw error;
    roleChanges.add((uid: uid, organizationId: organizationId, role: role));
  }

  final List<(String, OfficerTitle)> titles = [];

  @override
  Future<void> setOfficerTitle(
    String uid, {
    required String organizationId,
    required OfficerTitle officerTitle,
  }) async => titles.add((uid, officerTitle));

  final List<String> bulkAddedOrganizationIds = [];

  @override
  Future<({int added, int alreadyMembers, int skipped})>
  addAllActiveUsersToOrganization(String organizationId) async {
    final error = decisionError;
    if (error != null) throw error;
    bulkAddedOrganizationIds.add(organizationId);
    return (added: 3, alreadyMembers: 1, skipped: 2);
  }

  final List<
    ({
      String uid,
      String organizationId,
      AppRole role,
      WorkerType? workerType,
      List<String>? siteIds,
    })
  >
  addedMemberships = [];

  @override
  Future<void> addOrganizationMembership(
    String uid, {
    required AppRole role,
    WorkerType? workerType,
    List<String>? siteIds,
    required String organizationId,
  }) async {
    final error = decisionError;
    if (error != null) throw error;
    addedMemberships.add((
      uid: uid,
      organizationId: organizationId,
      role: role,
      workerType: workerType,
      siteIds: siteIds,
    ));
  }
}

/// Records site assign/remove calls for the Assign sites action.
class _FakeSiteAssignmentService extends SiteAssignmentService {
  AppException? error;
  final List<({String uid, String organizationId, String siteId})> assigned =
      [];
  final List<({String uid, String organizationId, String siteId})> removed = [];

  @override
  Future<void> assignWorkerToSite({
    required String uid,
    required String organizationId,
    required String siteId,
  }) async {
    final e = error;
    if (e != null) throw e;
    assigned.add((uid: uid, organizationId: organizationId, siteId: siteId));
  }

  @override
  Future<void> removeWorkerFromSite({
    required String uid,
    required String organizationId,
    required String siteId,
  }) async {
    final e = error;
    if (e != null) throw e;
    removed.add((uid: uid, organizationId: organizationId, siteId: siteId));
  }
}

/// Organization reads for the Add-to-organization picker.
class _FakeOrganizationRepository extends OrganizationRepository {
  _FakeOrganizationRepository(this._organizations)
    : super(firestoreService: FirestoreService());

  final List<Organization> _organizations;

  @override
  Stream<List<Organization>> watchAll() => Stream.value(_organizations);

  @override
  Stream<List<Organization>> watchByIds(List<String> organizationIds) =>
      Stream.value([
        for (final organization in _organizations)
          if (organizationIds.contains(organization.id)) organization,
      ]);
}

/// Site reads for the dialogs, scoped to whatever the screen asks for.
class _FakeSiteRepository extends SiteRepository {
  _FakeSiteRepository(this._sites)
    : super(firestoreService: FirestoreService(), organizationId: 'org');

  final List<Site> _sites;

  @override
  Stream<List<Site>> watchAll() => Stream.value(_sites);

  @override
  Stream<List<Site>> watchByIds(List<String> siteIds) => Stream.value([
    for (final site in _sites)
      if (siteIds.contains(site.id)) site,
  ]);
}

/// A session controller reporting a fixed profile/membership, so the
/// screen's own capability check can be exercised without Firebase.
class _FakeSession extends SessionController {
  _FakeSession({required AppRole? role, List<Membership>? memberships})
    : _profile = UserProfile(
        uid: 'approver-uid',
        name: 'Approver',
        email: 'approver@example.com',
        accountStatus: AccountStatus.active,
        // platformRole is now admin-only under the multi-org membership
        // model; every other role lives on the active Membership instead.
        platformRole: role == AppRole.admin ? role : null,
      ),
      _membership = role == null || role == AppRole.admin
          ? null
          : Membership(
              organizationId: 'jv-alma-cis',
              role: role,
              status: MembershipStatus.active,
            ),
      _memberships =
          memberships ??
          (role == null || role == AppRole.admin
              ? const []
              : [
                  Membership(
                    organizationId: 'jv-alma-cis',
                    role: role,
                    status: MembershipStatus.active,
                  ),
                ]);

  final UserProfile _profile;
  final Membership? _membership;
  final List<Membership> _memberships;

  @override
  UserProfile? get profile => _profile;

  @override
  List<Membership> get memberships => _memberships;

  @override
  String? get activeOrganizationId => _membership?.organizationId;

  @override
  Membership? get activeMembership => _membership;
}

void main() {
  OrganizationUser user(
    String uid, {
    AccountStatus status = AccountStatus.active,
    String? name,
    MembershipStatus? membershipStatus,
    AppRole role = AppRole.worker,
    List<String> siteIds = const [],
  }) {
    return OrganizationUser(
      uid: uid,
      name: name ?? 'User $uid',
      email: '$uid@example.com',
      phone: '+254700000000',
      accountStatus: status,
      role: role,
      workerType: WorkerType.contractor,
      organizationId: 'jv-alma-cis',
      membershipStatus: membershipStatus,
      registeredAt: DateTime(2026, 5, 4),
      siteIds: siteIds,
    );
  }

  Site site(String id, String name) => Site(
    id: id,
    organizationId: 'jv-alma-cis',
    projectId: 'project-1',
    name: name,
    code: id.toUpperCase(),
    status: OrganizationRecordStatus.active,
  );

  Organization organization(String id, String name) => Organization(
    id: id,
    name: name,
    code: id.toUpperCase(),
    status: OrganizationRecordStatus.active,
  );

  Widget wrap(
    AccountApprovalService service, {
    required List<AccountStatus> statuses,
    String title = 'Active Users',
    AppRole? reviewerRole = AppRole.siteManager,
    SiteAssignmentService? siteAssignmentService,
    OrganizationRepository? organizationRepository,
    SiteRepository Function(String organizationId)? siteRepositoryFor,
    List<Membership>? callerMemberships,
  }) {
    return ChangeNotifierProvider<SessionController>(
      create: (_) =>
          _FakeSession(role: reviewerRole, memberships: callerMemberships),
      child: MaterialApp(
        locale: TestLocale.locale,
        supportedLocales: TestLocale.supported,
        localizationsDelegates: TestLocale.delegates,
        builder: TestLocale.builder,
        home: Scaffold(
          body: OrganizationUsersScreen(
            statuses: statuses,
            title: title,
            service: service,
            siteAssignmentService: siteAssignmentService,
            organizationRepository: organizationRepository,
            siteRepositoryFor: siteRepositoryFor,
          ),
        ),
      ),
    );
  }

  group('OrganizationUsersScreen (Active Users)', () {
    testWidgets('lists each active user with a Suspend action', (tester) async {
      final service = _FakeApprovalService(
        usersByStatus: {
          AccountStatus.active: [user('alice'), user('bob')],
        },
      );

      await tester.pumpWidget(
        wrap(service, statuses: const [AccountStatus.active]),
      );
      await tester.pumpAndSettle();

      expect(find.text('Active Users'), findsOneWidget);
      expect(find.text('User alice'), findsOneWidget);
      expect(find.text('alice@example.com'), findsOneWidget);
      expect(find.text('User bob'), findsOneWidget);
      expect(
        find.widgetWithText(OutlinedButton, 'Suspend account'),
        findsNWidgets(2),
      );
      expect(
        find.widgetWithText(ElevatedButton, 'Reinstate account'),
        findsNothing,
      );
    });

    testWidgets('shows an empty state when there are no active users', (
      tester,
    ) async {
      final service = _FakeApprovalService();

      await tester.pumpWidget(
        wrap(service, statuses: const [AccountStatus.active]),
      );
      await tester.pumpAndSettle();

      expect(find.text('No users to show.'), findsOneWidget);
    });

    testWidgets('shows a loading indicator while the list loads', (
      tester,
    ) async {
      final gate = Completer<List<OrganizationUser>>();
      final service = _FakeApprovalService()..listGate = gate;

      await tester.pumpWidget(
        wrap(service, statuses: const [AccountStatus.active]),
      );
      await tester.pump();

      expect(find.byType(CircularProgressIndicator), findsOneWidget);

      gate.complete([user('alice')]);
      await tester.pumpAndSettle();

      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.text('User alice'), findsOneWidget);
    });

    testWidgets('suspending calls the callable with that user\'s uid', (
      tester,
    ) async {
      final service = _FakeApprovalService(
        usersByStatus: {
          AccountStatus.active: [user('alice')],
        },
      );

      await tester.pumpWidget(
        wrap(service, statuses: const [AccountStatus.active]),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(OutlinedButton, 'Suspend account'));
      await tester.pumpAndSettle();

      expect(service.suspendedUids, ['alice']);
      // The suspended row leaves the list.
      expect(find.text('User alice'), findsNothing);
    });

    testWidgets('surfaces a load failure without crashing', (tester) async {
      final service = _FakeApprovalService(
        listError: const NetworkException('Network error. Try again.'),
      );

      await tester.pumpWidget(
        wrap(service, statuses: const [AccountStatus.active]),
      );
      await tester.pumpAndSettle();

      expect(find.text('Network error. Try again.'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('surfaces a refused suspend and keeps the row', (tester) async {
      final service = _FakeApprovalService(
        usersByStatus: {
          AccountStatus.active: [user('alice')],
        },
        decisionError: const PermissionDeniedException(
          'You do not have permission to do that.',
        ),
      );

      await tester.pumpWidget(
        wrap(service, statuses: const [AccountStatus.active]),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(OutlinedButton, 'Suspend account'));
      await tester.pumpAndSettle();

      expect(
        find.text('You do not have permission to do that.'),
        findsOneWidget,
      );
      expect(find.text('User alice'), findsOneWidget);
    });

    testWidgets('refresh re-queries the list', (tester) async {
      final service = _FakeApprovalService(
        usersByStatus: {
          AccountStatus.active: [user('alice')],
        },
      );

      await tester.pumpWidget(
        wrap(service, statuses: const [AccountStatus.active]),
      );
      await tester.pumpAndSettle();
      expect(service.listCallCount, 1);

      await tester.tap(find.byTooltip('Refresh'));
      await tester.pumpAndSettle();

      expect(service.listCallCount, 2);
    });

    testWidgets('the Suspend action meets the 48px field touch target', (
      tester,
    ) async {
      final service = _FakeApprovalService(
        usersByStatus: {
          AccountStatus.active: [user('alice')],
        },
      );

      await tester.pumpWidget(
        wrap(service, statuses: const [AccountStatus.active]),
      );
      await tester.pumpAndSettle();

      expect(
        tester
            .getSize(find.widgetWithText(OutlinedButton, 'Suspend account'))
            .height,
        greaterThanOrEqualTo(48),
      );
    });
  });

  group('OrganizationUsersScreen (Suspended/Rejected Users)', () {
    testWidgets(
      'combines suspended and rejected users from two separate calls',
      (tester) async {
        final service = _FakeApprovalService(
          usersByStatus: {
            AccountStatus.suspended: [
              user('carol', status: AccountStatus.suspended),
            ],
            AccountStatus.rejected: [
              user('dave', status: AccountStatus.rejected),
            ],
          },
        );

        await tester.pumpWidget(
          wrap(
            service,
            statuses: const [AccountStatus.suspended, AccountStatus.rejected],
            title: 'Suspended / Rejected Users',
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Suspended / Rejected Users'), findsOneWidget);
        expect(find.text('User carol'), findsOneWidget);
        expect(find.text('User dave'), findsOneWidget);
      },
    );

    testWidgets(
      'offers Reinstate for a suspended user but not a rejected one',
      (tester) async {
        final service = _FakeApprovalService(
          usersByStatus: {
            AccountStatus.suspended: [
              user('carol', status: AccountStatus.suspended),
            ],
            AccountStatus.rejected: [
              user('dave', status: AccountStatus.rejected),
            ],
          },
        );

        await tester.pumpWidget(
          wrap(
            service,
            statuses: const [AccountStatus.suspended, AccountStatus.rejected],
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.widgetWithText(ElevatedButton, 'Reinstate account'),
          findsOneWidget,
        );
        expect(
          find.widgetWithText(OutlinedButton, 'Suspend account'),
          findsNothing,
        );
      },
    );

    testWidgets('reinstating calls the callable with that user\'s uid', (
      tester,
    ) async {
      final service = _FakeApprovalService(
        usersByStatus: {
          AccountStatus.suspended: [
            user('carol', status: AccountStatus.suspended),
          ],
          AccountStatus.rejected: [],
        },
      );

      await tester.pumpWidget(
        wrap(
          service,
          statuses: const [AccountStatus.suspended, AccountStatus.rejected],
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(
        find.widgetWithText(ElevatedButton, 'Reinstate account'),
      );
      await tester.pumpAndSettle();

      expect(service.reinstatedUids, ['carol']);
      expect(find.text('User carol'), findsNothing);
    });
  });

  group('OrganizationUsersScreen (non-reviewer)', () {
    testWidgets('renders no list content', (tester) async {
      // Defence in depth behind the router guard: even if an unauthorized
      // user somehow renders this widget, it must not display the list.
      final service = _FakeApprovalService(
        usersByStatus: {
          AccountStatus.active: [user('alice')],
        },
      );

      await tester.pumpWidget(
        wrap(
          service,
          statuses: const [AccountStatus.active],
          reviewerRole: null,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('User alice'), findsNothing);
      expect(find.text('Active Users'), findsNothing);
      expect(
        find.text('You do not have permission to view this list.'),
        findsOneWidget,
      );
    });

    testWidgets('a Worker role renders no list either', (tester) async {
      final service = _FakeApprovalService(
        usersByStatus: {
          AccountStatus.active: [user('alice')],
        },
      );

      await tester.pumpWidget(
        wrap(
          service,
          statuses: const [AccountStatus.active],
          reviewerRole: AppRole.worker,
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.text('You do not have permission to view this list.'),
        findsOneWidget,
      );
    });
  });

  group('OrganizationUsersScreen (membership status)', () {
    testWidgets('shows the Assignment chip for an active membership', (
      tester,
    ) async {
      final service = _FakeApprovalService(
        usersByStatus: {
          AccountStatus.active: [
            user('alice', membershipStatus: MembershipStatus.active),
          ],
        },
      );

      await tester.pumpWidget(
        wrap(service, statuses: const [AccountStatus.active]),
      );
      await tester.pumpAndSettle();

      expect(find.text('Assignment: Active'), findsOneWidget);
    });

    testWidgets(
      'shows the Assignment Suspended chip for a suspended membership',
      (tester) async {
        final service = _FakeApprovalService(
          usersByStatus: {
            AccountStatus.active: [
              user('alice', membershipStatus: MembershipStatus.suspended),
            ],
          },
        );

        await tester.pumpWidget(
          wrap(service, statuses: const [AccountStatus.active]),
        );
        await tester.pumpAndSettle();

        expect(find.text('Assignment: Suspended'), findsOneWidget);
      },
    );

    testWidgets('"Suspend assignment" calls suspendMembership with uid and '
        'organizationId, and updates the chip in place without dropping the '
        'row from an Active Users list', (tester) async {
      final service = _FakeApprovalService(
        usersByStatus: {
          AccountStatus.active: [
            user('alice', membershipStatus: MembershipStatus.active),
          ],
        },
      );

      await tester.pumpWidget(
        wrap(service, statuses: const [AccountStatus.active]),
      );
      await tester.pumpAndSettle();

      await tester.tap(
        find.widgetWithText(OutlinedButton, 'Suspend assignment'),
      );
      await tester.pumpAndSettle();

      expect(service.suspendedMemberships, [
        (uid: 'alice', organizationId: 'jv-alma-cis'),
      ]);
      // The account is still active, so the row stays in this
      // account-status-scoped list — only the membership chip changes.
      expect(find.text('User alice'), findsOneWidget);
      expect(find.text('Assignment: Suspended'), findsOneWidget);
      expect(find.text('Assignment: Active'), findsNothing);
    });

    testWidgets('"Reinstate assignment" calls reinstateMembership with uid and '
        'organizationId', (tester) async {
      final service = _FakeApprovalService(
        usersByStatus: {
          AccountStatus.active: [
            user('alice', membershipStatus: MembershipStatus.suspended),
          ],
        },
      );

      await tester.pumpWidget(
        wrap(service, statuses: const [AccountStatus.active]),
      );
      await tester.pumpAndSettle();

      await tester.tap(
        find.widgetWithText(ElevatedButton, 'Reinstate assignment'),
      );
      await tester.pumpAndSettle();

      expect(service.reinstatedMemberships, [
        (uid: 'alice', organizationId: 'jv-alma-cis'),
      ]);
      expect(find.text('Assignment: Active'), findsOneWidget);
    });

    testWidgets(
      'account-level and membership-level actions are both offered and '
      'clearly distinguished for an active account with an active '
      'membership',
      (tester) async {
        final service = _FakeApprovalService(
          usersByStatus: {
            AccountStatus.active: [
              user('alice', membershipStatus: MembershipStatus.active),
            ],
          },
        );

        await tester.pumpWidget(
          wrap(service, statuses: const [AccountStatus.active]),
        );
        await tester.pumpAndSettle();

        expect(
          find.widgetWithText(OutlinedButton, 'Suspend account'),
          findsOneWidget,
        );
        expect(
          find.widgetWithText(OutlinedButton, 'Suspend assignment'),
          findsOneWidget,
        );
      },
    );
  });

  group('OrganizationUsersScreen (Safety Officer, Phase 1)', () {
    List<OrganizationUser> rows() => [
      user(
        'so',
        role: AppRole.safetyOfficer,
        membershipStatus: MembershipStatus.active,
      ),
      user('wk', membershipStatus: MembershipStatus.active),
    ];

    testWidgets('a Site Manager is offered no suspend action on a Safety '
        'Officer row (Admin only), but still on a worker row, and never '
        'Change role', (tester) async {
      final service = _FakeApprovalService(
        usersByStatus: {AccountStatus.active: rows()},
      );
      await tester.pumpWidget(
        wrap(service, statuses: const [AccountStatus.active]),
      );
      await tester.pumpAndSettle();

      // Only the worker row carries suspend actions.
      expect(find.text('Suspend account'), findsOneWidget);
      expect(find.text('Suspend assignment'), findsOneWidget);
      expect(find.text('Change role'), findsNothing);
      expect(find.text('Safety Officer'), findsOneWidget); // the role label
    });

    testWidgets('an Admin is offered suspend actions and Change role on a '
        'Safety Officer row', (tester) async {
      final service = _FakeApprovalService(
        usersByStatus: {AccountStatus.active: rows()},
      );
      await tester.pumpWidget(
        wrap(
          service,
          statuses: const [AccountStatus.active],
          reviewerRole: AppRole.admin,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Suspend account'), findsNWidgets(2));
      expect(find.text('Suspend assignment'), findsNWidgets(2));
      expect(find.text('Change role'), findsNWidgets(2));
    });

    testWidgets('an Admin names a Safety Officer SSHO or Site Engineer; only '
        'that row offers it', (tester) async {
      final service = _FakeApprovalService(
        usersByStatus: {AccountStatus.active: rows()},
      );
      await tester.pumpWidget(
        wrap(
          service,
          statuses: const [AccountStatus.active],
          reviewerRole: AppRole.admin,
        ),
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Set title'));
      await tester.tap(find.text('Set title'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Safety Officer (SSHO)'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(service.titles, [('so', OfficerTitle.ssho)]);
      expect(find.text('Safety Officer (SSHO)'), findsOneWidget);
    });

    testWidgets('Admin: Change role on a worker offers only Safety Officer and '
        'calls changeMembershipRole, updating the row in place', (
      tester,
    ) async {
      final service = _FakeApprovalService(
        usersByStatus: {
          AccountStatus.active: [
            user('wk', membershipStatus: MembershipStatus.active),
          ],
        },
      );
      await tester.pumpWidget(
        wrap(
          service,
          statuses: const [AccountStatus.active],
          reviewerRole: AppRole.admin,
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(OutlinedButton, 'Change role'));
      await tester.pumpAndSettle();

      // The only allowed target, preselected.
      expect(find.text('Safety Officer'), findsOneWidget);
      expect(find.text('Site Manager'), findsNothing);
      expect(find.text('Foreman / Site Supervisor'), findsNothing);

      await tester.tap(find.widgetWithText(ElevatedButton, 'Change role'));
      await tester.pumpAndSettle();

      expect(service.roleChanges, [
        (uid: 'wk', organizationId: 'jv-alma-cis', role: AppRole.safetyOfficer),
      ]);
      expect(find.text('Safety Officer'), findsOneWidget);
      expect(find.text('Worker'), findsNothing);
    });

    testWidgets('Admin: Change role on a Safety Officer offers the other '
        'membership roles and needs a choice before confirming', (
      tester,
    ) async {
      final service = _FakeApprovalService(
        usersByStatus: {
          AccountStatus.active: [
            user(
              'so',
              role: AppRole.safetyOfficer,
              membershipStatus: MembershipStatus.active,
            ),
          ],
        },
      );
      await tester.pumpWidget(
        wrap(
          service,
          statuses: const [AccountStatus.active],
          reviewerRole: AppRole.admin,
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(OutlinedButton, 'Change role'));
      await tester.pumpAndSettle();

      expect(find.text('Site Manager'), findsOneWidget);
      expect(find.text('Foreman / Site Supervisor'), findsOneWidget);
      expect(find.text('Worker'), findsOneWidget);
      final confirm = tester.widget<ElevatedButton>(
        find.widgetWithText(ElevatedButton, 'Change role'),
      );
      expect(confirm.onPressed, isNull);

      await tester.tap(find.text('Foreman / Site Supervisor'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ElevatedButton, 'Change role'));
      await tester.pumpAndSettle();

      expect(service.roleChanges.single.role, AppRole.foreman);
    });
  });

  group('OrganizationUsersScreen in Kiswahili at 320px with larger text', () {
    final sw = TestLocale.sw;

    void kiswahili(WidgetTester tester) {
      TestLocale.use(const Locale('sw'), scale: 1.3);
      TestLocale.narrowPhone(tester, height: 2400);
    }

    testWidgets('a Site Manager reads active users and suspends one', (
      tester,
    ) async {
      kiswahili(tester);
      final service = _FakeApprovalService(
        usersByStatus: {
          AccountStatus.active: [
            user('wk', membershipStatus: MembershipStatus.active),
          ],
        },
      );
      await tester.pumpWidget(
        wrap(
          service,
          statuses: const [AccountStatus.active],
          title: sw.navActiveUsers,
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text(sw.navActiveUsers), findsOneWidget);
      expect(find.text(sw.ouUsers(1)), findsOneWidget);
      expect(find.text(sw.accountStatusActive), findsOneWidget);
      expect(find.text(sw.ouAssignmentActive), findsOneWidget);
      expect(find.text(sw.roleWorker), findsOneWidget);
      expect(find.text(sw.workerTypeContractor), findsOneWidget);
      expect(find.text('User wk'), findsOneWidget);
      expect(find.text(sw.ouSuspendAssignment), findsOneWidget);

      await tester.tap(find.text(sw.ouSuspendAccount));
      await tester.pumpAndSettle();
      expect(service.suspendedUids, ['wk']);
      expect(find.text(sw.ouSuspended('User wk')), findsOneWidget);
    });

    testWidgets('suspended and rejected accounts, and reinstating one', (
      tester,
    ) async {
      kiswahili(tester);
      final service = _FakeApprovalService(
        usersByStatus: {
          AccountStatus.suspended: [
            user('s1', status: AccountStatus.suspended),
          ],
          AccountStatus.rejected: [user('r1', status: AccountStatus.rejected)],
        },
      );
      await tester.pumpWidget(
        wrap(
          service,
          statuses: const [AccountStatus.suspended, AccountStatus.rejected],
          title: sw.admSuspendedTitle,
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text(sw.ouUsers(2)), findsOneWidget);
      expect(find.text(sw.accountStatusSuspended), findsOneWidget);
      expect(find.text(sw.accountStatusRejected), findsOneWidget);
      await tester.tap(find.text(sw.ouReinstateAccount));
      await tester.pumpAndSettle();
      expect(service.reinstatedUids, ['s1']);
      expect(find.text(sw.ouReinstated('User s1')), findsOneWidget);
    });

    testWidgets('an Admin changes a role; the stored role is the same', (
      tester,
    ) async {
      kiswahili(tester);
      final service = _FakeApprovalService(
        usersByStatus: {
          AccountStatus.active: [
            user('wk', membershipStatus: MembershipStatus.active),
          ],
        },
      );
      await tester.pumpWidget(
        wrap(
          service,
          statuses: const [AccountStatus.active],
          reviewerRole: AppRole.admin,
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(OutlinedButton, sw.ouChangeRole));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text(sw.ouChangeRoleTitle('User wk')), findsOneWidget);
      expect(find.text(sw.ouCurrently(sw.roleWorker)), findsOneWidget);
      expect(find.text(sw.ouNewRole), findsOneWidget);
      await tester.tap(find.widgetWithText(ElevatedButton, sw.ouChangeRole));
      await tester.pumpAndSettle();
      expect(service.roleChanges.single.role, AppRole.safetyOfficer);
      expect(
        find.text(sw.ouRoleChanged('User wk', sw.roleSafetyOfficer)),
        findsOneWidget,
      );
    });

    testWidgets('a refused suspend is explained in Kiswahili', (tester) async {
      kiswahili(tester);
      final service = _FakeApprovalService(
        usersByStatus: {
          AccountStatus.active: [user('wk')],
        },
        decisionError: const PermissionDeniedException(
          'You do not have permission to do that.',
        ),
      );
      await tester.pumpWidget(
        wrap(service, statuses: const [AccountStatus.active]),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text(sw.ouSuspendAccount));
      await tester.pumpAndSettle();
      expect(find.text(sw.errorPermissionDenied), findsOneWidget);
      expect(find.text('User wk'), findsOneWidget);
    });

    testWidgets('a Worker is told in Kiswahili', (tester) async {
      kiswahili(tester);
      await tester.pumpWidget(
        wrap(
          _FakeApprovalService(),
          statuses: const [AccountStatus.active],
          reviewerRole: AppRole.worker,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text(sw.ouNoPermission), findsOneWidget);
    });
  });

  group('site assignment and add-to-organization (Q2)', () {
    Finder inDialog(String text) => find.descendant(
      of: find.byType(AlertDialog),
      matching: find.text(text),
    );

    Future<void> tapTile(WidgetTester tester, String text) async {
      final tile = find.ancestor(
        of: inDialog(text),
        matching: find.byType(ChoiceTile),
      );
      await tester.ensureVisible(tile);
      await tester.tap(tile);
      await tester.pumpAndSettle();
    }

    testWidgets('Assign sites: ticking/unticking calls assign and remove '
        'for the changed sites only', (tester) async {
      final assignment = _FakeSiteAssignmentService();
      final service = _FakeApprovalService(
        usersByStatus: {
          AccountStatus.active: [
            user('alice', siteIds: const ['site-1']),
          ],
        },
      );
      await tester.pumpWidget(
        wrap(
          service,
          statuses: const [AccountStatus.active],
          siteAssignmentService: assignment,
          siteRepositoryFor: (_) => _FakeSiteRepository([
            site('site-1', 'North Yard'),
            site('site-2', 'South Yard'),
          ]),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Assign sites'));
      await tester.pumpAndSettle();
      expect(inDialog('Sites for User alice'), findsOneWidget);

      // Move alice from North Yard to South Yard.
      await tapTile(tester, 'North Yard');
      await tapTile(tester, 'South Yard');
      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.widgetWithText(ElevatedButton, 'Assign sites'),
        ),
      );
      await tester.pumpAndSettle();

      expect(assignment.assigned, [
        (uid: 'alice', organizationId: 'jv-alma-cis', siteId: 'site-2'),
      ]);
      expect(assignment.removed, [
        (uid: 'alice', organizationId: 'jv-alma-cis', siteId: 'site-1'),
      ]);
      expect(find.text("User alice's sites were updated."), findsOneWidget);
    });

    testWidgets('Assign sites is never offered for a Safety Officer row', (
      tester,
    ) async {
      final service = _FakeApprovalService(
        usersByStatus: {
          AccountStatus.active: [
            user('officer', role: AppRole.safetyOfficer),
            user('alice'),
          ],
        },
      );
      await tester.pumpWidget(
        wrap(
          service,
          statuses: const [AccountStatus.active],
          siteAssignmentService: _FakeSiteAssignmentService(),
          siteRepositoryFor: (_) =>
              _FakeSiteRepository([site('site-1', 'North Yard')]),
        ),
      );
      await tester.pumpAndSettle();

      // Only alice's row offers it — the Safety Officer's must not.
      expect(find.text('Assign sites'), findsOneWidget);
    });

    testWidgets('Add to organization (Admin): picks the other organization '
        'and a grantable role', (tester) async {
      final service = _FakeApprovalService(
        usersByStatus: {
          AccountStatus.active: [user('alice')],
        },
      );
      await tester.pumpWidget(
        wrap(
          service,
          statuses: const [AccountStatus.active],
          reviewerRole: AppRole.admin,
          organizationRepository: _FakeOrganizationRepository([
            organization('jv-alma-cis', 'JV Alma Cis'),
            organization('demo', 'Demo Co'),
          ]),
          siteRepositoryFor: (_) =>
              _FakeSiteRepository([site('site-1', 'North Yard')]),
        ),
      );
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Add to organization'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add to organization'));
      await tester.pumpAndSettle();
      // JV Alma Cis is offered nowhere: alice already belongs there.
      expect(inDialog('JV Alma Cis'), findsNothing);
      await tester.tap(inDialog('Demo Co'));
      await tester.pumpAndSettle();
      // The default grantable role for an Admin is Site Manager.
      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.widgetWithText(ElevatedButton, 'Add to organization'),
        ),
      );
      await tester.pumpAndSettle();

      expect(service.addedMemberships, [
        (
          uid: 'alice',
          organizationId: 'demo',
          role: AppRole.siteManager,
          workerType: null,
          siteIds: null,
        ),
      ]);
      expect(find.text('User alice was added to Demo Co.'), findsOneWidget);
    });

    testWidgets('Admin: selecting an organization filters the list and '
        'offers adding every created user to it in one action', (tester) async {
      final service = _FakeApprovalService(
        usersByStatus: {
          AccountStatus.active: [user('alice')],
        },
      );
      await tester.pumpWidget(
        wrap(
          service,
          statuses: const [AccountStatus.active],
          reviewerRole: AppRole.admin,
          organizationRepository: _FakeOrganizationRepository([
            organization('jv-alma-cis', 'JV Alma Cis'),
            organization('demo', 'Demo Co'),
          ]),
        ),
      );
      await tester.pumpAndSettle();

      // No bulk action until one organization is selected.
      expect(find.text('Add all users to Demo Co'), findsNothing);
      await tester.ensureVisible(find.text('Demo Co'));
      await tester.tap(find.text('Demo Co'));
      await tester.pumpAndSettle();
      expect(service.listCallCount, greaterThanOrEqualTo(2));

      await tester.ensureVisible(find.text('Add all users to Demo Co'));
      await tester.tap(find.text('Add all users to Demo Co'));
      await tester.pumpAndSettle();
      expect(find.textContaining('same role'), findsOneWidget);

      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.widgetWithText(
            FilledButton,
            'Add all users to Demo Co',
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(service.bulkAddedOrganizationIds, ['demo']);
      expect(
        find.text('Added 3 users to Demo Co. Already members: 1. Skipped: 2.'),
        findsOneWidget,
      );
    });

    testWidgets('Add to organization (Foreman granting a Worker): worker '
        'type required, starting site from the Foreman\'s own sites', (
      tester,
    ) async {
      final service = _FakeApprovalService(
        usersByStatus: {
          AccountStatus.active: [user('alice')],
        },
      );
      await tester.pumpWidget(
        wrap(
          service,
          statuses: const [AccountStatus.active],
          reviewerRole: AppRole.foreman,
          callerMemberships: const [
            Membership(
              organizationId: 'jv-alma-cis',
              role: AppRole.foreman,
              status: MembershipStatus.active,
              siteIds: ['site-1'],
            ),
            Membership(
              organizationId: 'demo',
              role: AppRole.foreman,
              status: MembershipStatus.active,
              siteIds: ['site-1'],
            ),
          ],
          organizationRepository: _FakeOrganizationRepository([
            organization('jv-alma-cis', 'JV Alma Cis'),
            organization('demo', 'Demo Co'),
          ]),
          siteRepositoryFor: (_) => _FakeSiteRepository([
            site('site-1', 'North Yard'),
            site('site-2', 'South Yard'),
          ]),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Add to organization'));
      await tester.pumpAndSettle();
      await tester.tap(inDialog('Demo Co'));
      await tester.pumpAndSettle();

      // A Worker grant needs a worker type before submit enables.
      await tester.tap(inDialog('Contractor'));
      await tester.pumpAndSettle();
      // Only the Foreman's own site is offered.
      expect(inDialog('North Yard'), findsOneWidget);
      expect(inDialog('South Yard'), findsNothing);
      await tapTile(tester, 'North Yard');
      await tester.pumpAndSettle();

      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.widgetWithText(ElevatedButton, 'Add to organization'),
        ),
      );
      await tester.pumpAndSettle();

      expect(service.addedMemberships, hasLength(1));
      final added = service.addedMemberships.single;
      expect(added.uid, 'alice');
      expect(added.organizationId, 'demo');
      expect(added.role, AppRole.worker);
      expect(added.workerType, WorkerType.contractor);
      expect(added.siteIds, ['site-1']);
    });
  });
}
