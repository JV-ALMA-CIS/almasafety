import 'package:cloud_firestore/cloud_firestore.dart';

import '../../../core/services/firestore_service.dart';
import '../domain/safety_plan_models.dart';

/// Read-only streams over `organizations/{org}/safety_plans/**`, exactly as
/// `firestore.rules` allows them: an Admin or Safety Officer reads every
/// version; a Site Manager only published or superseded ones — so their
/// version query MUST be filtered to those statuses ([publishedOnly]).
/// Nothing here writes.
class SafetyPlanRepository {
  SafetyPlanRepository({
    required this.organizationId,
    FirestoreService? firestoreService,
  }) : _firestoreService = firestoreService ?? FirestoreService();

  final String organizationId;
  final FirestoreService _firestoreService;

  FirebaseFirestore get _db => _firestoreService.require;

  CollectionReference<Map<String, dynamic>> get _plans =>
      _db.collection('organizations/$organizationId/safety_plans');

  Stream<List<SafetyPlan>> watchPlans() => _plans.snapshots().map(
    (s) =>
        s.docs.map(SafetyPlan.fromSnapshot).toList()
          ..sort((a, b) => a.title.compareTo(b.title)),
  );

  Stream<SafetyPlan?> watchPlan(String planId) => _plans
      .doc(planId)
      .snapshots()
      .map((d) => d.exists ? SafetyPlan.fromSnapshot(d) : null);

  Stream<List<PlanVersion>> watchVersions(
    String planId, {
    bool publishedOnly = false,
  }) {
    Query<Map<String, dynamic>> query = _plans
        .doc(planId)
        .collection('versions');
    if (publishedOnly) {
      query = query.where(
        'status',
        whereIn: ['reviewed', 'published', 'superseded'],
      );
    }
    return query.snapshots().map(
      (s) =>
          s.docs.map(PlanVersion.fromSnapshot).toList()
            ..sort((a, b) => b.versionNumber.compareTo(a.versionNumber)),
    );
  }

  Stream<PlanVersion?> watchVersion(String planId, String versionId) => _plans
      .doc(planId)
      .collection('versions')
      .doc(versionId)
      .snapshots()
      .map((d) => d.exists ? PlanVersion.fromSnapshot(d) : null);

  Stream<List<PlanItem>> watchItems(String planId, String versionId) => _plans
      .doc(planId)
      .collection('versions')
      .doc(versionId)
      .collection('items')
      .snapshots()
      .map((s) => s.docs.map(PlanItem.fromSnapshot).toList());

  Stream<List<PlanIssue>> watchIssues(String planId, String versionId) => _plans
      .doc(planId)
      .collection('versions')
      .doc(versionId)
      .collection('issues')
      .snapshots()
      .map((s) => s.docs.map(PlanIssue.fromSnapshot).toList());

  /// Every stored revision of every document of [planId]. A one-time
  /// read: revisions only change on upload, after which the screen reloads.
  Future<List<PlanDocumentRevision>> loadRevisions(String planId) async {
    final documents = await _plans.doc(planId).collection('documents').get();
    final out = <PlanDocumentRevision>[];
    for (final doc in documents.docs) {
      final revisions = await doc.reference.collection('revisions').get();
      for (final r in revisions.docs) {
        out.add(
          PlanDocumentRevision(
            documentId: doc.id,
            revisionId: r.id,
            title: doc.data()['title'] as String? ?? 'Document',
            fileName: r.data()['fileName'] as String? ?? '',
            revisionNumber: (r.data()['revisionNumber'] as num?)?.toInt() ?? 1,
            sizeBytes: (r.data()['sizeBytes'] as num?)?.toInt() ?? 0,
            contentType: r.data()['contentType'] as String? ?? '',
            role: doc.data()['role'] as String? ?? 'other',
            uploadedAt: (r.data()['uploadedAt'] as Timestamp?)?.toDate(),
            uploadedByName: r.data()['uploadedByName'] as String?,
            planVersionId: r.data()['planVersionId'] as String?,
          ),
        );
      }
    }
    out.sort((a, b) => a.label.compareTo(b.label));
    return out;
  }
}
