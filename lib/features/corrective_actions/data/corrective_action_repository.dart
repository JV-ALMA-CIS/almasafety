import '../../../core/constants/firestore_paths.dart';
import '../../../core/services/firestore_repository.dart';
import '../../../core/services/firestore_service.dart';
import '../../../core/utils/merge_streams.dart';
import '../domain/corrective_action.dart';

/// Reads corrective actions from
/// `organizations/{organizationId}/corrective_actions`.
///
/// Read-only — see [MeetingConcernRepository]'s doc comment for why
/// creating one and transitioning its status goes through a callable
/// instead ([CorrectiveActionService]). Scoped to one organization at a
/// time by construction, matching [DailySafetyMeetingRepository].
class CorrectiveActionRepository {
  CorrectiveActionRepository({
    required FirestoreService firestoreService,
    required String organizationId,
  }) : _organizationId = organizationId,
       _repository = FirestoreRepository<CorrectiveAction>(
         firestoreService: firestoreService,
         collectionPath: FirestorePaths.correctiveActionsCollection(
           organizationId,
         ),
         fromFirestore: CorrectiveAction.fromFirestore,
         toFirestore: (_) => throw UnsupportedError(
           'Corrective actions are written server-side.',
         ),
       );

  final String _organizationId;
  final FirestoreRepository<CorrectiveAction> _repository;

  Future<CorrectiveAction?> getById(String id) => _repository.getById(id);

  Stream<CorrectiveAction?> watchById(String id) => _repository.watchById(id);

  /// Streams every corrective action raised from one meeting — the meeting
  /// workspace's "corrective actions raised from this meeting" view.
  ///
  /// A Foreman must pass the parent record's [siteId]: their read is
  /// site-scoped, and the query has to say so for the rules to admit it.
  Stream<List<CorrectiveAction>> watchForMeeting(
    String meetingId, {
    String? siteId,
  }) {
    return _repository.watchCollection(
      queryBuilder: (query) {
        final byParent = query.where('meetingId', isEqualTo: meetingId);
        return siteId == null
            ? byParent
            : byParent.where('siteId', isEqualTo: siteId);
      },
    );
  }

  /// Streams every corrective action raised from one concern.
  ///
  /// A Foreman must pass the parent record's [siteId]: their read is
  /// site-scoped, and the query has to say so for the rules to admit it.
  Stream<List<CorrectiveAction>> watchForConcern(
    String concernId, {
    String? siteId,
  }) {
    return _repository.watchCollection(
      queryBuilder: (query) {
        final byParent = query.where('concernId', isEqualTo: concernId);
        return siteId == null
            ? byParent
            : byParent.where('siteId', isEqualTo: siteId);
      },
    );
  }

  /// Streams every corrective action raised from [incidentId] — an
  /// incident may have several.
  ///
  /// A Foreman must pass the parent record's [siteId]: their read is
  /// site-scoped, and the query has to say so for the rules to admit it.
  Stream<List<CorrectiveAction>> watchForIncident(
    String incidentId, {
    String? siteId,
  }) {
    return _repository.watchCollection(
      queryBuilder: (query) {
        final byParent = query.where('incidentId', isEqualTo: incidentId);
        return siteId == null
            ? byParent
            : byParent.where('siteId', isEqualTo: siteId);
      },
    );
  }

  /// Streams every corrective action raised from one hazard — at most one is
  /// expected, since a hazard can be linked to only one corrective action
  /// (see `Hazard.correctiveActionId`), but this returns a list like every
  /// other `watchFor*` query here rather than special-casing the single-item
  /// case.
  ///
  /// A Foreman must pass the parent record's [siteId]: their read is
  /// site-scoped, and the query has to say so for the rules to admit it.
  Stream<List<CorrectiveAction>> watchForHazard(
    String hazardId, {
    String? siteId,
  }) {
    return _repository.watchCollection(
      queryBuilder: (query) {
        final byParent = query.where('hazardId', isEqualTo: hazardId);
        return siteId == null
            ? byParent
            : byParent.where('siteId', isEqualTo: siteId);
      },
    );
  }

  /// Streams the corrective actions at one site that are not yet completed
  /// — what a Foreman sees as still open before today's meeting. Filtered
  /// to "not completed" here rather than in the query, so no composite
  /// index is needed.
  Stream<List<CorrectiveAction>> watchOpenForSite(String siteId) {
    return _repository
        .watchCollection(
          queryBuilder: (query) => query.where('siteId', isEqualTo: siteId),
        )
        .map(
          (actions) => [
            for (final action in actions)
              if (!action.status.isTerminal) action,
          ]..sort((a, b) => a.dueDate.compareTo(b.dueDate)),
        );
  }

  /// Streams every corrective action in this organization, across every
  /// site and meeting — the authorized supervisor/manager's Corrective
  /// Actions list.
  ///
  /// [siteIds] null reads the whole organization; a Foreman passes their
  /// own `siteIds`.
  Stream<List<CorrectiveAction>> watchForOrganization({List<String>? siteIds}) {
    if (siteIds != null) {
      return combineLatestLists([
        for (final siteId in siteIds)
          _repository.watchCollection(
            queryBuilder: (query) => query.where('siteId', isEqualTo: siteId),
          ),
      ], keyOf: (action) => action.id);
    }
    return _repository.watchCollection();
  }

  /// What a reviewer sees: every action in the organization when
  /// [siteIds] is null; for a Foreman, the actions at their own sites plus
  /// any assigned to [assigneeUid] elsewhere (both readable by the rules).
  Stream<List<CorrectiveAction>> watchVisible({
    List<String>? siteIds,
    String? assigneeUid,
  }) {
    if (siteIds == null) return watchForOrganization();
    return combineLatestLists([
      watchForOrganization(siteIds: siteIds),
      if (assigneeUid != null) watchForAssignee(assigneeUid),
    ], keyOf: (action) => action.id);
  }

  /// Streams every corrective action assigned to [uid] within this
  /// organization — the assignee's own "my corrective actions" view, the
  /// counterpart to [watchForOrganization]'s reviewer-wide list.
  Stream<List<CorrectiveAction>> watchForAssignee(String uid) {
    return _repository.watchCollection(
      queryBuilder: (query) => query.where('assignedTo', isEqualTo: uid),
    );
  }

  /// The organization this repository is scoped to.
  String get organizationId => _organizationId;
}
