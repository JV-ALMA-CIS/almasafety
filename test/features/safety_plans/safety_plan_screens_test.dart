import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:jva_safety/core/services/firestore_service.dart';
import 'package:jva_safety/core/services/session_controller.dart';
import 'package:jva_safety/core/widgets/async_error_view.dart';
import 'package:jva_safety/features/authentication/domain/account_status.dart';
import 'package:jva_safety/features/authentication/domain/app_role.dart';
import 'package:jva_safety/features/authentication/domain/membership.dart';
import 'package:jva_safety/features/authentication/domain/user_profile.dart';
import 'package:jva_safety/features/organizations/data/organization_repository.dart';
import 'package:jva_safety/features/safety_plans/data/safety_plan_repository.dart';
import 'package:jva_safety/features/safety_plans/data/safety_plan_service.dart';
import 'package:jva_safety/features/safety_plans/domain/safety_plan_models.dart';
import 'package:jva_safety/features/safety_plans/presentation/safety_plan_version_screen.dart';
import 'package:jva_safety/features/safety_plans/presentation/safety_plans_screen.dart';

/// R2 Safety Plan screens. ALL MATERIAL IS SYNTHETIC — no real Safety Plan
/// content. The fake service stands in for the R2 callables; the screens
/// hold no rules of their own, so these tests check what each role is
/// OFFERED and that server summaries are shown as given.

const _org = 'org-alpha';

class _Session extends SessionController {
  _Session(this.role);
  final AppRole role;

  @override
  UserProfile? get profile => UserProfile(
    uid: 'user-1',
    name: 'User',
    email: 'user@example.com',
    accountStatus: AccountStatus.active,
    platformRole: role == AppRole.admin ? role : null,
  );

  Membership? get _membership => role == AppRole.admin
      ? null
      : Membership(
          organizationId: _org,
          role: role,
          status: MembershipStatus.active,
        );

  @override
  String? get activeOrganizationId => _membership?.organizationId;

  @override
  Membership? get activeMembership => _membership;
}

PlanVersionSummary _summary({
  String status = 'inReview',
  List<String> reviewBlockers = const ['Item i-2 is unverified.'],
  List<String> publishBlockers = const [],
}) => PlanVersionSummary.fromMap({
  'planId': 'plan-1',
  'versionId': 'v-1',
  'planTitle': 'SYNTHETIC plan',
  'versionNumber': 1,
  'kind': 'original',
  'status': status,
  'items': {'active': 2, 'unverified': 1, 'disputed': 0, 'verified': 1},
  'openIssues': 0,
  'documents': 1,
  'reviewBlockers': reviewBlockers,
  'publishBlockers': publishBlockers,
});

class _FakeService extends SafetyPlanService {
  _FakeService({this.queue = const [], PlanVersionSummary? summary})
    : _summaryValue = summary ?? _summary();

  final List<PlanVersionSummary> queue;
  final PlanVersionSummary _summaryValue;
  final List<String> calls = [];

  @override
  Future<List<PlanVersionSummary>> reviewQueue(String organizationId) async {
    calls.add('reviewQueue');
    return queue;
  }

  @override
  Future<PlanVersionSummary> summary(
    String org,
    String plan,
    String version,
  ) async {
    calls.add('summary');
    return _summaryValue;
  }
}

/// A queue call that fails once, then succeeds.
class _FlakyService extends _FakeService {
  int failures = 1;

  @override
  Future<List<PlanVersionSummary>> reviewQueue(String organizationId) async {
    calls.add('reviewQueue');
    if (failures > 0) {
      failures--;
      throw FirebaseException(plugin: 'cloud_functions', code: 'unavailable');
    }
    return [_summary(status: 'draft')];
  }
}

/// A plans stream that is DENIED once, then succeeds.
class _DeniedRepository extends SafetyPlanRepository {
  _DeniedRepository(FakeFirebaseFirestore db)
    : super(
        organizationId: _org,
        firestoreService: FirestoreService(firestore: db),
      );
  int failures = 1;

  @override
  Stream<List<SafetyPlan>> watchPlans() {
    if (failures > 0) {
      failures--;
      return Stream.error(
        FirebaseException(plugin: 'cloud_firestore', code: 'permission-denied'),
      );
    }
    return super.watchPlans();
  }
}

Future<FakeFirebaseFirestore> _seed({required String versionStatus}) async {
  final db = FakeFirebaseFirestore();
  await db.doc('organizations/$_org').set({
    'name': 'JV',
    'code': 'JV',
    'status': 'active',
  });
  const plans = 'organizations/$_org/safety_plans';
  await db.doc('$plans/plan-1').set({
    'title': 'SYNTHETIC plan',
    'projectId': 'project-1',
    'currentVersionId': versionStatus == 'published' ? 'v-1' : null,
    'currentVersionNumber': versionStatus == 'published' ? 1 : null,
    'openVersionId': versionStatus == 'published' ? null : 'v-1',
  });
  await db.doc('$plans/plan-2').set({
    'title': 'SYNTHETIC unpublished plan',
    'projectId': 'project-1',
    'openVersionId': 'v-x',
  });
  await db.doc('$plans/plan-1/versions/v-1').set({
    'versionNumber': 1,
    'kind': 'original',
    'status': versionStatus,
    'documentRevisionIds': ['r-1'],
  });
  await db.doc('$plans/plan-1/versions/v-1/items/i-1').set({
    'type': 'site',
    'fields': {'name': 'SYNTHETIC site'},
    'sourceText': 'SYNTHETIC verbatim text',
    'citations': [
      {'documentRevisionId': 'r-1', 'page': 1},
    ],
    'status': 'active',
    'verificationStatus': 'unverified',
  });
  await db.doc('$plans/plan-1/documents/d-1').set({'title': 'SYNTHETIC doc'});
  await db.doc('$plans/plan-1/documents/d-1/revisions/r-1').set({
    'fileName': 'synthetic.pdf',
    'revisionNumber': 1,
    'sizeBytes': 2048,
    'contentType': 'application/pdf',
  });
  return db;
}

Widget _wrap(AppRole role, Widget child) =>
    ChangeNotifierProvider<SessionController>(
      create: (_) => _Session(role),
      child: MaterialApp(home: Scaffold(body: child)),
    );

void main() {
  group('upload helpers', () {
    test('base64 chunks reassemble to the original bytes', () {
      final bytes = Uint8List.fromList(List.generate(10, (i) => i));
      final chunks = base64Chunks(bytes, 4);
      expect(chunks, hasLength(3));
      expect(chunks.expand(base64Decode).toList(), bytes);
    });

    test('the declared hash is the SHA-256 of the bytes', () {
      final bytes = Uint8List.fromList(utf8.encode('%PDF-SYNTHETIC'));
      expect(sha256Hex(bytes), sha256.convert(bytes).toString());
      expect(sha256Hex(bytes), hasLength(64));
    });
  });

  group('landing page', () {
    Future<void> pump(
      WidgetTester tester,
      AppRole role,
      FakeFirebaseFirestore db,
      _FakeService service,
    ) async {
      tester.view.physicalSize = const Size(900, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        _wrap(
          role,
          SafetyPlansScreen(
            service: service,
            repository: SafetyPlanRepository(
              organizationId: _org,
              firestoreService: FirestoreService(firestore: db),
            ),
            organizationRepository: OrganizationRepository(
              firestoreService: FirestoreService(firestore: db),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('a denied plans read and a failed queue show the reason and '
        'Retry — never an endless loading bar', (tester) async {
      final db = await _seed(versionStatus: 'draft');
      final service = _FlakyService();
      final repository = _DeniedRepository(db);
      tester.view.physicalSize = const Size(900, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        _wrap(
          AppRole.admin,
          SafetyPlansScreen(
            service: service,
            repository: repository,
            organizationRepository: OrganizationRepository(
              firestoreService: FirestoreService(firestore: db),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(LinearProgressIndicator), findsNothing);
      expect(find.byType(AsyncErrorView), findsNWidgets(2));
      expect(find.textContaining('No connection'), findsOneWidget);
      expect(find.textContaining('do not have access'), findsOneWidget);

      // Retry reloads the queue and, rebuilding the page, re-subscribes to
      // the plans: both now load.
      await tester.tap(find.byKey(const ValueKey('async-error-retry')).first);
      await tester.pumpAndSettle();
      expect(find.byType(AsyncErrorView), findsNothing);
      expect(service.calls.where((c) => c == 'reviewQueue'), hasLength(2));
      expect(find.text('SYNTHETIC unpublished plan'), findsOneWidget);
    });

    testWidgets('the Admin creates plans and sees work in progress', (
      tester,
    ) async {
      final db = await _seed(versionStatus: 'draft');
      final service = _FakeService(queue: [_summary(status: 'draft')]);
      await pump(tester, AppRole.admin, db, service);
      expect(find.text('New Safety Plan'), findsOneWidget);
      expect(find.text('In progress'), findsOneWidget);
      expect(find.text('SYNTHETIC unpublished plan'), findsOneWidget);
      expect(service.calls, contains('reviewQueue'));
    });

    testWidgets('the Safety Officer sees the review queue with its pending '
        'status, and creates nothing', (tester) async {
      final db = await _seed(versionStatus: 'inReview');
      final service = _FakeService(queue: [_summary()]);
      await pump(tester, AppRole.safetyOfficer, db, service);
      expect(find.text('Awaiting your review'), findsOneWidget);
      expect(find.textContaining('With the Safety Officer'), findsOneWidget);
      expect(find.textContaining('1 unverified'), findsOneWidget);
      expect(find.text('New Safety Plan'), findsNothing);
    });

    testWidgets('a Site Manager sees published baselines only — no queue, '
        'no drafts, no creation', (tester) async {
      final db = await _seed(versionStatus: 'published');
      final service = _FakeService();
      await pump(tester, AppRole.siteManager, db, service);
      expect(find.text('Published baselines'), findsOneWidget);
      expect(find.text('SYNTHETIC plan'), findsOneWidget);
      expect(find.text('SYNTHETIC unpublished plan'), findsNothing);
      expect(find.text('New Safety Plan'), findsNothing);
      expect(service.calls, isNot(contains('reviewQueue')));
    });

    testWidgets('Foremen and Workers are offered nothing', (tester) async {
      for (final role in [AppRole.foreman, AppRole.worker]) {
        final db = await _seed(versionStatus: 'published');
        await pump(tester, role, db, _FakeService());
        expect(find.textContaining('managed by the Admin'), findsOneWidget);
        expect(find.text('SYNTHETIC plan'), findsNothing);
      }
    });
  });

  group('version workspace', () {
    Future<void> pump(
      WidgetTester tester,
      AppRole role,
      FakeFirebaseFirestore db,
      _FakeService service,
    ) async {
      tester.view.physicalSize = const Size(900, 3000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        _wrap(
          role,
          SafetyPlanVersionScreen(
            organizationId: _org,
            planId: 'plan-1',
            versionId: 'v-1',
            service: service,
            repository: SafetyPlanRepository(
              organizationId: _org,
              firestoreService: FirestoreService(firestore: db),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('a draft offers the Admin upload, transcription and '
        'submission — not verification', (tester) async {
      final db = await _seed(versionStatus: 'draft');
      await pump(tester, AppRole.admin, db, _FakeService());
      for (final label in [
        'Upload document',
        'Transcribe an item',
        'Submit for Safety Officer review',
        'Record external approval',
        'Correct',
      ]) {
        expect(find.text(label), findsWidgets, reason: label);
      }
      expect(find.text('Verify'), findsNothing);
      expect(find.text('Complete the review'), findsNothing);
      expect(find.text('Publish baseline'), findsNothing);
      expect(find.text('SYNTHETIC verbatim text'), findsOneWidget);
      expect(find.text('synthetic.pdf', skipOffstage: false), findsNothing);
      expect(find.textContaining('synthetic.pdf'), findsOneWidget);
    });

    testWidgets('in review, the Safety Officer verifies and completes; the '
        'server blockers are shown as given', (tester) async {
      final db = await _seed(versionStatus: 'inReview');
      await pump(tester, AppRole.safetyOfficer, db, _FakeService());
      for (final label in [
        'Verify',
        'Dispute',
        'Complete the review',
        'Return to the Admin',
        'Raise an issue',
      ]) {
        expect(find.text(label), findsWidgets, reason: label);
      }
      expect(find.text('Upload document'), findsNothing);
      expect(find.text('Correct'), findsNothing);
      expect(find.text('Item i-2 is unverified.'), findsOneWidget);
    });

    testWidgets('in review, the Admin can no longer edit content', (
      tester,
    ) async {
      final db = await _seed(versionStatus: 'inReview');
      await pump(tester, AppRole.admin, db, _FakeService());
      expect(find.text('Upload document'), findsNothing);
      expect(find.text('Transcribe an item'), findsNothing);
      expect(find.text('Correct'), findsNothing);
      expect(find.text('Verify'), findsNothing);
    });

    testWidgets('a reviewed version offers the Admin publication', (
      tester,
    ) async {
      final db = await _seed(versionStatus: 'reviewed');
      await pump(
        tester,
        AppRole.admin,
        db,
        _FakeService(
          summary: _summary(
            status: 'reviewed',
            reviewBlockers: const [],
            publishBlockers: const [
              'The external joint approval is not recorded.',
            ],
          ),
        ),
      );
      expect(find.text('Publish baseline'), findsOneWidget);
      expect(find.text('Reopen for changes'), findsOneWidget);
      expect(
        find.text('The external joint approval is not recorded.'),
        findsOneWidget,
      );
    });

    testWidgets('a Site Manager reads a published baseline with no actions '
        'and no issues or summary', (tester) async {
      final db = await _seed(versionStatus: 'published');
      final service = _FakeService();
      await pump(tester, AppRole.siteManager, db, service);
      expect(find.textContaining('SYNTHETIC site'), findsWidgets);
      for (final label in [
        'Upload document',
        'Verify',
        'Correct',
        'Publish baseline',
        'Raise an issue',
        'Issues',
      ]) {
        expect(find.text(label), findsNothing, reason: label);
      }
      expect(service.calls, isNot(contains('summary')));
    });
  });
}
