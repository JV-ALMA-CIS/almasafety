import 'package:cloud_firestore/cloud_firestore.dart';

/// R2 Safety Plan read models. Every rule lives on the server
/// (`functions/src/safety_plan_callable.ts`); these only parse what the
/// server stored or returned, for display.

String? _string(Object? value) => value is String ? value : null;
List<String> _strings(Object? value) =>
    (value as List?)?.whereType<String>().toList() ?? const [];
DateTime? _date(Object? value) => value is Timestamp ? value.toDate() : null;

/// The status of one plan version.
enum PlanVersionStatus {
  draft('Draft'),
  inReview('With the Safety Officer'),
  reviewed('Reviewed — ready to publish'),
  published('Published baseline'),
  superseded('Superseded'),
  withdrawn('Withdrawn');

  const PlanVersionStatus(this.label);
  final String label;

  static PlanVersionStatus fromId(Object? id) => PlanVersionStatus.values
      .firstWhere((s) => s.name == id, orElse: () => PlanVersionStatus.draft);
}

/// `organizations/{org}/safety_plans/{planId}`.
class SafetyPlan {
  const SafetyPlan({
    required this.id,
    required this.title,
    required this.projectId,
    this.siteId,
    this.currentVersionId,
    this.currentVersionNumber,
    this.openVersionId,
  });

  final String id;
  final String title;
  final String projectId;
  final String? siteId;
  final String? currentVersionId;
  final int? currentVersionNumber;
  final String? openVersionId;

  bool get hasPublishedBaseline => currentVersionId != null;

  static SafetyPlan fromSnapshot(DocumentSnapshot<Map<String, dynamic>> doc) {
    final data = doc.data() ?? const {};
    return SafetyPlan(
      id: doc.id,
      title: _string(data['title']) ?? 'Safety Plan',
      projectId: _string(data['projectId']) ?? '',
      siteId: _string(data['siteId']),
      currentVersionId: _string(data['currentVersionId']),
      currentVersionNumber: (data['currentVersionNumber'] as num?)?.toInt(),
      openVersionId: _string(data['openVersionId']),
    );
  }
}

/// `safety_plans/{planId}/versions/{versionId}`.
class PlanVersion {
  const PlanVersion({
    required this.id,
    required this.versionNumber,
    required this.isAmendment,
    required this.status,
    required this.documentRevisionIds,
    this.returnedReason,
    this.outstandingGapCount = 0,
    this.createdAt,
  });

  final String id;
  final int versionNumber;
  final bool isAmendment;
  final PlanVersionStatus status;
  final List<String> documentRevisionIds;
  final String? returnedReason;
  final int outstandingGapCount;
  final DateTime? createdAt;

  String get label =>
      'Version $versionNumber · ${isAmendment ? 'Amendment' : 'Original'}';

  static PlanVersion fromSnapshot(DocumentSnapshot<Map<String, dynamic>> doc) {
    final data = doc.data() ?? const {};
    return PlanVersion(
      id: doc.id,
      versionNumber: (data['versionNumber'] as num?)?.toInt() ?? 0,
      isAmendment: data['kind'] == 'amendment',
      status: PlanVersionStatus.fromId(data['status']),
      documentRevisionIds: _strings(data['documentRevisionIds']),
      returnedReason: _string(data['returnedReason']),
      outstandingGapCount: (data['outstandingGaps'] as List?)?.length ?? 0,
      createdAt: _date(data['createdAt']),
    );
  }
}

/// The transcribed item types, in hierarchy order, with the fields the
/// server accepts for each (for laying out the form only — the server
/// validates).
enum PlanItemType {
  site('Site', null, [
    'name',
    'code',
    'location',
    'description',
    'projectName',
    'projectCode',
    'client',
    'scopeOfWork',
  ]),
  emergencyInfo('Emergency information', 'site', [
    'clinicName',
    'clinicAddress',
    'clinicPhones',
    'ambulancePhone',
    'otherNumbers',
    'assemblyPoint',
    'firstAidKitLocation',
    'firstAiders',
    'notes',
  ]),
  workPackage('Work package', 'site', [
    'name',
    'trade',
    'workTypes',
    'description',
  ]),
  activity('Activity', 'workPackage', [
    'name',
    'description',
    'sequence',
    'dependencies',
    'equipment',
    'workTypes',
  ]),
  aha('AHA', 'activity', ['title', 'description']),
  hazard('Hazard', 'aha', ['description', 'riskRating']),
  control('Control', 'hazard', ['description', 'controlType']);

  const PlanItemType(this.label, this.parentTypeId, this.fieldNames);
  final String label;
  final String? parentTypeId;
  final List<String> fieldNames;

  List<String> get parentTypeIds => switch (this) {
    PlanItemType.aha => const ['activity', 'site'],
    _ => parentTypeId == null ? const [] : [parentTypeId!],
  };

  PlanItemType? get parentType => parentTypeId == null
      ? null
      : PlanItemType.values.firstWhere((t) => t.name == parentTypeId);

  static PlanItemType fromId(Object? id) => PlanItemType.values.firstWhere(
    (t) => t.name == id,
    orElse: () => PlanItemType.site,
  );
}

/// One page citation into a document revision.
class PlanCitation {
  const PlanCitation({
    required this.documentRevisionId,
    required this.page,
    this.section,
  });

  final String documentRevisionId;
  final int page;
  final String? section;

  Map<String, Object?> toJson() => {
    'documentRevisionId': documentRevisionId,
    'page': page,
    if (section != null && section!.trim().isNotEmpty) 'section': section,
  };

  static List<PlanCitation> listFrom(Object? raw) => [
    for (final c in (raw as List?) ?? const [])
      if (c is Map && c['documentRevisionId'] is String)
        PlanCitation(
          documentRevisionId: c['documentRevisionId'] as String,
          page: (c['page'] as num?)?.toInt() ?? 1,
          section: c['section'] as String?,
        ),
  ];
}

/// `versions/{versionId}/items/{itemId}` — a transcription of the source.
class PlanItem {
  const PlanItem({
    required this.id,
    required this.type,
    required this.fields,
    required this.sourceText,
    required this.citations,
    required this.isActive,
    required this.verificationStatus,
    this.parentItemId,
    this.disputeNote,
    this.citationOutdated = false,
    this.reverificationReason,
    this.correctionCount = 0,
    this.fromAiProposal = false,
  });

  final String id;
  final PlanItemType type;
  final String? parentItemId;
  final Map<String, String> fields;
  final String sourceText;
  final List<PlanCitation> citations;
  final bool isActive;
  final String verificationStatus;
  final String? disputeNote;
  final bool citationOutdated;
  final String? reverificationReason;
  final int correctionCount;

  /// Adopted by the Admin from a Gemini proposal (provenance only — it is
  /// verified like any other item).
  final bool fromAiProposal;

  String get title =>
      fields['name'] ??
      fields['title'] ??
      fields['description'] ??
      fields['clinicName'] ??
      type.label;

  static PlanItem fromSnapshot(DocumentSnapshot<Map<String, dynamic>> doc) {
    final data = doc.data() ?? const {};
    final rawFields = (data['fields'] as Map?) ?? const {};
    return PlanItem(
      id: doc.id,
      type: PlanItemType.fromId(data['type']),
      parentItemId: _string(data['parentItemId']),
      fields: {
        for (final e in rawFields.entries)
          if (e.key is String && e.value is String)
            e.key as String: e.value as String,
      },
      sourceText: _string(data['sourceText']) ?? '',
      citations: PlanCitation.listFrom(data['citations']),
      isActive: data['status'] != 'withdrawn',
      verificationStatus: _string(data['verificationStatus']) ?? 'unverified',
      disputeNote: _string(data['disputeNote']),
      citationOutdated: data['citationOutdated'] == true,
      reverificationReason: _string(data['reverificationReason']),
      correctionCount: (data['correctionCount'] as num?)?.toInt() ?? 0,
      fromAiProposal:
          data['origin'] is Map &&
          (data['origin'] as Map)['kind'] == 'aiProposal',
    );
  }
}

/// `versions/{versionId}/issues/{issueId}`.
class PlanIssue {
  const PlanIssue({
    required this.id,
    required this.type,
    required this.description,
    required this.isOpen,
    required this.fromAi,
    required this.itemIds,
    this.resolution,
    this.resolutionNote,
  });

  final String id;
  final String type;
  final String description;
  final bool isOpen;
  final bool fromAi;
  final List<String> itemIds;
  final String? resolution;
  final String? resolutionNote;

  static PlanIssue fromSnapshot(DocumentSnapshot<Map<String, dynamic>> doc) {
    final data = doc.data() ?? const {};
    return PlanIssue(
      id: doc.id,
      type: _string(data['type']) ?? 'gap',
      description: _string(data['description']) ?? '',
      isOpen: data['status'] != 'resolved',
      fromAi: data['origin'] == 'ai',
      itemIds: _strings(data['itemIds']),
      resolution: _string(data['resolution']),
      resolutionNote: _string(data['resolutionNote']),
    );
  }
}

/// One stored source-document revision.
class PlanDocumentRevision {
  const PlanDocumentRevision({
    required this.documentId,
    required this.revisionId,
    required this.title,
    required this.fileName,
    required this.revisionNumber,
    required this.sizeBytes,
    required this.contentType,
    this.role = 'other',
    this.uploadedAt,
    this.uploadedByName,
    this.planVersionId,
  });

  final String documentId;
  final String revisionId;
  final String title;
  final String fileName;
  final int revisionNumber;
  final int sizeBytes;
  final String contentType;

  /// The document's role: `safetyPlan`, `aha`, `approvalEvidence`,
  /// `appendix`, `drawing` or `other`.
  final String role;
  final DateTime? uploadedAt;
  final String? uploadedByName;

  /// The plan version it was uploaded into.
  final String? planVersionId;

  String get label => '$title · rev $revisionNumber · $fileName';

  /// The heading this document is listed under.
  String get roleLabel => documentRoleLabel(role);
}

/// The section a document of [role] is listed under.
String documentRoleLabel(String role) => switch (role) {
  'safetyPlan' => 'Safety Plan',
  'aha' => 'Activity Hazard Analysis (AHA)',
  'gantt' => 'Project Gantt programme',
  'approvalEvidence' => 'Approval evidence',
  'appendix' => 'Appendices',
  'drawing' => 'Drawings',
  _ => 'Other documents',
};

/// The order those sections appear in.
const documentRoleOrder = [
  'safetyPlan',
  'aha',
  'gantt',
  'approvalEvidence',
  'appendix',
  'drawing',
  'other',
];

/// The project a plan created from its documents would establish
/// (`getPlanProjectIdentity`).
class PlanProjectIdentity {
  const PlanProjectIdentity({
    required this.needsDecision,
    this.name,
    this.code,
    this.client,
    this.duplicates = const [],
  });

  final bool needsDecision;
  final String? name;
  final String? code;
  final String? client;

  /// Existing projects with the same name or code: (id, name, code).
  final List<({String id, String name, String code})> duplicates;

  static PlanProjectIdentity fromMap(Map<Object?, Object?> m) {
    final identity = m['identity'] is Map ? m['identity'] as Map : null;
    return PlanProjectIdentity(
      needsDecision: m['needsDecision'] == true,
      name: identity?['name'] as String?,
      code: identity?['code'] as String?,
      client: identity?['client'] as String?,
      duplicates: [
        for (final d in (m['duplicates'] as List?) ?? const [])
          if (d is Map)
            (
              id: d['id'] as String? ?? '',
              name: d['name'] as String? ?? '',
              code: d['code'] as String? ?? '',
            ),
      ],
    );
  }
}

/// The server-computed summary of one version
/// (`getSafetyPlanVersionSummary`).
class PlanVersionSummary {
  const PlanVersionSummary({
    required this.planId,
    required this.versionId,
    required this.versionNumber,
    required this.status,
    required this.isAmendment,
    required this.activeItems,
    required this.unverifiedItems,
    required this.disputedItems,
    required this.outdatedItems,
    required this.openIssues,
    required this.documents,
    required this.awaitingImpactDetermination,
    required this.approvalEvidenceRecorded,
    required this.reviewBlockers,
    required this.publishBlockers,
    this.planTitle,
    this.returnedReason,
    this.advisoryNotes = 0,
    this.advisoryNoteTexts = const [],
  });

  final String planId;
  final String versionId;
  final String? planTitle;
  final int versionNumber;
  final PlanVersionStatus status;
  final bool isAmendment;
  final int activeItems;
  final int unverifiedItems;
  final int disputedItems;
  final int outdatedItems;
  final int openIssues;

  /// Advisory notes without a Safety Officer decision, and the first few.
  final int advisoryNotes;
  final List<String> advisoryNoteTexts;
  final int documents;
  final bool awaitingImpactDetermination;
  final bool approvalEvidenceRecorded;
  final List<String> reviewBlockers;
  final List<String> publishBlockers;
  final String? returnedReason;

  static PlanVersionSummary fromMap(Map<Object?, Object?> map) {
    final items = (map['items'] as Map?) ?? const {};
    int count(Object? value) => (value as num?)?.toInt() ?? 0;
    return PlanVersionSummary(
      planId: map['planId'] as String? ?? '',
      versionId: map['versionId'] as String? ?? '',
      planTitle: map['planTitle'] as String?,
      versionNumber: count(map['versionNumber']),
      status: PlanVersionStatus.fromId(map['status']),
      isAmendment: map['kind'] == 'amendment',
      activeItems: count(items['active']),
      unverifiedItems: count(items['unverified']),
      disputedItems: count(items['disputed']),
      outdatedItems: count(items['citationOutdated']),
      openIssues: count(map['openIssues']),
      advisoryNotes: count(map['advisoryNotes']),
      advisoryNoteTexts: _strings(map['advisoryNoteTexts']),
      documents: count(map['documents']),
      awaitingImpactDetermination: map['awaitingImpactDetermination'] == true,
      approvalEvidenceRecorded: map['approvalEvidenceRecorded'] == true,
      reviewBlockers: _strings(map['reviewBlockers']),
      publishBlockers: _strings(map['publishBlockers']),
      returnedReason: map['returnedReason'] as String?,
    );
  }
}
