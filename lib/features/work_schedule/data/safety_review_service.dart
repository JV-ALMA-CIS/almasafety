import 'dart:math';

import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_core/firebase_core.dart';

import '../../../core/errors/app_exception.dart';
import '../../organizations/data/organization_admin_service.dart';
import '../domain/safety_review_models.dart';

/// Thin client for the P1 weekly safety review callables. It holds NO
/// rules: who may review, raise, respond or close, and what clears an
/// entry, is decided by `safety_review_callable.ts`, whose refusals are
/// shown as they are. All online (no offline queue in P1).
class SafetyReviewService {
  SafetyReviewService({FirebaseFunctions? functions}) : _injected = functions;

  final FirebaseFunctions? _injected;

  FirebaseFunctions _require() {
    final f =
        _injected ??
        (Firebase.apps.isEmpty ? null : FirebaseFunctions.instance);
    if (f == null) {
      throw const DataException(
        'Cannot reach the safety service right now. Please try again.',
      );
    }
    return f;
  }

  Future<Map<Object?, Object?>> _call(
    String name,
    Map<String, Object?> data,
  ) async {
    try {
      final result = await _require()
          .httpsCallable(name)
          .call<Map<Object?, Object?>>(data);
      return result.data;
    } on FirebaseFunctionsException catch (e) {
      throw OrganizationAdminService.mapCallableError(e);
    }
  }

  Future<List<ReviewQueueItem>> queue(
    String org, {
    bool includeReviewed = false,
  }) async {
    final m = await _call('getSafetyReviewQueue', {
      'organizationId': org,
      'includeReviewed': includeReviewed,
    });
    return [
      for (final i in (m['items'] as List?) ?? const [])
        if (i is Map) ReviewQueueItem.fromMap(i),
    ];
  }

  Future<EntrySafetyReviewDetail> detail(
    String org,
    String scheduleId,
    String entryId,
  ) async => EntrySafetyReviewDetail.fromMap(
    await _call('getEntrySafetyReview', {
      'organizationId': org,
      'scheduleId': scheduleId,
      'entryId': entryId,
    }),
  );

  /// Records the review with a confirmation: the covering approved video
  /// in [languages], or (when [videoId] is null) the in-person route with
  /// [reason].
  Future<void> recordReview({
    required String organizationId,
    required String scheduleId,
    required String entryId,
    String? videoId,
    String? versionId,
    List<String> languages = const [],
    String? reason,
    String? note,
  }) => _call('recordEntrySafetyReview', {
    'organizationId': organizationId,
    'scheduleId': scheduleId,
    'entryId': entryId,
    'confirmation': videoId != null
        ? {
            'route': 'video',
            'videoId': videoId,
            'versionId': versionId,
            'languages': languages,
          }
        : {'route': 'inPersonBriefing', 'reason': reason},
    'note': ?note,
  });

  /// Raises a finding. ONE request id is generated per finding and reused
  /// on the automatic retries below, so a reply lost to a dropped
  /// connection can never create a second finding: the server returns the
  /// original for the same id (`raiseSafetyFinding` is idempotent).
  Future<void> raiseFinding({
    required String organizationId,
    required String scheduleId,
    required String entryId,
    required String kind,
    required String category,
    required String severity,
    required String text,
    String? videoId,
    String? requestId,
  }) async {
    final id = requestId ?? newFindingRequestId();
    final data = {
      'organizationId': organizationId,
      'scheduleId': scheduleId,
      'entryId': entryId,
      'kind': kind,
      'category': category,
      'severity': severity,
      'text': text,
      'videoId': ?videoId,
      'requestId': id,
    };
    for (var attempt = 1; ; attempt++) {
      try {
        await _require()
            .httpsCallable('raiseSafetyFinding')
            .call<Object?>(data);
        return;
      } on FirebaseFunctionsException catch (e) {
        final transient = const {
          'unavailable',
          'deadline-exceeded',
          'internal',
          'unknown',
        }.contains(e.code);
        if (!transient || attempt >= 3) {
          throw OrganizationAdminService.mapCallableError(e);
        }
      }
    }
  }

  /// A fresh request id for one finding (8–64 of [A-Za-z0-9_-]).
  static String newFindingRequestId() {
    final r = Random.secure();
    final bytes = List<int>.generate(16, (_) => r.nextInt(256));
    return 'f${DateTime.now().microsecondsSinceEpoch}-'
        '${bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join()}';
  }

  Future<void> respond(
    String org,
    String scheduleId,
    String findingId,
    String response,
  ) => _call('respondToSafetyFinding', {
    'organizationId': org,
    'scheduleId': scheduleId,
    'findingId': findingId,
    'response': response,
  });

  Future<void> close(
    String org,
    String scheduleId,
    String findingId,
    String note,
  ) => _call('closeSafetyFinding', {
    'organizationId': org,
    'scheduleId': scheduleId,
    'findingId': findingId,
    'note': note,
  });

  Future<({List<LearningContentIssue> issues, bool canRespond})> contentIssues(
    String org,
  ) async {
    final m = await _call('listLearningContentIssues', {'organizationId': org});
    return (
      issues: [
        for (final i in (m['issues'] as List?) ?? const [])
          if (i is Map) LearningContentIssue.fromMap(i),
      ],
      canRespond: m['canRespond'] == true,
    );
  }

  Future<void> respondToContentIssue(
    String org,
    String issueId,
    String response,
  ) => _call('respondToLearningContentIssue', {
    'organizationId': org,
    'issueId': issueId,
    'response': response,
  });
}
