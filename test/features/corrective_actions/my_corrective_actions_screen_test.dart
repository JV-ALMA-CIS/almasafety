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
import 'package:jva_safety/features/corrective_actions/data/corrective_action_repository.dart';
import 'package:jva_safety/features/corrective_actions/presentation/my_corrective_actions_screen.dart';

import '../../helpers/test_locale.dart';

class _FakeSession extends SessionController {
  /// An ACTIVE Worker membership in org-alpha by default. [role] null means
  /// no membership at all.
  _FakeSession({
    String uid = 'worker-1',
    AppRole? role = AppRole.worker,
    MembershipStatus membershipStatus = MembershipStatus.active,
    AccountStatus accountStatus = AccountStatus.active,
  }) : _profile = UserProfile(
         uid: uid,
         name: 'Test Worker',
         email: 'worker@example.com',
         accountStatus: accountStatus,
       ),
       _membership = role == null
           ? null
           : Membership(
               organizationId: 'org-alpha',
               role: role,
               status: membershipStatus,
             );

  final UserProfile _profile;
  final Membership? _membership;

  @override
  UserProfile? get profile => _profile;

  @override
  String? get activeOrganizationId => 'org-alpha';

  @override
  Membership? get activeMembership => _membership;
}

class _NoOrgSession extends SessionController {
  @override
  UserProfile? get profile => const UserProfile(
    uid: 'worker-1',
    name: 'Test Worker',
    email: 'worker@example.com',
    accountStatus: AccountStatus.active,
  );
}

void main() {
  late FakeFirebaseFirestore firestore;

  setUp(() {
    firestore = FakeFirebaseFirestore();
  });

  Future<void> seedAction(
    String id, {
    required String assignedTo,
    String status = 'open',
    String description = 'A corrective action',
    String? reviewFeedback,
    String? hazardId,
    Map<String, Object?> extra = const {},
  }) async {
    await firestore.doc('organizations/org-alpha/corrective_actions/$id').set({
      'organizationId': 'org-alpha',
      'projectId': 'project-1',
      'siteId': 'site-1',
      'meetingId': hazardId == null ? 'meeting-1' : null,
      'concernId': null,
      'hazardId': hazardId,
      'reviewFeedback': reviewFeedback,
      'assignedByName': 'Grace Achieng',
      'title': 'Action $id',
      'description': description,
      'assignedTo': assignedTo,
      'assignedBy': 'foreman-1',
      'dueDate': Timestamp.fromDate(DateTime(2026, 9, 1)),
      'status': status,
      'evidenceRequired': false,
      'createdAt': Timestamp.now(),
      'updatedAt': Timestamp.now(),
      ...extra,
    });
  }

  Widget buildApp({
    required SessionController session,
    CorrectiveActionRepository? repository,
  }) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider<SessionController>.value(value: session),
      ],
      child: MaterialApp(
        locale: TestLocale.locale,
        supportedLocales: TestLocale.supported,
        localizationsDelegates: TestLocale.delegates,
        builder: TestLocale.builder,
        home: MyCorrectiveActionsScreen(repository: repository),
      ),
    );
  }

  testWidgets('shows a message when the user has no organization', (
    tester,
  ) async {
    await tester.pumpWidget(buildApp(session: _NoOrgSession()));

    expect(
      find.textContaining('not yet assigned to an organization'),
      findsOneWidget,
    );
  });

  testWidgets('shows an empty state when nothing is assigned', (tester) async {
    final repository = CorrectiveActionRepository(
      firestoreService: FirestoreService(firestore: firestore),
      organizationId: 'org-alpha',
    );

    await tester.pumpWidget(
      buildApp(session: _FakeSession(), repository: repository),
    );
    await tester.pumpAndSettle();

    expect(find.text('Nothing assigned to you'), findsOneWidget);
  });

  testWidgets('shows only the signed-in worker\'s own assigned actions', (
    tester,
  ) async {
    await seedAction('ca1', assignedTo: 'worker-1', description: 'Mine');
    await seedAction('ca2', assignedTo: 'worker-2', description: 'Not mine');
    final repository = CorrectiveActionRepository(
      firestoreService: FirestoreService(firestore: firestore),
      organizationId: 'org-alpha',
    );

    await tester.pumpWidget(
      buildApp(session: _FakeSession(), repository: repository),
    );
    await tester.pumpAndSettle();

    expect(find.text('Mine'), findsOneWidget);
    expect(find.text('Not mine'), findsNothing);
  });

  testWidgets(
    'an open action offers Complete & Submit; a submittedForReview one '
    'does not',
    (tester) async {
      await seedAction('ca1', assignedTo: 'worker-1', status: 'open');
      await seedAction(
        'ca2',
        assignedTo: 'worker-1',
        status: 'submittedForReview',
      );
      final repository = CorrectiveActionRepository(
        firestoreService: FirestoreService(firestore: firestore),
        organizationId: 'org-alpha',
      );

      await tester.pumpWidget(
        buildApp(session: _FakeSession(), repository: repository),
      );
      await tester.pumpAndSettle();

      expect(find.text('Complete & Submit'), findsOneWidget);
      expect(find.textContaining('waiting for a supervisor'), findsOneWidget);
    },
  );

  testWidgets('a completed action offers no actions', (tester) async {
    await seedAction('ca1', assignedTo: 'worker-1', status: 'completed');
    final repository = CorrectiveActionRepository(
      firestoreService: FirestoreService(firestore: firestore),
      organizationId: 'org-alpha',
    );

    await tester.pumpWidget(
      buildApp(session: _FakeSession(), repository: repository),
    );
    await tester.pumpAndSettle();

    expect(find.text('Complete & Submit'), findsNothing);
  });

  testWidgets('a worker sees their jobs as To do / Waiting for review / Done, '
      'with who asked and where it came from', (tester) async {
    tester.view.physicalSize = const Size(800, 2000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await seedAction(
      'todo',
      assignedTo: 'worker-1',
      hazardId: 'hazard-1',
      reviewFeedback: 'Photo is blurry',
      status: 'inProgress',
    );
    await seedAction(
      'review',
      assignedTo: 'worker-1',
      status: 'submittedForReview',
    );
    await seedAction('done', assignedTo: 'worker-1', status: 'completed');
    final repository = CorrectiveActionRepository(
      firestoreService: FirestoreService(firestore: firestore),
      organizationId: 'org-alpha',
    );

    await tester.pumpWidget(
      buildApp(session: _FakeSession(), repository: repository),
    );
    await tester.pumpAndSettle();

    expect(find.text('To do'), findsOneWidget);
    expect(find.text('Waiting for review'), findsOneWidget);
    expect(find.text('Done'), findsOneWidget);
    expect(find.text('From a reported hazard'), findsOneWidget);
    expect(find.text('Asked by Grace Achieng'), findsWidgets);
    expect(find.text('Sent back'), findsOneWidget);
    expect(find.text('Reviewer: Photo is blurry'), findsOneWidget);
    expect(find.text('Complete & Submit'), findsOneWidget);
  });

  group('Complete & Submit — only while the assignee is still eligible', () {
    Future<void> pumpWith(WidgetTester tester, _FakeSession session) async {
      await seedAction(
        'ca1',
        assignedTo: 'worker-1',
        status: 'inProgress',
        reviewFeedback: 'Photo is blurry',
      );
      final repository = CorrectiveActionRepository(
        firestoreService: FirestoreService(firestore: firestore),
        organizationId: 'org-alpha',
      );
      await tester.pumpWidget(
        buildApp(session: session, repository: repository),
      );
      await tester.pumpAndSettle();
    }

    for (final role in [AppRole.worker, AppRole.foreman, AppRole.siteManager]) {
      testWidgets('an active ${role.name} assignee is offered it', (
        tester,
      ) async {
        await pumpWith(tester, _FakeSession(role: role));
        expect(find.text('Complete & Submit'), findsOneWidget);
      });
    }

    final ineligible = <String, _FakeSession Function()>{
      'a Safety Officer': () => _FakeSession(role: AppRole.safetyOfficer),
      'an admin membership': () => _FakeSession(role: AppRole.admin),
      'a suspended membership': () =>
          _FakeSession(membershipStatus: MembershipStatus.suspended),
      'a suspended account': () =>
          _FakeSession(accountStatus: AccountStatus.suspended),
      'no membership in the organization': () => _FakeSession(role: null),
    };
    ineligible.forEach((label, session) {
      testWidgets('$label: hidden, feedback still shown, and opening the '
          'action shows the read-only detail instead of the submit form', (
        tester,
      ) async {
        await pumpWith(tester, session());
        expect(find.text('Complete & Submit'), findsNothing);
        // Still informed: the action is listed with the reviewer's note.
        expect(find.text('Action ca1'), findsOneWidget);
        expect(find.text('Sent back'), findsOneWidget);

        await tester.tap(find.text('Action ca1'));
        await tester.pumpAndSettle();
        expect(find.text('Nothing has been submitted yet.'), findsOneWidget);
        expect(find.text('Complete & Submit'), findsNothing);
        expect(find.text('Submit for Review'), findsNothing);
      });
    });
  });

  group('tapping a card — where each status leads', () {
    Future<void> tapAction(
      WidgetTester tester,
      String status, {
      _FakeSession? session,
      Map<String, Object?> extra = const {},
    }) async {
      tester.view.physicalSize = const Size(800, 2000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await seedAction(
        'ca1',
        assignedTo: 'worker-1',
        status: status,
        extra: extra,
      );
      final repository = CorrectiveActionRepository(
        firestoreService: FirestoreService(firestore: firestore),
        organizationId: 'org-alpha',
      );
      await tester.pumpWidget(
        buildApp(session: session ?? _FakeSession(), repository: repository),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Action ca1'));
      await tester.pumpAndSettle();
    }

    // A previous submission that was sent back, so a resubmit control would
    // appear if anything still treated the action as submittable.
    final sentBack = <String, Object?>{
      'completionNote': 'First attempt',
      'submittedAt': Timestamp.fromDate(DateTime(2026, 8, 20)),
      'reviewFeedback': 'Photo is blurry',
    };

    for (final status in ['open', 'inProgress']) {
      testWidgets('an eligible Worker tapping a $status action reaches the '
          'submission form', (tester) async {
        await tapAction(tester, status);
        expect(find.text('Submit for Review'), findsOneWidget);
      });
    }

    testWidgets('an eligible Worker tapping an overdue action reaches the '
        'read-only detail, not the submission form', (tester) async {
      await tapAction(tester, 'overdue');
      expect(find.text('Submit for Review'), findsNothing);
      expect(find.text('Nothing has been submitted yet.'), findsOneWidget);
      expect(find.text('Complete & Submit'), findsNothing);
      expect(find.text('Resubmit evidence'), findsNothing);
    });

    testWidgets('an overdue action stays listed under To do with the '
        '"ask your supervisor to reopen it" guidance', (tester) async {
      await seedAction('ca1', assignedTo: 'worker-1', status: 'overdue');
      final repository = CorrectiveActionRepository(
        firestoreService: FirestoreService(firestore: firestore),
        organizationId: 'org-alpha',
      );
      await tester.pumpWidget(
        buildApp(session: _FakeSession(), repository: repository),
      );
      await tester.pumpAndSettle();
      expect(find.text('To do'), findsOneWidget);
      expect(find.text('Action ca1'), findsOneWidget);
      expect(
        find.text('Marked overdue — ask your supervisor to reopen it.'),
        findsOneWidget,
      );
      expect(find.text('Complete & Submit'), findsNothing);
    });

    testWidgets('an overdue action with an earlier, sent-back submission '
        'offers neither Complete & Submit nor Resubmit evidence', (
      tester,
    ) async {
      await tapAction(tester, 'overdue', extra: sentBack);
      expect(find.text('Submit for Review'), findsNothing);
      expect(find.text('First attempt'), findsOneWidget);
      expect(find.text('Complete & Submit'), findsNothing);
      expect(find.text('Resubmit evidence'), findsNothing);
    });

    testWidgets('an ineligible assignee tapping an overdue action also '
        'reaches the read-only detail', (tester) async {
      await tapAction(
        tester,
        'overdue',
        session: _FakeSession(membershipStatus: MembershipStatus.suspended),
        extra: sentBack,
      );
      expect(find.text('Submit for Review'), findsNothing);
      expect(find.text('First attempt'), findsOneWidget);
      expect(find.text('Complete & Submit'), findsNothing);
      expect(find.text('Resubmit evidence'), findsNothing);
    });

    testWidgets('a submittedForReview action still opens its detail, '
        'awaiting another reviewer', (tester) async {
      await tapAction(
        tester,
        'submittedForReview',
        extra: {
          'completionNote': 'Rail fitted',
          'submittedAt': Timestamp.fromDate(DateTime(2026, 8, 20)),
        },
      );
      expect(find.text('Submit for Review'), findsNothing);
      expect(find.text('Rail fitted'), findsOneWidget);
      expect(
        find.textContaining('Another reviewer must approve'),
        findsOneWidget,
      );
      expect(find.text('Resubmit evidence'), findsNothing);
    });

    testWidgets('a completed action still opens its read-only detail', (
      tester,
    ) async {
      await tapAction(
        tester,
        'completed',
        extra: {
          'completionNote': 'Rail fitted',
          'submittedAt': Timestamp.fromDate(DateTime(2026, 8, 20)),
          'completedAt': Timestamp.fromDate(DateTime(2026, 8, 21)),
        },
      );
      expect(find.text('Submit for Review'), findsNothing);
      expect(find.text('Rail fitted'), findsOneWidget);
      expect(find.text('Complete & Submit'), findsNothing);
      expect(find.text('Resubmit evidence'), findsNothing);
    });
  });

  group('PHASE 3c: in Kiswahili', () {
    final sw = TestLocale.sw;

    CorrectiveActionRepository repo() => CorrectiveActionRepository(
      firestoreService: FirestoreService(firestore: firestore),
      organizationId: 'org-alpha',
    );

    testWidgets('the empty state is in Kiswahili', (tester) async {
      TestLocale.use(const Locale('sw'), scale: 1.3);
      TestLocale.narrowPhone(tester);
      await tester.pumpWidget(
        buildApp(session: _FakeSession(), repository: repo()),
      );
      await tester.pumpAndSettle();

      expect(find.text(sw.caNothingAssigned), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('sections, origin and who asked are in Kiswahili at 320px '
        "and 1.3× text; the reviewer's words stay as written", (tester) async {
      TestLocale.use(const Locale('sw'), scale: 1.3);
      TestLocale.narrowPhone(tester, height: 3200);
      await seedAction(
        'todo',
        assignedTo: 'worker-1',
        hazardId: 'hazard-1',
        reviewFeedback: 'Photo is blurry',
        status: 'inProgress',
      );
      await seedAction(
        'review',
        assignedTo: 'worker-1',
        status: 'submittedForReview',
      );
      await seedAction('done', assignedTo: 'worker-1', status: 'completed');

      await tester.pumpWidget(
        buildApp(session: _FakeSession(), repository: repo()),
      );
      await tester.pumpAndSettle();

      expect(find.text(sw.caSectionToDo), findsOneWidget);
      expect(find.text(sw.caSectionWaiting), findsOneWidget);
      expect(find.text(sw.caSectionDone), findsOneWidget);
      expect(find.text(sw.caFromHazard), findsOneWidget);
      expect(find.text(sw.caAskedBy('Grace Achieng')), findsWidgets);
      expect(find.text(sw.caSentBack), findsOneWidget);
      expect(find.text(sw.caReviewerLine('Photo is blurry')), findsOneWidget);
      expect(find.text(sw.incCompleteSubmit), findsOneWidget);
      expect(find.text('Action todo'), findsOneWidget);
      expect(find.text('To do'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a suspended assignee is not offered Complete & Submit', (
      tester,
    ) async {
      TestLocale.use(const Locale('sw'), scale: 1.3);
      TestLocale.narrowPhone(tester);
      await seedAction('ca1', assignedTo: 'worker-1');

      await tester.pumpWidget(
        buildApp(
          session: _FakeSession(membershipStatus: MembershipStatus.suspended),
          repository: repo(),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Action ca1'), findsOneWidget);
      expect(find.text(sw.incCompleteSubmit), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });
}
