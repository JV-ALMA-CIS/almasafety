import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import '../../helpers/test_locale.dart';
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
import 'package:jva_safety/features/safety_plans/data/safety_plan_repository.dart';
import 'package:jva_safety/features/safety_plans/data/safety_plan_service.dart';
import 'package:jva_safety/features/safety_plans/domain/ai_extraction_models.dart';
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
const _planVersion =
    'organizations/$_org/safety_plans/plan-1/versions/v-1';

class _Session extends SessionController {
  _Session(this.role, {this.organizationId = _org});
  final AppRole role;
  final String organizationId;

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
          organizationId: organizationId,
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

Map<Object?, Object?> _aiProposal(
  String id,
  String type,
  Map<String, String> fields, {
  String? parent,
  bool unresolved = false,
}) => {
  'proposalId': id,
  'runId': 'run-1',
  'kind': 'item',
  'type': type,
  'fields': fields,
  'sourceText': 'SYNTHETIC quote',
  'citation': {
    'documentRevisionId': 'r-1',
    'documentTitle': 'SYNTHETIC doc',
    'page': 8,
  },
  'flags': [
    if (unresolved)
      {'type': 'parentUnresolved', 'note': 'n', 'origin': 'validator'},
  ],
  'status': 'proposed',
  'parentProposalId': parent,
};

class _FakeService extends SafetyPlanService {
  _FakeService({this.queue = const [], PlanVersionSummary? summary})
    : _summaryValue = summary ?? _summary();

  final List<PlanVersionSummary> queue;
  final PlanVersionSummary _summaryValue;
  final List<String> calls = [];

  /// What Gemini proposed; null when the service cannot be reached.
  List<Map<Object?, Object?>>? proposals;

  void _decided(String id, String status) {
    for (final p in proposals ?? const <Map<Object?, Object?>>[]) {
      if (p['proposalId'] == id) p['status'] = status;
    }
  }

  @override
  Future<AiExtractionState> aiExtraction(
    String org,
    String plan,
    String version,
  ) async {
    if (proposals == null) throw const NetworkException('offline');
    return AiExtractionState.fromMap({
      'gate': {'enabled': true},
      'runs': const <Object?>[],
      'proposals': proposals,
    });
  }

  @override
  Future<
    ({
      int adopted,
      int skipped,
      String? firstReason,
      List<({String proposalId, String? reason})> skippedDetails,
      bool submitted,
    })
  >
  adoptAllAiProposals(
    String org,
    String plan,
    String version, {
    String? type,
    bool submit = false,
  }) async {
    calls.add('adoptAll');
    _decided('p-wp', 'adopted');
    return (
      adopted: 1,
      skipped: 0,
      firstReason: null,
      skippedDetails: const <({String proposalId, String? reason})>[],
      submitted: false,
    );
  }

  @override
  Future<void> adoptAiProposal({
    required String organizationId,
    required String planId,
    required String versionId,
    required String proposalId,
    Map<String, String>? fields,
    String? sourceText,
    String? parentItemId,
  }) async {
    calls.add('adopt:$proposalId:$parentItemId');
    _decided(proposalId, 'adopted');
  }

  @override
  Future<void> rejectAiProposal({
    required String organizationId,
    required String planId,
    required String versionId,
    required String proposalId,
    String? reason,
  }) async {
    calls.add('reject:$proposalId');
    _decided(proposalId, 'rejected');
  }

  @override
  Future<void> decideNote({
    required String organizationId,
    required String planId,
    required String versionId,
    required String proposalId,
    required String decision,
  }) async {
    calls.add('decide:$proposalId:$decision');
    _decided(proposalId, 'decided');
  }

  @override
  Future<void> resolveIssue({
    required String organizationId,
    required String planId,
    required String versionId,
    required String issueId,
    required String resolution,
    required String note,
    List<PlanCitation> citations = const [],
  }) async => calls.add('resolve:$issueId:$resolution:$note');

  @override
  Future<void> reviewItem({
    required String organizationId,
    required String planId,
    required String versionId,
    required String itemId,
    required bool verified,
    String? note,
  }) async => calls.add('review:$itemId:$verified:$note');

  /// Organization ids the queue loads were scoped to, in call order.
  final List<String> queueOrganizations = [];

  @override
  Future<List<PlanVersionSummary>> reviewQueue(String organizationId) async {
    calls.add('reviewQueue');
    queueOrganizations.add(organizationId);
    return queue;
  }

  @override
  Future<List<PlanVersionSummary>> publicationQueue(
    String organizationId,
  ) async {
    calls.add('publicationQueue');
    queueOrganizations.add(organizationId);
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
  Future<void> completeReview(String org, String plan, String version) async =>
      calls.add('completeReview');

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

Future<FakeFirebaseFirestore> _seed({
  required String versionStatus,
  bool amendment = false,
}) async {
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
    'kind': amendment ? 'amendment' : 'original',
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

Widget _wrap(AppRole role, Widget child, {_Session? session}) =>
    ChangeNotifierProvider<SessionController>(
      create: (_) => session ?? _Session(role),
      child: MaterialApp(
        locale: TestLocale.locale,
        supportedLocales: TestLocale.supported,
        localizationsDelegates: TestLocale.delegates,
        builder: TestLocale.builder,
        home: Scaffold(body: child),
      ),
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

    testWidgets('an Admin with two organizations picks one via the '
        'selector and the queue is scoped to the pick (Demo)', (tester) async {
      final db = await _seed(versionStatus: 'draft');
      await db.doc('organizations/demo').set({
        'name': 'Demo',
        'code': 'DEMO',
        'status': 'active',
      });
      final service = _FakeService();
      tester.view.physicalSize = const Size(900, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        _wrap(
          AppRole.admin,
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

      // Two organizations exist: no silent auto-resolution, no
      // "not set up" dead end — the Admin chooses explicitly.
      expect(find.text('Demo'), findsOneWidget);
      expect(find.textContaining('has been set up yet'), findsNothing);
      expect(service.queueOrganizations, isEmpty);

      await tester.tap(find.text('Demo'));
      await tester.pumpAndSettle();

      expect(service.queueOrganizations, ['demo']);
      expect(tester.takeException(), isNull);
    });

    testWidgets('an Admin selecting JV ALMA CIS scopes the queue to it', (
      tester,
    ) async {
      final db = await _seed(versionStatus: 'draft');
      await db.doc('organizations/demo').set({
        'name': 'Demo',
        'code': 'DEMO',
        'status': 'active',
      });
      final service = _FakeService();
      tester.view.physicalSize = const Size(900, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        _wrap(
          AppRole.admin,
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
      await tester.tap(find.text('JV').last);
      await tester.pumpAndSettle();

      expect(service.queueOrganizations, [_org]);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a member is scoped to their membership organization '
        'with no selector', (tester) async {
      final db = await _seed(versionStatus: 'draft');
      await db.doc('organizations/demo').set({
        'name': 'Demo',
        'code': 'DEMO',
        'status': 'active',
      });
      final service = _FakeService();
      tester.view.physicalSize = const Size(900, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        _wrap(
          AppRole.siteManager,
          SafetyPlansScreen(
            service: service,
            repository: SafetyPlanRepository(
              organizationId: 'demo',
              firestoreService: FirestoreService(firestore: db),
            ),
            organizationRepository: OrganizationRepository(
              firestoreService: FirestoreService(firestore: db),
            ),
            projectRepository: ProjectRepository(
              firestoreService: FirestoreService(firestore: db),
              organizationId: 'demo',
            ),
          ),
          session: _Session(AppRole.siteManager, organizationId: 'demo'),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Demo'), findsNothing);
      expect(service.queueOrganizations, ['demo']);
      expect(tester.takeException(), isNull);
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
      expect(find.text('Upload Safety Documents'), findsOneWidget);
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
      expect(find.text('Upload Safety Documents'), findsNothing);
    });

    testWidgets('a Site Manager sees published baselines only — no queue, '
        'no drafts, no creation', (tester) async {
      final db = await _seed(versionStatus: 'published');
      final service = _FakeService(
        queue: [_summary(status: 'reviewed', reviewBlockers: [])],
      );
      await pump(tester, AppRole.siteManager, db, service);
      expect(find.text('Ready to publish'), findsOneWidget);
      expect(find.textContaining('Reviewed'), findsOneWidget);
      expect(find.text('Published plans by contract'), findsOneWidget);
      await tester.tap(
        find.byKey(const ValueKey('project-plan-folder-project-1')),
      );
      await tester.pumpAndSettle();
      expect(find.text('SYNTHETIC plan'), findsOneWidget);
      expect(find.text('SYNTHETIC unpublished plan'), findsNothing);
      expect(find.text('Upload Safety Documents'), findsNothing);
      expect(service.calls, contains('publicationQueue'));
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
          safetyPlan: IntakeFile(
            name: 'plan.pdf',
            bytes: Uint8List(4),
            contentType: 'application/pdf',
          ),
          aha: IntakeFile(
            name: 'aha.pdf',
            bytes: Uint8List(4),
            contentType: 'application/pdf',
          ),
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
          safetyPlan: IntakeFile(
            name: 'plan.pdf',
            bytes: Uint8List(4),
            contentType: 'application/pdf',
          ),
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

    testWidgets('the Gantt picker accepts an Excel workbook as .xlsx', (
      tester,
    ) async {
      final picks = [
        FilePickerResult([
          PlatformFile(name: 'Safety_Plan.pdf', size: 4, bytes: Uint8List(4)),
        ]),
        FilePickerResult([
          PlatformFile(
            name: '03_Demo_Gantt_Programme_Roof_Replacement.xlsx',
            size: 8,
            bytes: Uint8List(8),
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
      await tester.tap(find.byKey(const ValueKey('pick-safety-plan')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('pick-gantt')));
      await tester.pumpAndSettle();
      expect(find.textContaining('.xlsx workbooks'), findsOne);
      await tester.tap(find.byKey(const ValueKey('start-intake')));
      await tester.pumpAndSettle();
      expect(
        chosen?.gantt?.name,
        '03_Demo_Gantt_Programme_Roof_Replacement.xlsx',
      );
      expect(
        chosen?.gantt?.contentType,
        'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
      );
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

    testWidgets('a draft offers Admin upload and one handoff — not '
        'verification', (tester) async {
      final db = await _seed(versionStatus: 'draft');
      final service = _FakeService();
      await pump(tester, AppRole.admin, db, service);
      for (final label in [
        'Add AHA document',
        'Add missing safety information',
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

    testWidgets('in review, the Safety Officer gets three steps and no raw '
        'server lines', (tester) async {
      final db = await _seed(versionStatus: 'inReview');
      await pump(tester, AppRole.safetyOfficer, db, _FakeService());
      expect(find.byKey(const ValueKey('officer-guide')), findsOneWidget);
      expect(find.text('Verified: 0 of 1'), findsOneWidget);
      for (final label in ['Return to the Admin', 'Raise an issue']) {
        expect(find.text(label), findsOneWidget, reason: label);
      }
      expect(find.text('Upload document'), findsNothing);
      expect(find.text('Correct'), findsNothing);
      expect(find.text('Item i-2 is unverified.'), findsNothing);
      // Nothing can be sent while an item is unchecked.
      expect(
        tester
            .widget<FilledButton>(find.byKey(const ValueKey('guide-send')))
            .onPressed,
        isNull,
      );
      // The full list is one tap away.
      await tester.tap(find.byKey(const ValueKey('every-item')));
      await tester.pumpAndSettle();
      expect(find.text('Verify'), findsOneWidget);
      expect(find.text('Dispute'), findsOneWidget);
    });

    testWidgets('everything verified: one button sends it to the Site '
        'Manager', (tester) async {
      final db = await _seed(versionStatus: 'inReview');
      await db.doc('$_planVersion/items/i-1').update({
        'verificationStatus': 'verified',
      });
      final service = _FakeService(
        summary: _summary(reviewBlockers: const []),
      );
      await pump(tester, AppRole.safetyOfficer, db, service);
      await tester.tap(find.text('Confirm and send to the Site Manager'));
      await tester.pumpAndSettle();
      expect(service.calls, contains('completeReview'));
    });

    testWidgets('after sending, the Safety Officer sees where it went', (
      tester,
    ) async {
      final db = await _seed(versionStatus: 'reviewed');
      await pump(
        tester,
        AppRole.safetyOfficer,
        db,
        _FakeService(summary: _summary(status: 'reviewed')),
      );
      expect(find.text('Sent to the Site Manager'), findsOneWidget);
      expect(find.byKey(const ValueKey('guide-send')), findsNothing);
    });

    testWidgets('a blocker the server reports stops sending and is named', (
      tester,
    ) async {
      final db = await _seed(versionStatus: 'inReview');
      await db.doc('$_planVersion/items/i-1').update({
        'verificationStatus': 'verified',
      });
      final service = _FakeService(
        summary: _summary(
          reviewBlockers: const ['No source document has been uploaded.'],
        ),
      );
      await pump(tester, AppRole.safetyOfficer, db, service);
      expect(
        find.text('No source document has been uploaded.'),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const ValueKey('guide-send')));
      await tester.pumpAndSettle();
      expect(service.calls, isNot(contains('completeReview')));
    });

    testWidgets('checking one by one: correct, or say what is wrong', (
      tester,
    ) async {
      final db = await _seed(versionStatus: 'inReview');
      await db.doc('$_planVersion/items/i-2').set({
        'type': 'workPackage',
        'parentItemId': 'i-1',
        'fields': {'name': 'SYNTHETIC roofing'},
        'sourceText': 'SYNTHETIC roofing text',
        'citations': [
          {'documentRevisionId': 'r-1', 'page': 4},
        ],
        'status': 'active',
        'verificationStatus': 'unverified',
      });
      final service = _FakeService();
      await pump(tester, AppRole.safetyOfficer, db, service);
      await tester.tap(find.byKey(const ValueKey('guide-check')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('checking-i-1')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('check-correct')));
      await tester.pumpAndSettle();
      expect(find.text('Under: SYNTHETIC site'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('check-wrong')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'SYNTHETIC wrong trade');
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.bySubtype<ButtonStyleButton>(),
        ).last,
      );
      await tester.pumpAndSettle();
      expect(service.calls, containsAllInOrder([
        'review:i-1:true:null',
        'review:i-2:false:SYNTHETIC wrong trade',
      ]));
      await tester.tap(find.byKey(const ValueKey('one-at-a-time-done')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('officer-guide')), findsOneWidget);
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
      await tester.tap(find.byKey(const ValueKey('verify-all-items')));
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
      expect(service.calls, isNot(contains('startReview')));
    });

    testWidgets('advisory notes are at the top; each gets a written decision '
        'before Verify all', (tester) async {
      final db = await _seed(versionStatus: 'inReview');
      // A finding a person raised, about work it names.
      await db.doc('$_planVersion/issues/q-1').set({
        'type': 'gap',
        'description': 'SYNTHETIC no rescue plan',
        'status': 'open',
        'origin': 'manual',
        'itemIds': ['i-1'],
      });
      final service = _FakeService()
        ..proposals = [
          {
            'proposalId': 'p-note',
            'runId': 'run-1',
            'kind': 'finding',
            'category': 'sourceInconsistency',
            'description': 'SYNTHETIC two wardens or four?',
            'sourceText': 'SYNTHETIC quote',
            'citation': {
              'documentRevisionId': 'r-1',
              'documentTitle': 'SYNTHETIC doc',
              'page': 8,
            },
            'status': 'proposed',
          },
        ];
      await pump(tester, AppRole.safetyOfficer, db, service);
      FilledButton verifyAll() => tester.widget<FilledButton>(
        find.byKey(const ValueKey('verify-all-items')),
      );
      expect(
        tester.getTopLeft(find.byKey(const ValueKey('guide-notes'))).dy,
        lessThan(
          tester.getTopLeft(find.byKey(const ValueKey('verify-all-items'))).dy,
        ),
      );
      expect(
        find.text('Advisory notes: decide these first (2)'),
        findsOneWidget,
      );
      expect(find.textContaining('two wardens or four'), findsOneWidget);
      expect(verifyAll().onPressed, isNull);

      await tester.tap(find.byKey(const ValueKey('guide-decide-notes')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('deciding-p-note')), findsOneWidget);
      // One blank box: nothing to classify, no source to choose.
      expect(find.byType(TextField), findsOneWidget);
      expect(find.textContaining('Clarified'), findsNothing);
      FilledButton save() => tester.widget<FilledButton>(
        find.byKey(const ValueKey('decision-save')),
      );
      expect(save().onPressed, isNull);
      await tester.enterText(find.byType(TextField), 'Four wardens.');
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('decision-save')));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('deciding-q-1')), findsOneWidget);
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        isEmpty,
      );
      await tester.enterText(find.byType(TextField), 'Use the AHA plan.');
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('decision-save')));
      await tester.pumpAndSettle();
      expect(service.calls, containsAllInOrder([
        'decide:p-note:Four wardens.',
        'resolve:q-1:decided:Use the AHA plan.',
      ]));
      await db.doc('$_planVersion/issues/q-1').update({'status': 'resolved'});
      await tester.tap(find.byKey(const ValueKey('one-at-a-time-done')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('guide-notes')), findsNothing);
      expect(verifyAll().onPressed, isNotNull);
    });

    testWidgets('a gap can keep its work stopped until the plan is corrected',
        (tester) async {
      final db = await _seed(versionStatus: 'inReview');
      await db.doc('$_planVersion/issues/q-1').set({
        'type': 'gap',
        'description': 'SYNTHETIC no rescue plan',
        'status': 'open',
        'itemIds': ['i-1'],
      });
      final service = _FakeService()..proposals = [];
      await pump(tester, AppRole.safetyOfficer, db, service);
      await tester.tap(find.byKey(const ValueKey('guide-decide-notes')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Wait for it.');
      await tester.tap(
        find.text('Keep this work stopped until the plan is corrected'),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('decision-save')));
      await tester.pumpAndSettle();
      expect(
        service.calls,
        contains('resolve:q-1:deferredToAmendment:Wait for it.'),
      );
    });

    testWidgets('a draft the Admin has not submitted: verifying opens the '
        'review by itself', (tester) async {
      final db = await _seed(versionStatus: 'draft');
      final service = _FakeService();
      await pump(tester, AppRole.safetyOfficer, db, service);
      await tester.tap(find.byKey(const ValueKey('verify-all-items')));
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('I checked every item'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('confirm-verify-all')));
      await tester.pumpAndSettle();
      expect(
        service.calls,
        containsAllInOrder(['startReview', 'verifyAll']),
      );
    });

    testWidgets('a plan returned to the Admin says so', (tester) async {
      final db = await _seed(versionStatus: 'draft');
      await db.doc(_planVersion).update({'returnedReason': 'SYNTHETIC fix'});
      await pump(tester, AppRole.safetyOfficer, db, _FakeService());
      expect(find.byKey(const ValueKey('guide-with-admin')), findsOneWidget);
      expect(find.byKey(const ValueKey('officer-guide')), findsNothing);
    });

    testWidgets('the Safety Officer adds the ready items, then places the '
        'ones that need a parent', (tester) async {
      final db = await _seed(versionStatus: 'inReview');
      for (final (id, type, name, page) in [
        ('i-wp', 'workPackage', 'SYNTHETIC package', 2),
        ('i-near', 'activity', 'SYNTHETIC near activity', 9),
        ('i-far', 'activity', 'SYNTHETIC far activity', 30),
      ]) {
        await db.doc('$_planVersion/items/$id').set({
          'type': type,
          'parentItemId': type == 'workPackage' ? 'i-1' : 'i-wp',
          'fields': {'name': name},
          'sourceText': name,
          'citations': [
            {'documentRevisionId': 'r-1', 'page': page},
          ],
          'status': 'active',
          'verificationStatus': 'unverified',
        });
      }
      final service = _FakeService()
        ..proposals = [
          _aiProposal('p-wp', 'workPackage', {'name': 'SYNTHETIC ready'}),
          _aiProposal('p-aha', 'aha', {
            'title': 'SYNTHETIC lost AHA',
          }, unresolved: true),
          _aiProposal('p-hazard', 'hazard', {
            'description': 'SYNTHETIC follows its AHA',
          }, parent: 'p-aha'),
        ];
      await pump(tester, AppRole.safetyOfficer, db, service);
      await tester.tap(find.text('Add the ready items (1)'));
      await tester.pumpAndSettle();
      expect(service.calls, contains('adoptAll'));

      // Only the AHA needs a choice; its hazard follows it.
      await tester.tap(find.text('Choose where they belong (1)'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('placing-p-aha')), findsOneWidget);
      final near = find.text('SYNTHETIC near activity');
      expect(
        tester.getTopLeft(near).dy,
        lessThan(tester.getTopLeft(find.text('SYNTHETIC far activity')).dy),
      );
      FilledButton save() => tester.widget<FilledButton>(
        find.byKey(const ValueKey('place-save')),
      );
      expect(save().onPressed, isNull);
      await tester.tap(near);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('place-save')));
      await tester.pumpAndSettle();
      expect(service.calls, contains('adopt:p-aha:i-near'));
      await tester.tap(find.byKey(const ValueKey('one-at-a-time-done')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('officer-guide')), findsOneWidget);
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
      expect(
        find.byKey(const ValueKey('admin-awaiting-review-completion')),
        findsOneWidget,
      );
      expect(find.text('Upload document'), findsNothing);
      expect(find.text('Transcribe an item'), findsNothing);
      expect(find.text('Correct'), findsNothing);
      expect(find.text('Verify'), findsNothing);
    });

    testWidgets(
      'a reviewed version gives the Site Manager one publication action',
      (tester) async {
        final db = await _seed(versionStatus: 'reviewed');
        await pump(
          tester,
          AppRole.siteManager,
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
        expect(find.text('Publish to Site'), findsOneWidget);
        await tester.drag(
          find.byKey(const PageStorageKey<String>('plan-version-plan-1-v-1')),
          const Offset(0, -600),
        );
        await tester.pumpAndSettle();
        expect(find.text('Reopen for changes'), findsNothing);
        expect(find.text('External approval not recorded'), findsNothing);
      },
    );

    testWidgets('a reviewed amendment offers Site Manager publication', (
      tester,
    ) async {
      final db = await _seed(versionStatus: 'reviewed', amendment: true);
      await pump(
        tester,
        AppRole.siteManager,
        db,
        _FakeService(
          summary: _summary(
            status: 'reviewed',
            reviewBlockers: const [],
            publishBlockers: const [],
          ),
        ),
      );
      expect(find.text('Publish to Site'), findsOneWidget);
      expect(
        find.textContaining('as the site\'s new baseline'),
        findsOneWidget,
      );
    });

    testWidgets('a Site Manager reads the published baseline without edit '
        'or publish actions', (tester) async {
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

  group('Kiswahili (Phase 3c)', () {
    Future<void> pumpVersion(
      WidgetTester tester,
      AppRole role,
      FakeFirebaseFirestore db, {
      _FakeService? service,
    }) async {
      TestLocale.use(const Locale('sw'), scale: 1.3);
      TestLocale.narrowPhone(tester, height: 4000);
      await tester.pumpWidget(
        _wrap(
          role,
          SafetyPlanVersionScreen(
            organizationId: _org,
            planId: 'plan-1',
            versionId: 'v-1',
            service: service ?? _FakeService(),
            repository: SafetyPlanRepository(
              organizationId: _org,
              firestoreService: FirestoreService(firestore: db),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    Future<void> pumpLanding(
      WidgetTester tester,
      AppRole role,
      FakeFirebaseFirestore db,
      _FakeService service,
    ) async {
      TestLocale.use(const Locale('sw'), scale: 1.3);
      TestLocale.narrowPhone(tester);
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

    testWidgets('the Admin landing page is translated at 320px, large text', (
      tester,
    ) async {
      final db = await _seed(versionStatus: 'draft');
      final service = _FakeService(queue: [_summary(status: 'draft')]);
      await pumpLanding(tester, AppRole.admin, db, service);
      final sw = TestLocale.sw;
      expect(find.text(sw.spUploadDocs), findsOneWidget);
      expect(find.text('Upload Safety Documents'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Foremen are told, in Kiswahili, that plans are not theirs', (
      tester,
    ) async {
      final db = await _seed(versionStatus: 'published');
      await pumpLanding(tester, AppRole.foreman, db, _FakeService());
      expect(find.text(TestLocale.sw.spNotRole), findsOneWidget);
      expect(find.text('SYNTHETIC plan'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a draft: the Admin actions are translated; stored content '
        'stays as written', (tester) async {
      final db = await _seed(versionStatus: 'draft');
      await pumpVersion(tester, AppRole.admin, db);
      final sw = TestLocale.sw;
      for (final label in [
        sw.pvAddMissing,
        sw.pvSubmit,
        sw.pvCorrect,
        sw.pvTranscribed,
        sw.pvSourceDocuments,
        sw.pvMistakenTitle,
      ]) {
        expect(
          find.text(label, skipOffstage: false),
          findsWidgets,
          reason: label,
        );
      }
      expect(find.text(sw.pvVerify), findsNothing);
      expect(find.text('Add missing safety information'), findsNothing);
      // Stored values are never translated.
      expect(
        find.text('SYNTHETIC verbatim text', skipOffstage: false),
        findsOneWidget,
      );
      expect(
        find.text('Jina: SYNTHETIC site', skipOffstage: false),
        findsOneWidget,
      );
      expect(
        find.textContaining('synthetic.pdf', skipOffstage: false),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('the Raise an issue dialog is translated', (tester) async {
      final db = await _seed(versionStatus: 'draft');
      await pumpVersion(tester, AppRole.admin, db);
      final sw = TestLocale.sw;
      await tester.ensureVisible(find.text(sw.pdRaiseTitle).first);
      await tester.tap(find.text(sw.pdRaiseTitle).first);
      await tester.pumpAndSettle();
      expect(find.text(sw.pdIssueGap), findsOneWidget);
      expect(find.text(sw.pdAffectedItems), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text('${sw.planItemTypeSite}: SYNTHETIC site'),
        ),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
      await tester.tap(find.text(sw.commonCancel));
      await tester.pumpAndSettle();
    });

    testWidgets('in review, the Safety Officer verifies in Kiswahili', (
      tester,
    ) async {
      final db = await _seed(versionStatus: 'inReview');
      await pumpVersion(tester, AppRole.safetyOfficer, db);
      final sw = TestLocale.sw;
      await tester.ensureVisible(find.byKey(const ValueKey('every-item')));
      await tester.tap(find.byKey(const ValueKey('every-item')));
      await tester.pumpAndSettle();
      for (final label in [
        sw.ogTitle,
        sw.ogSend,
        sw.pvVerify,
        sw.pvDispute,
        sw.pvReturnToAdmin,
      ]) {
        expect(find.text(label), findsWidgets, reason: label);
      }
      expect(find.text(sw.pvSubmit), findsNothing);
      expect(find.text(sw.pvCorrect), findsNothing);
      expect(find.text(sw.planItemStatusUnverified), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('placing and checking items fit a small phone in Kiswahili', (
      tester,
    ) async {
      final sw = TestLocale.sw;
      final db = await _seed(versionStatus: 'inReview');
      final service = _FakeService()
        ..proposals = [
          _aiProposal('p-aha', 'aha', {'title': 'SYNTHETIC lost AHA'},
              unresolved: true),
          _aiProposal('p-hazard', 'hazard', {
            'description': 'SYNTHETIC follows its AHA',
          }, parent: 'p-aha'),
        ];
      await pumpVersion(tester, AppRole.safetyOfficer, db, service: service);
      expect(tester.takeException(), isNull);
      await tester.tap(find.text(sw.ogPlace(1)));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.tap(find.text(sw.ogLeaveOutWith(1)));
      await tester.pumpAndSettle();
      expect(
        service.calls,
        containsAllInOrder(['reject:p-hazard', 'reject:p-aha']),
      );
      expect(find.text(sw.ogFinished), findsOneWidget);
      await tester.tap(find.text(sw.commonDone));
      await tester.pumpAndSettle();
      await tester.tap(find.text(sw.ogCheckOne));
      await tester.pumpAndSettle();
      expect(find.text(sw.ogCorrect), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a Site Manager reads the published baseline in Kiswahili '
        'without edit actions', (tester) async {
      final db = await _seed(versionStatus: 'published');
      await pumpVersion(tester, AppRole.siteManager, db);
      final sw = TestLocale.sw;
      expect(find.text(sw.planStatusPublished), findsWidgets);
      expect(find.text(sw.pvCorrect), findsNothing);
      expect(find.text(sw.pvVerify), findsNothing);
      expect(find.text(sw.pvAddMissing), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });
}
