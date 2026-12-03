import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:jva_safety/core/errors/app_exception.dart';
import 'package:jva_safety/core/services/firestore_service.dart';
import 'package:jva_safety/core/services/session_controller.dart';
import 'package:jva_safety/core/widgets/async_error_view.dart';
import 'package:jva_safety/core/widgets/choice_list.dart';
import 'package:jva_safety/features/authentication/domain/account_status.dart';
import 'package:jva_safety/features/authentication/domain/app_role.dart';
import 'package:jva_safety/features/authentication/domain/membership.dart';
import 'package:jva_safety/features/authentication/domain/user_profile.dart';
import 'package:jva_safety/features/organizations/data/organization_repository.dart';
import 'package:jva_safety/features/organizations/data/project_repository.dart';
import 'package:jva_safety/features/organizations/data/site_repository.dart';
import 'package:jva_safety/features/safety_plans/data/safety_plan_repository.dart';
import 'package:jva_safety/features/safety_plans/data/safety_plan_service.dart';
import 'package:jva_safety/features/safety_plans/domain/safety_plan_models.dart';
import 'package:jva_safety/features/safety_plans/presentation/plan_documents_panel.dart';
import 'package:jva_safety/features/safety_plans/presentation/safety_plan_dialogs.dart';
import 'package:jva_safety/features/safety_plans/presentation/plan_intake.dart';
import 'package:jva_safety/features/safety_plans/presentation/safety_plan_screen.dart';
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

  @override
  Future<void> startReview(String org, String plan, String version) async =>
      calls.add('startReview');

  @override
  Future<void> submitForReview(String org, String plan, String version) async =>
      calls.add('submit');

  @override
  Future<void> withdrawVersion(
    String org,
    String plan,
    String version,
    String reason,
  ) async => calls.add('withdraw:$reason');

  @override
  Future<({int verified, int skipped, String? firstReason})> verifyAll(
    String org,
    String plan,
    String version,
  ) async {
    calls.add('verifyAll');
    return (verified: 1, skipped: 0, firstReason: null);
  }
}

/// Records the intake's calls.
class _IntakeService extends SafetyPlanService {
  _IntakeService({this.failUpload = false});
  final bool failUpload;
  final calls = <String>[];

  @override
  Future<String> createPlan({
    required String organizationId,
    String? projectId,
    required String title,
    String? siteId,
  }) async {
    calls.add('createPlan:project=$projectId:$title');
    return 'plan-new';
  }

  @override
  Future<String> startVersion({
    required String organizationId,
    required String planId,
    required bool amendment,
  }) async {
    calls.add('startVersion:${amendment ? 'amendment' : 'original'}');
    return 'v-new';
  }

  @override
  Future<void> uploadDocument({
    required String organizationId,
    required String planId,
    required String versionId,
    required Uint8List bytes,
    required String fileName,
    required String contentType,
    String? documentId,
    String? title,
    String? role,
    void Function(double fraction)? onProgress,
  }) async {
    if (failUpload) {
      throw const NetworkException('No connection to JVA Safety.');
    }
    calls.add('upload:$fileName:$role');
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
  await db.doc('organizations/$_org/projects/project-1').set({
    'organizationId': _org,
    'name': 'SYNTHETIC project',
    'code': 'SYN',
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
  await db.doc('$plans/plan-1/documents/d-1').set({
    'title': 'SYNTHETIC doc',
    'role': 'safetyPlan',
  });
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

    testWidgets('adding a document to a plan with no AHA defaults to AHA', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () => pickSourceDocument(
                context,
                existing: const [
                  PlanDocumentRevision(
                    documentId: 'plan-doc',
                    revisionId: 'plan-rev',
                    title: 'SYNTHETIC Safety Plan',
                    fileName: 'plan.pdf',
                    revisionNumber: 1,
                    sizeBytes: 10,
                    contentType: 'application/pdf',
                    role: 'safetyPlan',
                  ),
                ],
              ),
              child: const Text('Add document'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Add document'));
      await tester.pumpAndSettle();

      final ahaOption = find.ancestor(
        of: find.text('Activity Hazard Analysis'),
        matching: find.byType(ChoiceTile),
      );
      expect(tester.widget<ChoiceTile>(ahaOption).selected, isTrue);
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
            projectRepository: ProjectRepository(
              firestoreService: FirestoreService(firestore: db),
              organizationId: _org,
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
            projectRepository: ProjectRepository(
              firestoreService: FirestoreService(firestore: db),
              organizationId: _org,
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
      await tester.tap(
        find.byKey(const ValueKey('project-plan-folder-project-1')),
      );
      await tester.pumpAndSettle();
      expect(find.text('SYNTHETIC unpublished plan'), findsOneWidget);
    });

    testWidgets('the Admin creates plans and sees work in progress', (
      tester,
    ) async {
      final db = await _seed(versionStatus: 'draft');
      await db
          .doc('organizations/$_org/safety_plans/plan-1/documents/d-aha')
          .set({'title': 'SYNTHETIC AHA', 'role': 'aha'});
      await db
          .doc(
            'organizations/$_org/safety_plans/plan-1/documents/d-aha/revisions/a-1',
          )
          .set({
            'fileName': 'synthetic-aha.pdf',
            'revisionNumber': 1,
            'sizeBytes': 1024,
            'contentType': 'application/pdf',
            'planVersionId': 'v-1',
          });
      await db
          .doc('organizations/$_org/safety_plans/plan-1/versions/v-1')
          .update({
            'documentRevisionIds': ['r-1', 'a-1'],
          });
      final service = _FakeService(queue: [_summary(status: 'draft')]);
      await pump(tester, AppRole.admin, db, service);
      expect(find.text('New Safety Plan'), findsOneWidget);
      expect(find.text('In progress'), findsOneWidget);
      final contractFolder = find.byKey(
        const ValueKey('project-plan-folder-project-1'),
      );
      expect(contractFolder, findsOneWidget);
      await tester.tap(contractFolder);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('back-to-contract-folders')), findsOne);
      expect(
        find.byKey(const ValueKey('project-plan-folder-project-1')),
        findsNothing,
      );
      expect(find.text('SYNTHETIC unpublished plan'), findsOneWidget);
      expect(find.text('SYNTHETIC doc'), findsOneWidget);
      expect(find.text('SYNTHETIC AHA'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('select-plan-revision-plan-1-v-1')),
        findsOne,
      );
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
      expect(find.text('Published plans by contract'), findsOneWidget);
      await tester.tap(
        find.byKey(const ValueKey('project-plan-folder-project-1')),
      );
      await tester.pumpAndSettle();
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

  group('plan page — documents (Safety Plan, AHA, approval evidence)', () {
    /// A plan whose v1 is PUBLISHED (plan rev 1, AHA rev 1) and whose draft
    /// v2 holds the revised AHA (rev 2): every revision stays listed.
    Future<FakeFirebaseFirestore> seedDocs() async {
      final db = FakeFirebaseFirestore();
      const plan = 'organizations/$_org/safety_plans/plan-9';
      await db.doc(plan).set({
        'title': 'SYNTHETIC Lonetree plan',
        'projectId': 'project-1',
        'currentVersionId': 'v-1',
        'currentVersionNumber': 1,
        'openVersionId': 'v-2',
      });
      await db.doc('$plan/versions/v-1').set({
        'versionNumber': 1,
        'kind': 'original',
        'status': 'published',
        'documentRevisionIds': ['p-1', 'a-1'],
      });
      await db.doc('$plan/versions/v-2').set({
        'versionNumber': 2,
        'kind': 'amendment',
        'status': 'draft',
        'documentRevisionIds': ['p-1', 'a-2'],
      });
      Future<void> doc(String id, String title, String role) =>
          db.doc('$plan/documents/$id').set({'title': title, 'role': role});
      Future<void> rev(String doc, String id, int n, String version) =>
          db.doc('$plan/documents/$doc/revisions/$id').set({
            'revisionNumber': n,
            'fileName': '$id.pdf',
            'sizeBytes': 2048,
            'contentType': 'application/pdf',
            'planVersionId': version,
            'uploadedByName': 'SYNTHETIC Admin',
            'uploadedAt': Timestamp.fromDate(DateTime(2026, 12, 2, 9)),
          });
      await doc('plan-doc', 'SYNTHETIC Safety Plan', 'safetyPlan');
      await doc('aha-doc', 'SYNTHETIC AHA roofing', 'aha');
      await rev('plan-doc', 'p-1', 1, 'v-1');
      await rev('aha-doc', 'a-1', 1, 'v-1');
      await rev('aha-doc', 'a-2', 2, 'v-2');
      return db;
    }

    Future<void> pumpPlan(
      WidgetTester tester,
      AppRole role,
      FakeFirebaseFirestore db, {
      double height = 3000,
    }) async {
      tester.view.physicalSize = Size(900, height);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        _wrap(
          role,
          SafetyPlanScreen(
            organizationId: _org,
            planId: 'plan-9',
            service: _FakeService(),
            repository: SafetyPlanRepository(
              organizationId: _org,
              firestoreService: FirestoreService(firestore: db),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('the Admin sees the Safety Plan and AHA in their own '
        'sections, every revision kept, with date, uploader and status', (
      tester,
    ) async {
      await pumpPlan(tester, AppRole.admin, await seedDocs());
      expect(find.byKey(const ValueKey('documents-safetyPlan')), findsOne);
      expect(find.byKey(const ValueKey('documents-aha')), findsOne);
      expect(find.text('Activity Hazard Analysis (AHA)'), findsOne);
      // The AHA: rev 2 (draft v2) is the latest; rev 1 stays listed.
      expect(find.textContaining('Rev 2 · a-2.pdf'), findsOne);
      expect(find.textContaining('Rev 1 · a-1.pdf'), findsOne);
      expect(find.textContaining('SYNTHETIC Admin'), findsNWidgets(3));
      expect(find.textContaining('2026-12-02 09:00'), findsNWidgets(3));
      expect(
        find.textContaining('Uploaded — being transcribed (draft v2)'),
        findsWidgets,
      );
      // Uploading is not approval: only the published version's plan
      // revision is "adopted"; the replaced AHA rev 1 is shown as such.
      expect(
        find.textContaining('Adopted — published baseline v1'),
        findsWidgets,
      );
      expect(find.byKey(const ValueKey('download-a-1')), findsOne);
      expect(find.byKey(const ValueKey('download-a-2')), findsOne);
      // Uploading new documents or revisions happens in the open draft.
      expect(find.byKey(const ValueKey('upload-documents')), findsOne);
      expect(find.byKey(const ValueKey('add-aha-from-plan')), findsOne);
      expect(find.textContaining('Add the AHA to draft v2'), findsOne);
    });

    testWidgets('the plan page keeps the add-AHA action at the top and '
        'exposes scrolling', (tester) async {
      await pumpPlan(tester, AppRole.admin, await seedDocs(), height: 700);
      final button = find.byKey(const ValueKey('add-aha-from-plan'));
      expect(button, findsOne);
      expect(
        tester.getRect(button).bottom,
        lessThan(tester.view.physicalSize.height),
      );
      expect(find.byType(Scrollbar), findsNothing);
      final planList = tester.widget<ListView>(
        find.byKey(const PageStorageKey<String>('safety-plan-plan-9')),
      );
      expect(planList.primary, isFalse);
      expect(planList.controller, isNotNull);
      final scrollable = find
          .descendant(
            of: find.byKey(const PageStorageKey<String>('safety-plan-plan-9')),
            matching: find.byType(Scrollable),
          )
          .first;
      final scrollState = tester.state<ScrollableState>(scrollable);
      expect(scrollState.position.maxScrollExtent, greaterThan(0));
      await tester.drag(
        find.byKey(const PageStorageKey<String>('safety-plan-plan-9')),
        const Offset(0, -300),
      );
      await tester.pumpAndSettle();
      expect(scrollState.position.pixels, greaterThan(0));
    });

    testWidgets('the Safety Officer sees the documents but cannot upload', (
      tester,
    ) async {
      await pumpPlan(tester, AppRole.safetyOfficer, await seedDocs());
      expect(find.byKey(const ValueKey('documents-aha')), findsOne);
      expect(find.byKey(const ValueKey('upload-documents')), findsNothing);
    });

    test('a revision\'s status comes from its version — never "approved" '
        'just because it was uploaded', () {
      const r = PlanDocumentRevision(
        documentId: 'd',
        revisionId: 'r',
        title: 't',
        fileName: 'f',
        revisionNumber: 1,
        sizeBytes: 1,
        contentType: 'application/pdf',
        planVersionId: 'v',
      );
      PlanVersion v(String status, {List<String> revs = const ['r']}) =>
          PlanVersion(
            id: 'v',
            versionNumber: 3,
            isAmendment: false,
            status: PlanVersionStatus.fromId(status),
            documentRevisionIds: revs,
          );
      expect(revisionStatus(r, const []).label, 'Uploaded');
      expect(revisionStatus(r, [v('draft')]).label, contains('draft v3'));
      expect(
        revisionStatus(r, [v('inReview')]).label,
        'Under Safety Officer review (v3)',
      );
      expect(
        revisionStatus(r, [v('published')]).label,
        'Adopted — published baseline v3',
      );
      expect(
        revisionStatus(r, [
          v('draft', revs: const ['other']),
        ]).label,
        'Replaced by a later revision',
      );
    });
  });

  group('one-step intake: Safety Plan and AHA, no project by hand', () {
    test('a title comes from the file name', () {
      expect(
        titleFromFileName('Lonetree_Safety-Plan_v2.pdf'),
        'Lonetree Safety Plan v2',
      );
      expect(titleFromFileName('.pdf'), 'Safety Plan');
    });

    test('the plan and its draft are created with NO project and both '
        'documents stored with their roles', () async {
      final service = _IntakeService();
      final outcome = await runPlanIntake(
        service: service,
        organizationId: _org,
        choice: IntakeChoice(
          safetyPlan: IntakeFile(name: 'plan.pdf', bytes: Uint8List(4)),
          aha: IntakeFile(name: 'aha.pdf', bytes: Uint8List(4)),
          title: 'SYNTHETIC plan',
        ),
      );
      expect(outcome.error, isNull);
      expect(outcome.planId, 'plan-new');
      expect(outcome.versionId, 'v-new');
      expect(service.calls, [
        'createPlan:project=null:SYNTHETIC plan',
        'startVersion:original',
        'upload:plan.pdf:safetyPlan',
        'upload:aha.pdf:aha',
      ]);
    });

    test('a failure after the plan exists keeps it and says how to '
        'continue', () async {
      final service = _IntakeService(failUpload: true);
      final outcome = await runPlanIntake(
        service: service,
        organizationId: _org,
        choice: IntakeChoice(
          safetyPlan: IntakeFile(name: 'plan.pdf', bytes: Uint8List(4)),
          title: 'SYNTHETIC plan',
        ),
      );
      expect(outcome.planId, 'plan-new');
      expect(outcome.error, contains('open it to retry'));
    });

    testWidgets('the dialog needs the Safety Plan PDF and warns when the '
        'AHA is missing', (tester) async {
      final picks = [
        FilePickerResult([
          PlatformFile(
            name: 'Lonetree_Safety_Plan.pdf',
            size: 4,
            bytes: Uint8List(4),
          ),
        ]),
      ];
      IntakeChoice? chosen;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () async => chosen = await pickPlanDocuments(
                context,
                picker: () async => picks.removeAt(0),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      ElevatedButton upload() => tester.widget<ElevatedButton>(
        find.byKey(const ValueKey('start-intake')),
      );
      expect(upload().onPressed, isNull);
      await tester.tap(find.byKey(const ValueKey('pick-safety-plan')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('no-aha-warning')), findsOne);
      expect(find.text('Lonetree Safety Plan'), findsOne);
      await tester.tap(find.byKey(const ValueKey('start-intake')));
      await tester.pumpAndSettle();
      expect(chosen?.title, 'Lonetree Safety Plan');
      expect(chosen?.aha, isNull);
    });
  });

  group('confirming the project the documents name', () {
    Future<Map<String, Object?>?> confirm(
      WidgetTester tester,
      PlanProjectIdentity identity,
    ) async {
      Map<String, Object?>? decision;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () async =>
                  decision = await confirmPlanProject(context, identity),
              child: const Text('open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      return decision;
    }

    testWidgets('no duplicate: create it as named', (tester) async {
      await confirm(
        tester,
        const PlanProjectIdentity(
          needsDecision: true,
          name: 'SYNTHETIC Roof Replacement',
          code: 'SRR-9',
        ),
      );
      expect(find.text('Create "SYNTHETIC Roof Replacement"'), findsOne);
      await tester.tap(find.byKey(const ValueKey('confirm-project')));
      await tester.pumpAndSettle();
    });

    testWidgets('a likely duplicate: only linking is offered', (tester) async {
      Map<String, Object?>? decision;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () async => decision = await confirmPlanProject(
                context,
                const PlanProjectIdentity(
                  needsDecision: true,
                  name: 'SYNTHETIC Roof Replacement',
                  duplicates: [
                    (id: 'p-1', name: 'Synthetic roof replacement', code: ''),
                  ],
                ),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Create'), findsNothing);
      await tester.tap(find.byKey(const ValueKey('confirm-project')));
      await tester.pumpAndSettle();
      expect(decision, {'kind': 'link', 'projectId': 'p-1'});
    });

    testWidgets('no project name in the documents: nothing to confirm', (
      tester,
    ) async {
      await confirm(tester, const PlanProjectIdentity(needsDecision: true));
      expect(find.byKey(const ValueKey('no-project-name')), findsOne);
      expect(find.byKey(const ValueKey('confirm-project')), findsNothing);
    });
  });

  group('no projects yet', () {
    testWidgets('New Safety Plan says to create the project first', (
      tester,
    ) async {
      final db = FakeFirebaseFirestore();
      await db.doc('organizations/$_org').set({
        'name': 'JV',
        'code': 'JV',
        'status': 'active',
      });
      tester.view.physicalSize = const Size(900, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        _wrap(
          AppRole.admin,
          SafetyPlansScreen(
            service: _FakeService(),
            repository: SafetyPlanRepository(
              organizationId: _org,
              firestoreService: FirestoreService(firestore: db),
            ),
            organizationRepository: OrganizationRepository(
              firestoreService: FirestoreService(firestore: db),
            ),
            projectRepository: ProjectRepository(
              firestoreService: FirestoreService(firestore: db),
              organizationId: _org,
            ),
            siteRepository: SiteRepository(
              firestoreService: FirestoreService(firestore: db),
              organizationId: _org,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('create the project first'), findsOne);
      await tester.tap(find.text('New Safety Plan'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('no-projects')), findsOne);
      expect(find.text('Go to Projects'), findsOne);
    });
  });

  group('version workspace', () {
    testWidgets('renders the version workspace at a 374.67 logical-pixel '
        'mobile width without type errors', (tester) async {
      final db = await _seed(versionStatus: 'draft');
      tester.view.physicalSize = const Size(562, 1200);
      tester.view.devicePixelRatio = 1.5;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        _wrap(
          AppRole.admin,
          SafetyPlanVersionScreen(
            organizationId: _org,
            planId: 'plan-1',
            versionId: 'v-1',
            service: _FakeService(),
            repository: SafetyPlanRepository(
              organizationId: _org,
              firestoreService: FirestoreService(firestore: db),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('add-aha-document')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    Future<void> pump(
      WidgetTester tester,
      AppRole role,
      FakeFirebaseFirestore db,
      _FakeService service, {
      double height = 3000,
    }) async {
      tester.view.physicalSize = Size(900, height);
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
      final service = _FakeService();
      await pump(tester, AppRole.admin, db, service);
      for (final label in [
        'Add AHA document',
        'Transcribe an item',
        'Submit for Safety Officer review',
        'Correct',
      ]) {
        expect(find.text(label), findsWidgets, reason: label);
      }
      expect(find.text('Record external approval'), findsNothing);
      expect(find.text('Verify'), findsNothing);
      expect(find.text('Complete the review'), findsNothing);
      expect(find.text('Publish baseline'), findsNothing);
      expect(find.text('SYNTHETIC verbatim text'), findsOneWidget);
      expect(find.text('synthetic.pdf', skipOffstage: false), findsNothing);
      expect(find.textContaining('synthetic.pdf'), findsOneWidget);
      expect(find.byKey(const ValueKey('add-aha-document')), findsOne);
      expect(find.byKey(const ValueKey('withdraw-plan-version')), findsOne);
      expect(find.text('Withdraw version 1'), findsOne);
      expect(
        find.textContaining('documents and review history are preserved'),
        findsOne,
      );

      await tester.tap(find.byKey(const ValueKey('withdraw-plan-version')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Withdraw version'));
      await tester.pumpAndSettle();
      expect(find.text('Enter a reason to continue.'), findsOneWidget);
      await tester.enterText(
        find.byType(TextField),
        'SYNTHETIC duplicate amendment',
      );
      await tester.pump();
      await tester.tap(find.text('Withdraw version'));
      await tester.pumpAndSettle();
      expect(service.calls, contains('withdraw:SYNTHETIC duplicate amendment'));
      expect(find.text('Version withdrawn.'), findsOneWidget);
    });

    testWidgets('a long version remains scrollable and keeps AHA upload at '
        'the top', (tester) async {
      final db = await _seed(versionStatus: 'draft');
      await pump(tester, AppRole.admin, db, _FakeService(), height: 700);
      final listKey = const PageStorageKey<String>('plan-version-plan-1-v-1');
      final list = find.byKey(listKey);
      final versionList = tester.widget<ListView>(list);
      expect(versionList.primary, isFalse);
      expect(versionList.controller, isNotNull);
      final scrollable = find
          .descendant(of: list, matching: find.byType(Scrollable))
          .first;
      final state = tester.state<ScrollableState>(scrollable);
      expect(state.position.maxScrollExtent, greaterThan(0));
      expect(find.byKey(const ValueKey('add-aha-document')), findsOne);
      expect(
        tester.getRect(find.byKey(const ValueKey('add-aha-document'))).bottom,
        lessThan(tester.view.physicalSize.height),
      );

      await tester.drag(list, const Offset(0, -500));
      await tester.pumpAndSettle();
      expect(state.position.pixels, greaterThan(0));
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

    testWidgets('a draft with items tells the Admin the next step: submit to '
        'the Safety Officer', (tester) async {
      final db = await _seed(versionStatus: 'draft');
      final service = _FakeService();
      await pump(tester, AppRole.admin, db, service);
      expect(find.byKey(const ValueKey('next-submit')), findsOne);
      await tester.tap(find.byKey(const ValueKey('submit-for-review')));
      await tester.pumpAndSettle();
      expect(service.calls, contains('submit'));
    });

    testWidgets('in review, the Safety Officer can verify all remaining '
        'items only after confirming they were checked', (tester) async {
      final db = await _seed(versionStatus: 'inReview');
      final service = _FakeService();
      await pump(tester, AppRole.safetyOfficer, db, service);
      expect(find.byKey(const ValueKey('next-submit')), findsNothing);
      await tester.tap(find.text('Verify all remaining items'));
      await tester.pumpAndSettle();
      FilledButton confirm() => tester.widget<FilledButton>(
        find.byKey(const ValueKey('confirm-verify-all')),
      );
      expect(confirm().onPressed, isNull);
      await tester.tap(find.textContaining('I checked every item'));
      await tester.pumpAndSettle();
      expect(confirm().onPressed, isNotNull);
      await tester.tap(find.byKey(const ValueKey('confirm-verify-all')));
      await tester.pumpAndSettle();
      expect(service.calls, contains('verifyAll'));
    });

    testWidgets('a Safety Officer opening a draft is told it is still being '
        'prepared and will reach them when submitted', (tester) async {
      final db = await _seed(versionStatus: 'draft');
      await pump(tester, AppRole.safetyOfficer, db, _FakeService());
      expect(find.byKey(const ValueKey('officer-waiting')), findsOne);
      expect(find.byKey(const ValueKey('officer-verify-not-yet')), findsOne);
      expect(find.text('Verify'), findsNothing);
    });

    testWidgets('a Safety Officer can start verifying a draft the Admin '
        'has not submitted', (tester) async {
      final db = await _seed(versionStatus: 'draft');
      final service = _FakeService();
      await pump(tester, AppRole.safetyOfficer, db, service);
      final start = find.byKey(const ValueKey('officer-start-review'));
      await tester.scrollUntilVisible(start, 200);
      await tester.tap(start);
      await tester.pumpAndSettle();
      expect(service.calls, contains('startReview'));
    });

    testWidgets('in review, Verify all sits in the Transcribed items section '
        'for the Safety Officer', (tester) async {
      final db = await _seed(versionStatus: 'inReview');
      final service = _FakeService();
      await pump(tester, AppRole.safetyOfficer, db, service);
      final button = find.byKey(const ValueKey('verify-all-items'));
      await tester.scrollUntilVisible(button, 200);
      await tester.tap(button);
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('I checked every item'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('confirm-verify-all')));
      await tester.pumpAndSettle();
      expect(service.calls, contains('verifyAll'));
    });

    testWidgets('the Admin is never offered Verify all', (tester) async {
      final db = await _seed(versionStatus: 'inReview');
      await pump(tester, AppRole.admin, db, _FakeService());
      expect(find.text('Verify all remaining items'), findsNothing);
      expect(find.byKey(const ValueKey('verify-all-items')), findsNothing);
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

    testWidgets(
      'a reviewed version puts Admin publishing in reach before AI proposals',
      (tester) async {
        final db = await _seed(versionStatus: 'reviewed');
        await pump(
          tester,
          AppRole.admin,
          db,
          _FakeService(
            summary: _summary(
              status: 'reviewed',
              reviewBlockers: const [],
              publishBlockers: const [],
            ),
          ),
          height: 800,
        );
        final publishButton = find.byKey(const ValueKey('publish-baseline'));
        expect(find.byKey(const ValueKey('publish-priority')), findsOneWidget);
        final publishRect = tester.getRect(publishButton);
        expect(publishRect.top, greaterThanOrEqualTo(0));
        expect(publishRect.bottom, lessThan(tester.view.physicalSize.height));
        expect(find.text('Publish baseline'), findsOneWidget);
        await tester.drag(
          find.byKey(const PageStorageKey<String>('plan-version-plan-1-v-1')),
          const Offset(0, -600),
        );
        await tester.pumpAndSettle();
        expect(find.text('Reopen for changes'), findsOneWidget);
        expect(find.text('External approval not recorded'), findsNothing);
      },
    );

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
