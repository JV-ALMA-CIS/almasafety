// P1 weekly safety review read models. Every rule — who may review, raise,
// respond or close; what clears an entry (D1); when a review re-opens or a
// confirmation goes stale (D2); who responds to what (D5) — is decided by
// `functions/src/safety_review_callable.ts`. These only parse its results.

String? _s(Object? v) => v is String ? v : null;
int _i(Object? v) => v is num ? v.toInt() : 0;
List<String> _list(Object? v) =>
    (v as List?)?.whereType<String>().toList() ?? const [];
Map<Object?, Object?> _map(Object? v) => v is Map ? v : const {};

/// Shown instead of a status when the review no longer applies.
const reviewNotApplicableLabel =
    'Safety review not required (past week or not scheduled)';

/// Human words for a review status.
String reviewStatusLabel(String status) => switch (status) {
  'reviewed' => 'Safety review complete',
  'reopened' => 'Safety review reopened — content changed',
  _ => 'Awaiting safety review',
};

/// Finding categories by kind (mirrors the server's `FINDING_CATEGORIES`).
const findingCategories = {
  'operational': {
    'planCoverage': 'Not covered by the approved plan',
    'schedule': 'Schedule issue',
    'other': 'Other operational',
  },
  'learningContent': {
    'videoMissing': 'No approved video',
    'videoOutdated': 'Video outdated',
    'videoUnsuitable': 'Video unsuitable',
    'languageMissing': 'Language missing',
    'other': 'Other content',
  },
};

String findingCategoryLabel(String kind, String category) =>
    findingCategories[kind]?[category] ?? category;

/// The review summary shown on a week-view entry (managers/officers only).
class EntrySafetyReviewSummary {
  const EntrySafetyReviewSummary({
    required this.status,
    required this.confirmationStale,
    required this.openBlocking,
    required this.openAdvisory,
    this.confirmationRoute,
    this.applies = true,
  });

  final String status;
  final String? confirmationRoute;
  final bool confirmationStale;
  final int openBlocking;
  final int openAdvisory;

  /// Whether the weekly review applies (current/future week, scheduled
  /// entry — §S.2 #16). Historical entries keep their records but no
  /// longer need review.
  final bool applies;

  static EntrySafetyReviewSummary? fromMap(Object? raw) {
    if (raw is! Map) return null;
    return EntrySafetyReviewSummary(
      status: _s(raw['status']) ?? 'pending',
      confirmationRoute: _s(raw['confirmationRoute']),
      confirmationStale: raw['confirmationStale'] == true,
      openBlocking: _i(raw['openBlocking']),
      openAdvisory: _i(raw['openAdvisory']),
      applies: raw['applies'] != false,
    );
  }
}

/// One entry in the Safety Officer's review queue.
class ReviewQueueItem {
  const ReviewQueueItem({
    required this.scheduleId,
    required this.entryId,
    required this.siteName,
    required this.weekStart,
    required this.activityName,
    required this.days,
    required this.reviewStatus,
    required this.reopenSignals,
    required this.openBlocking,
    required this.openAdvisory,
    required this.awaitingClosure,
    required this.onCurrentBaseline,
    this.confirmationStaleReason,
  });

  final String scheduleId;
  final String entryId;
  final String siteName;
  final String weekStart;
  final String activityName;
  final List<String> days;
  final String reviewStatus;
  final List<String> reopenSignals;
  final String? confirmationStaleReason;
  final int openBlocking;
  final int openAdvisory;
  final int awaitingClosure;
  final bool onCurrentBaseline;

  static ReviewQueueItem fromMap(Map<Object?, Object?> m) => ReviewQueueItem(
    scheduleId: m['scheduleId'] as String,
    entryId: m['entryId'] as String,
    siteName: _s(m['siteName']) ?? '',
    weekStart: _s(m['weekStart']) ?? '',
    activityName: _s(m['activityName']) ?? '',
    days: _list(m['days']),
    reviewStatus: _s(m['reviewStatus']) ?? 'pending',
    reopenSignals: _list(m['reopenSignals']),
    confirmationStaleReason: _s(m['confirmationStaleReason']),
    openBlocking: _i(m['openBlocking']),
    openAdvisory: _i(m['openAdvisory']),
    awaitingClosure: _i(m['awaitingClosure']),
    onCurrentBaseline: m['onCurrentBaseline'] != false,
  );
}

/// A response to a finding.
class FindingResponse {
  const FindingResponse({required this.role, required this.text, this.at});
  final String role;
  final String text;
  final String? at;
}

/// One finding on an entry.
class SafetyFinding {
  const SafetyFinding({
    required this.findingId,
    required this.kind,
    required this.category,
    required this.severity,
    required this.text,
    required this.status,
    required this.responses,
    this.closeNote,
  });

  final String findingId;
  final String kind;
  final String category;
  final String severity;
  final String text;
  final String status;
  final List<FindingResponse> responses;
  final String? closeNote;

  bool get open => status == 'open';
  bool get blocking => severity == 'blocking';
  bool get operational => kind == 'operational';

  static SafetyFinding fromMap(Map<Object?, Object?> m) => SafetyFinding(
    findingId: m['findingId'] as String,
    kind: _s(m['kind']) ?? 'operational',
    category: _s(m['category']) ?? 'other',
    severity: _s(m['severity']) ?? 'advisory',
    text: _s(m['text']) ?? '',
    status: _s(m['status']) ?? 'open',
    closeNote: _s(m['closeNote']),
    responses: [
      for (final r in (m['responses'] as List?) ?? const [])
        if (r is Map)
          FindingResponse(
            role: _s(r['role']) ?? '',
            text: _s(r['text']) ?? '',
            at: _s(r['at']),
          ),
    ],
  );
}

/// One entry's review, findings and the confirmable content.
class EntrySafetyReviewDetail {
  const EntrySafetyReviewDetail({
    required this.scheduleId,
    required this.entryId,
    required this.activityName,
    required this.weekStart,
    required this.canReview,
    required this.canRespondOperational,
    this.applies = true,
    required this.onCurrentBaseline,
    required this.status,
    required this.round,
    required this.reopenSignals,
    required this.findings,
    this.note,
    this.confirmationRoute,
    this.confirmedVersionNumber,
    this.confirmedLanguages = const [],
    this.confirmationStale = false,
    this.confirmationReason,
    this.coveringVideoId,
    this.coveringVersionId,
    this.coveringVersionNumber,
    this.coveringTitle,
    this.coveringLanguages = const [],
  });

  final String scheduleId;
  final String entryId;
  final String activityName;
  final String weekStart;
  final bool canReview;
  final bool canRespondOperational;

  /// False for past-week or non-scheduled entries: readable, not reviewed.
  final bool applies;
  final bool onCurrentBaseline;
  final String status;
  final int round;
  final List<String> reopenSignals;
  final List<SafetyFinding> findings;
  final String? note;
  final String? confirmationRoute;
  final int? confirmedVersionNumber;
  final List<String> confirmedLanguages;
  final bool confirmationStale;
  final String? confirmationReason;
  final String? coveringVideoId;
  final String? coveringVersionId;
  final int? coveringVersionNumber;
  final String? coveringTitle;
  final List<String> coveringLanguages;

  bool get hasCoveringVideo => coveringVersionId != null;

  static EntrySafetyReviewDetail fromMap(Map<Object?, Object?> m) {
    final review = _map(m['review']);
    final confirmation = _map(review['confirmation']);
    final covering = m['coveringVideo'] is Map
        ? _map(m['coveringVideo'])
        : null;
    return EntrySafetyReviewDetail(
      scheduleId: m['scheduleId'] as String,
      entryId: m['entryId'] as String,
      activityName: _s(m['activityName']) ?? '',
      weekStart: _s(m['weekStart']) ?? '',
      canReview: m['canReview'] == true,
      canRespondOperational: m['canRespondOperational'] == true,
      applies: m['applies'] != false,
      onCurrentBaseline: m['onCurrentBaseline'] != false,
      status: _s(review['status']) ?? 'pending',
      round: _i(review['round']),
      reopenSignals: _list(review['reopenSignals']),
      note: _s(review['note']),
      confirmationRoute: _s(confirmation['route']),
      confirmedVersionNumber: confirmation['versionNumber'] is num
          ? (confirmation['versionNumber'] as num).toInt()
          : null,
      confirmedLanguages: _list(confirmation['languages']),
      confirmationStale: confirmation['stale'] == true,
      confirmationReason: _s(confirmation['reason']),
      coveringVideoId: _s(covering?['videoId']),
      coveringVersionId: _s(covering?['versionId']),
      coveringVersionNumber: covering?['versionNumber'] is num
          ? (covering!['versionNumber'] as num).toInt()
          : null,
      coveringTitle: _s(covering?['title']),
      coveringLanguages: _list(covering?['languages']),
      findings: [
        for (final f in (m['findings'] as List?) ?? const [])
          if (f is Map) SafetyFinding.fromMap(f),
      ],
    );
  }
}

/// A learning-content issue as the Admin sees it: content only.
class LearningContentIssue {
  const LearningContentIssue({
    required this.issueId,
    required this.activityName,
    required this.category,
    required this.severity,
    required this.text,
    required this.status,
    required this.responses,
    this.videoTitle,
    this.closeNote,
  });

  final String issueId;
  final String activityName;
  final String category;
  final String severity;
  final String text;
  final String status;
  final List<FindingResponse> responses;
  final String? videoTitle;

  /// The Safety Officer's closing note, once closed.
  final String? closeNote;

  bool get open => status == 'open';

  static LearningContentIssue fromMap(Map<Object?, Object?> m) =>
      LearningContentIssue(
        issueId: m['issueId'] as String,
        activityName: _s(m['activityName']) ?? '',
        category: _s(m['category']) ?? 'other',
        severity: _s(m['severity']) ?? 'advisory',
        text: _s(m['text']) ?? '',
        status: _s(m['status']) ?? 'open',
        videoTitle: _s(m['videoTitle']),
        closeNote: _s(m['closeNote']),
        responses: [
          for (final r in (m['responses'] as List?) ?? const [])
            if (r is Map)
              FindingResponse(
                role: _s(r['role']) ?? '',
                text: _s(r['text']) ?? '',
                at: _s(r['at']),
              ),
        ],
      );
}
