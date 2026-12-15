import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:jva_safety/features/daily_safety_meetings/presentation/scheduled_field_day.dart';
import 'package:jva_safety/core/services/firestore_service.dart';
import 'package:jva_safety/core/services/session_controller.dart';
import 'package:jva_safety/features/authentication/domain/account_status.dart';
import 'package:jva_safety/features/authentication/domain/app_role.dart';
import 'package:jva_safety/features/authentication/domain/membership.dart';
import 'package:jva_safety/features/authentication/domain/organization_user.dart';
import 'package:jva_safety/features/authentication/domain/user_profile.dart';
import 'package:jva_safety/features/authentication/data/account_approval_service.dart';
import 'package:jva_safety/features/daily_safety_meetings/data/daily_safety_meeting_repository.dart';
import 'package:jva_safety/features/daily_safety_meetings/presentation/daily_safety_meetings_router_screen.dart';
import 'package:jva_safety/features/organizations/data/organization_repository.dart';
import 'package:jva_safety/features/organizations/data/project_repository.dart';
import 'package:jva_safety/features/organizations/data/site_repository.dart';

import '../../helpers/test_locale.dart';

class _FakeApprovalService extends AccountApprovalService {
  @override
  Future<List<OrganizationUser>> listUsers({
    AccountStatus status = AccountStatus.active,
    String? organizationId,
  }) async => const [];
}

class _FakeSession extends SessionController {
  _FakeSession({
    required AppRole? role,
    String? organizationId,
    List<String> siteIds = const [],
  }) : _profile = UserProfile(
         uid: 'user-1',
         name: 'Test User',
         email: 'user@example.com',
         accountStatus: AccountStatus.active,
         // platformRole is admin-only now; every other role lives on the
         // active Membership instead.
         platformRole:
             role == AppRole.admin ||
                 (role == AppRole.siteManager && organizationId == null)
             ? role
             : null,
       ),
       _membership =
           role == null || role == AppRole.admin || organizationId == null
           ? null
           : Membership(
               organizationId: organizationId,
               role: role,
               siteIds: siteIds,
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

  setUp(() {
    firestore = FakeFirebaseFirestore();
  });

  Future<void> seedOrganization(
    String id, {
    String name = 'JV Alma CIS',
  }) async {
    await firestore.doc('organizations/$id').set({
      'name': name,
      'code': 'CODE-$id',
      'status': 'active',
      'createdAt': Timestamp.now(),
      'updatedAt': Timestamp.now(),
    });
  }

  Widget wrap({
    required AppRole? role,
    String? organizationId,
    List<String> siteIds = const [],
  }) {
    final firestoreService = FirestoreService(firestore: firestore);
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
          body: DailySafetyMeetingsRouterScreen(
            organizationRepository: OrganizationRepository(
              firestoreService: firestoreService,
            ),
            firestoreService: firestoreService,
            meetingRepository: organizationId == null
                ? null
                : DailySafetyMeetingRepository(
                    firestoreService: firestoreService,
                    organizationId: organizationId,
                  ),
            projectRepository: organizationId == null
                ? null
                : ProjectRepository(
                    firestoreService: firestoreService,
                    organizationId: organizationId,
                  ),
            siteRepository: organizationId == null
                ? null
                : SiteRepository(
                    firestoreService: firestoreService,
                    organizationId: organizationId,
                  ),
            approvalService: _FakeApprovalService(),
          ),
        ),
      ),
    );
  }

  testWidgets('a foreman sees the scheduled field day for today (the only '
      'meeting workflow since 2026-12-02), not the review screen', (
    tester,
  ) async {
    await tester.pumpWidget(
      wrap(role: AppRole.foreman, organizationId: 'org-alpha'),
    );
    await tester.pumpAndSettle();

    expect(find.byType(ScheduledFieldDayScreen), findsOneWidget);
    expect(find.text('Daily Safety Meetings'), findsNothing);
  });

  testWidgets('a Site Manager is routed to the read-only review screen for '
      'their own organization, not the foreman workspace', (tester) async {
    await seedOrganization('org-alpha', name: 'JV Alma CIS');

    await tester.pumpWidget(
      wrap(role: AppRole.siteManager, organizationId: 'org-alpha'),
    );
    await tester.pumpAndSettle();

    expect(find.text('Daily Safety Meetings'), findsOneWidget);
    expect(find.text('JV Alma CIS'), findsOneWidget);
    // Never the foreman-only messaging.
    expect(
      find.text(
        'Daily Safety Meetings are available to a foreman '
        'assigned to a site.',
      ),
      findsNothing,
    );
  });

  testWidgets('a worker with no assigned site sees a clear message, not the '
      'foreman review screen', (tester) async {
    await tester.pumpWidget(
      wrap(role: AppRole.worker, organizationId: 'org-alpha'),
    );
    await tester.pumpAndSettle();

    expect(
      find.textContaining(
        'Your Safety Officer leads the Daily Safety Meeting for today',
      ),
      findsOneWidget,
    );
    expect(
      find.textContaining('Your Foreman records attendance and the outcome'),
      findsOneWidget,
    );
  });

  testWidgets(
    'a reviewer role before JV ALMA CIS is set up sees a clear message '
    'instead of crashing',
    (tester) async {
      await tester.pumpWidget(
        wrap(role: AppRole.siteManager, organizationId: null),
      );
      await tester.pumpAndSettle();

      expect(
        find.textContaining('No organisation has been set up yet'),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'R1: the system-only Admin neither reviews meetings nor reaches the '
    "Foreman's workspace",
    (tester) async {
      await seedOrganization('org-alpha', name: 'JV Alma CIS');

      await tester.pumpWidget(wrap(role: AppRole.admin, organizationId: null));
      await tester.pumpAndSettle();

      expect(
        find.textContaining('not part of the system administration role'),
        findsOneWidget,
      );
      expect(find.text('JV Alma CIS'), findsNothing);
      expect(find.textContaining('Your Foreman records'), findsNothing);
    },
  );

  group('Kiswahili (PHASE 3c), 320px phone, large text', () {
    final sw = TestLocale.sw;

    void swPhone(WidgetTester tester) {
      TestLocale.use(const Locale('sw'), scale: 1.3);
      TestLocale.narrowPhone(tester);
    }

    testWidgets('Admin: told in Kiswahili this is not their role', (
      tester,
    ) async {
      swPhone(tester);
      await tester.pumpWidget(wrap(role: AppRole.admin, organizationId: null));
      await tester.pumpAndSettle();
      expect(find.text(sw.mtgAdminNotRole), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Worker: told in Kiswahili who leads and records it', (
      tester,
    ) async {
      swPhone(tester);
      await tester.pumpWidget(
        wrap(role: AppRole.worker, organizationId: 'org-alpha'),
      );
      await tester.pumpAndSettle();
      expect(find.text(sw.mtgWorkerInfo), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Foreman: still the field day, titled in Kiswahili', (
      tester,
    ) async {
      swPhone(tester);
      await tester.pumpWidget(
        wrap(role: AppRole.foreman, organizationId: 'org-alpha'),
      );
      await tester.pumpAndSettle();
      expect(find.byType(ScheduledFieldDayScreen), findsOneWidget);
      expect(find.text(sw.fdTodaysWork), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Site Manager and Safety Officer: the review list in '
        'Kiswahili', (tester) async {
      swPhone(tester);
      await seedOrganization('org-alpha', name: 'JV Alma CIS');
      for (final role in [AppRole.siteManager, AppRole.safetyOfficer]) {
        await tester.pumpWidget(wrap(role: role, organizationId: 'org-alpha'));
        await tester.pumpAndSettle();
        expect(find.text(sw.navDailySafetyMeetings), findsOneWidget);
        expect(find.text('JV Alma CIS'), findsOneWidget);
        expect(find.byType(ScheduledFieldDayScreen), findsNothing);
      }
      expect(tester.takeException(), isNull);
    });

    testWidgets('a reviewer before set-up sees a Kiswahili message', (
      tester,
    ) async {
      swPhone(tester);
      await tester.pumpWidget(
        wrap(role: AppRole.siteManager, organizationId: null),
      );
      await tester.pumpAndSettle();
      expect(find.text(sw.mtgOrgNotSetUp), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a reviewer whose organization record is missing sees a '
        'Kiswahili message', (tester) async {
      swPhone(tester);
      await tester.pumpWidget(
        wrap(role: AppRole.siteManager, organizationId: 'org-missing'),
      );
      await tester.pumpAndSettle();
      expect(find.text(sw.mtgOrgLoadFailed), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
