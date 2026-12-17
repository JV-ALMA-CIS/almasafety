import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_core/firebase_core.dart';

import '../../../core/errors/app_exception.dart';
import '../../organizations/data/organization_admin_service.dart';

/// One expected schedule-linked meeting and its state
/// (`getMeetingOversight`).
class OversightRow {
  const OversightRow({
    required this.siteId,
    required this.siteName,
    required this.date,
    required this.foremanUid,
    required this.foremanName,
    required this.meetingId,
    required this.activityNames,
    required this.state,
    required this.submissionCount,
    this.correctionReason,
    this.summary,
  });

  final String siteId;
  final String siteName;
  final String date;
  final String foremanUid;
  final String foremanName;
  final String meetingId;
  final List<String> activityNames;

  /// missing | overdue | returned | notStarted | inProgress | submitted |
  /// published | accepted
  final String state;
  final int submissionCount;
  final String? correctionReason;

  /// The summary of a meeting that has been sent; null before that.
  final String? summary;

  bool get needsAttention =>
      state == 'missing' || state == 'overdue' || state == 'returned';

  String get stateLabel => switch (state) {
    'missing' => 'Missing — no meeting recorded',
    'overdue' => 'Overdue — started but not completed',
    'returned' => 'Returned for correction',
    'notStarted' => 'Due today — not started',
    'inProgress' => 'In progress',
    'submitted' =>
      submissionCount > 1
          ? 'Resubmitted (submission $submissionCount) — awaiting Safety '
                'Officer review'
          : 'Submitted — awaiting review',
    'published' => 'Published — awaiting Site Manager acceptance',
    'accepted' => 'Reviewed and accepted',
    _ => state,
  };

  static OversightRow fromMap(Map<Object?, Object?> m) => OversightRow(
    siteId: m['siteId'] as String? ?? '',
    siteName: m['siteName'] as String? ?? '',
    date: m['date'] as String? ?? '',
    foremanUid: m['foremanUid'] as String? ?? '',
    foremanName: m['foremanName'] as String? ?? '',
    meetingId: m['meetingId'] as String? ?? '',
    activityNames: [
      for (final a in (m['activityNames'] as List?) ?? const [])
        if (a is String) a,
    ],
    state: m['state'] as String? ?? 'missing',
    submissionCount: (m['submissionCount'] as num?)?.toInt() ?? 0,
    correctionReason: m['correctionReason'] as String?,
    summary: m['summary'] as String?,
  );
}

/// Client for the Site Manager's meeting review callables
/// (`functions/src/meeting_review_callable.ts`). Holds no rules: who may
/// review, and when, is decided by the server.
class MeetingReviewService {
  MeetingReviewService({FirebaseFunctions? functions}) : _injected = functions;

  final FirebaseFunctions? _injected;

  Future<Map<Object?, Object?>> _call(
    String name,
    Map<String, Object?> data,
  ) async {
    final f =
        _injected ??
        (Firebase.apps.isEmpty ? null : FirebaseFunctions.instance);
    if (f == null) {
      throw const DataException(
        'Cannot reach the safety service right now. Please try again.',
      );
    }
    try {
      return (await f.httpsCallable(name).call<Map<Object?, Object?>>(data))
          .data;
    } on FirebaseFunctionsException catch (e) {
      throw OrganizationAdminService.mapCallableError(e);
    }
  }

  /// Expected meetings over the last [days] days, worst first.
  Future<List<OversightRow>> oversight(String org, {int days = 7}) async {
    final m = await _call('getMeetingOversight', {
      'organizationId': org,
      'days': days,
    });
    return [
      for (final r in (m['rows'] as List?) ?? const [])
        if (r is Map) OversightRow.fromMap(r),
    ];
  }

  Future<void> returnForCorrection(
    String org,
    String meetingId,
    String reason,
  ) => _call('returnMeetingForCorrection', {
    'organizationId': org,
    'meetingId': meetingId,
    'reason': reason,
  });

  /// Safety Officer: changes the summary of a sent meeting before
  /// publishing it. The Foreman's own version stays in the submission.
  Future<void> setSummary(String org, String meetingId, String summary) =>
      _call('setMeetingSummary', {
        'organizationId': org,
        'meetingId': meetingId,
        'summary': summary,
      });

  /// Safety Officer: publish a submitted meeting to the Site Manager.
  Future<void> publish(String org, String meetingId) => _call(
    'publishDailySafetyMeeting',
    {'organizationId': org, 'meetingId': meetingId},
  );

  Future<void> accept(String org, String meetingId) => _call(
    'acceptMeetingReview',
    {'organizationId': org, 'meetingId': meetingId},
  );
}
