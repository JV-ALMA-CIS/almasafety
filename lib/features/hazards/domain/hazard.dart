import 'package:cloud_firestore/cloud_firestore.dart';
import '../../../core/errors/app_exception.dart';
import 'hazard_category.dart';
import 'hazard_kind.dart';
import 'hazard_status.dart';

/// Snapshot link to the verified plan hazard the worker selected.
class SafetyPlanHazardReference {
  const SafetyPlanHazardReference({
    required this.planId,
    required this.versionId,
    required this.versionNumber,
    required this.activityItemId,
    required this.activityName,
    required this.ahaItemId,
    required this.ahaTitle,
    required this.hazardItemId,
    required this.hazardDescription,
    this.riskRating,
  });

  final String planId;
  final String versionId;
  final int? versionNumber;
  final String activityItemId;
  final String activityName;
  final String ahaItemId;
  final String ahaTitle;
  final String hazardItemId;
  final String hazardDescription;
  final String? riskRating;

  static SafetyPlanHazardReference? fromMap(Object? raw) {
    if (raw == null) return null;
    if (raw is! Map) {
      throw const DataException('The Safety Plan hazard reference is invalid.');
    }

    String required(String key) {
      final value = raw[key];
      if (value is! String || value.isEmpty) {
        throw const DataException(
          'The Safety Plan hazard reference is incomplete.',
        );
      }
      return value;
    }

    final riskRating = raw['riskRating'];
    if (riskRating != null && riskRating is! String) {
      throw const DataException('The Safety Plan risk rating is invalid.');
    }
    final versionNumber = raw['versionNumber'];
    if (versionNumber != null && versionNumber is! num) {
      throw const DataException('The Safety Plan version is invalid.');
    }
    return SafetyPlanHazardReference(
      planId: required('planId'),
      versionId: required('versionId'),
      versionNumber: (versionNumber as num?)?.toInt(),
      activityItemId: required('activityItemId'),
      activityName: required('activityName'),
      ahaItemId: required('ahaItemId'),
      ahaTitle: required('ahaTitle'),
      hazardItemId: required('hazardItemId'),
      hazardDescription: required('hazardDescription'),
      riskRating: riskRating as String?,
    );
  }
}

/// A worker-reported hazard, stored flat at
/// `organizations/{organizationId}/hazards/{id}` — a sibling of
/// `corrective_actions` and `daily_safety_meetings`, matching
/// `FirestorePaths.hazardsCollection`'s shape. See
/// `FIRESTORE_DATA_MODEL.md` §7 for the full field/lifecycle rationale.
///
/// **This is a report, not the remediation.** [kind], [category], [description],
/// [location] and [photoUrl] are the ORIGINAL report content and are never
/// client-editable after creation — see
/// `functions/src/hazard_callable.ts`'s header note. Only the
/// status-transition fields ([status], [correctiveActionId],
/// [acknowledgedBy]/[acknowledgedAt], [closedBy]/[closedAt]) are ever written
/// after creation, and only by an authorized reviewer.
///
/// Created exclusively through `createHazard` by the reporting worker (any
/// active org member with the hazard's own site in their `siteIds` — not
/// role-restricted); triaged/linked/closed exclusively through
/// `acknowledgeHazard`/`linkHazardCorrectiveAction`/`closeHazard` by an
/// authorized reviewer role — see `functions/src/hazard_callable.ts`.
/// Read-only client-side, mirroring [CorrectiveAction]. **Never deletable** —
/// a hazard is part of the permanent safety record once created.
class Hazard {
  const Hazard({
    required this.id,
    required this.organizationId,
    required this.projectId,
    required this.siteId,
    required this.reportedByUid,
    required this.category,
    required this.description,
    required this.status,
    this.kind = HazardKind.hazard,
    this.location,
    this.photoUrl,
    this.correctiveActionId,
    this.acknowledgedBy,
    this.acknowledgedAt,
    this.closedBy,
    this.closedAt,
    this.createdAt,
    this.updatedAt,
    this.inspectionId,
    this.inspectionName,
    this.safetyPlanContext,
  });

  /// Set when this hazard is a DEFICIENCY found by a site inspection
  /// ("Not OK" on a checklist item) — see `inspection_callable.ts`.
  final String? inspectionId;

  /// The checklist it came from, e.g. "Weekly HSE walk-down".
  final String? inspectionName;

  /// The verified Safety Plan requirement this report relates to, if chosen.
  final SafetyPlanHazardReference? safetyPlanContext;

  bool get isDeficiency => inspectionId != null;

  final String id;
  final String organizationId;
  final String projectId;
  final String siteId;

  /// The uid of the worker who filed this report — always the caller's own
  /// uid at creation time server-side, never a request argument.
  final String reportedByUid;

  /// Whether this is a hazard or a near-miss — see [HazardKind]. Part of the
  /// original report content, so never edited after creation.
  final HazardKind kind;

  final HazardCategory category;
  final String description;

  /// Free-text location (e.g. "East wing, 3rd floor"). A geopoint is
  /// deferred — see `FIRESTORE_DATA_MODEL.md` §7.
  final String? location;

  /// Storage path/URL for the evidence photo, optional per the MVP
  /// requirement. Uploaded to a path scoped to [id] before this document is
  /// created — see `FIRESTORE_DATA_MODEL.md` §7's "Photo-upload sequencing"
  /// note and [HazardService.createHazard].
  final String? photoUrl;

  final HazardStatus status;

  /// Set once a corrective action has been raised from this hazard — see
  /// [HazardStatus.correctiveActionCreated].
  final String? correctiveActionId;
  final String? acknowledgedBy;
  final DateTime? acknowledgedAt;
  final String? closedBy;
  final DateTime? closedAt;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  bool get isClosed => status.isTerminal;

  /// Whether this hazard can still be closed directly (no remediation
  /// needed) — mirrors `closeHazard`'s own server-side check: only from
  /// [HazardStatus.reported] or [HazardStatus.acknowledged], never once a
  /// corrective action already exists or it is already closed.
  bool get canCloseDirectly =>
      status == HazardStatus.reported || status == HazardStatus.acknowledged;

  /// Parses a hazard document. Throws [DataException] on a missing or
  /// malformed document — see [CorrectiveAction.fromFirestore] for why.
  factory Hazard.fromFirestore(DocumentSnapshot<Map<String, dynamic>> doc) {
    final data = doc.data();
    if (data == null) {
      throw const DataException('That hazard could not be loaded.');
    }
    return Hazard.fromMap(doc.id, data);
  }

  factory Hazard.fromMap(String id, Map<String, dynamic> data) {
    final status = HazardStatus.tryFromId(data['status'] as String?);
    if (status == null) {
      throw const DataException('That hazard has an unrecognised status.');
    }
    final category = HazardCategory.tryFromId(data['category'] as String?);
    if (category == null) {
      throw const DataException('That hazard has an unrecognised category.');
    }
    final kind = HazardKind.tryFromId(data['kind'] as String?);
    if (kind == null) {
      throw const DataException('That hazard has an unrecognised kind.');
    }
    final organizationId = data['organizationId'] as String?;
    if (organizationId == null || organizationId.isEmpty) {
      throw const DataException('That hazard has no organization.');
    }
    final projectId = data['projectId'] as String?;
    if (projectId == null || projectId.isEmpty) {
      throw const DataException('That hazard has no project.');
    }
    final siteId = data['siteId'] as String?;
    if (siteId == null || siteId.isEmpty) {
      throw const DataException('That hazard has no site.');
    }
    final reportedByUid = data['reportedByUid'] as String?;
    if (reportedByUid == null || reportedByUid.isEmpty) {
      throw const DataException('That hazard has no reporter.');
    }
    final description = data['description'] as String?;
    if (description == null || description.isEmpty) {
      throw const DataException('That hazard has no description.');
    }
    final rawCorrectiveActionId = data['correctiveActionId'] as String?;
    return Hazard(
      id: id,
      organizationId: organizationId,
      projectId: projectId,
      siteId: siteId,
      reportedByUid: reportedByUid,
      kind: kind,
      category: category,
      description: description,
      location: data['location'] as String?,
      photoUrl: data['photoUrl'] as String?,
      status: status,
      correctiveActionId:
          (rawCorrectiveActionId != null && rawCorrectiveActionId.isNotEmpty)
          ? rawCorrectiveActionId
          : null,
      acknowledgedBy: data['acknowledgedBy'] as String?,
      acknowledgedAt: (data['acknowledgedAt'] as Timestamp?)?.toDate(),
      closedBy: data['closedBy'] as String?,
      closedAt: (data['closedAt'] as Timestamp?)?.toDate(),
      createdAt: (data['createdAt'] as Timestamp?)?.toDate(),
      updatedAt: (data['updatedAt'] as Timestamp?)?.toDate(),
      inspectionId: data['inspectionId'] as String?,
      inspectionName: data['inspectionName'] as String?,
      safetyPlanContext: SafetyPlanHazardReference.fromMap(
        data['safetyPlanContext'],
      ),
    );
  }
}
