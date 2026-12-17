import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:cloud_functions/cloud_functions.dart';
import 'package:crypto/crypto.dart';
import 'package:firebase_core/firebase_core.dart';

import '../../../core/config/firebase_target.dart';
import '../../../core/errors/app_exception.dart';
import '../../organizations/data/organization_admin_service.dart';
import '../domain/ai_extraction_models.dart';
import '../domain/safety_plan_models.dart';

/// Splits [bytes] into consecutive base64 chunks of at most [chunkBytes]
/// raw bytes — the shape `uploadSafetyPlanDocumentChunk` expects.
List<String> base64Chunks(Uint8List bytes, int chunkBytes) => [
  for (var offset = 0; offset < bytes.length; offset += chunkBytes)
    base64Encode(
      bytes.sublist(
        offset,
        offset + chunkBytes > bytes.length ? bytes.length : offset + chunkBytes,
      ),
    ),
];

/// The SHA-256 (lowercase hex) the upload declares; the server re-computes
/// it over the assembled bytes and refuses a mismatch.
String sha256Hex(Uint8List bytes) => sha256.convert(bytes).toString();

/// Thin client for the R2 Safety Plan callables. It holds NO business
/// rules: every check (roles, states, citations, approvals, readiness) is
/// made by `functions/src/safety_plan_callable.ts` and
/// `safety_plan_document_callable.ts`, whose refusals are shown as-is.
class SafetyPlanService {
  SafetyPlanService({FirebaseFunctions? functions}) : _injected = functions;

  final FirebaseFunctions? _injected;

  FirebaseFunctions _require() {
    final functions =
        _injected ??
        (Firebase.apps.isEmpty ? null : FirebaseFunctions.instance);
    if (functions == null) {
      throw const DataException(
        'Cannot reach the safety service right now. Please try again.',
      );
    }
    return functions;
  }

  /// Reading the documents and adopting hundreds of items take minutes. The
  /// callable's own default gives up after about one, while the server is
  /// still working; these wait a little longer than the server may take.
  static const longJob = Duration(minutes: 10);

  Future<Map<Object?, Object?>> _call(
    String name,
    Map<String, Object?> data, {
    Duration? timeout,
  }) async {
    try {
      final result = await _require()
          .httpsCallable(
            name,
            options: timeout == null
                ? null
                : HttpsCallableOptions(timeout: timeout),
          )
          .call<Map<Object?, Object?>>(data);
      return result.data;
    } on FirebaseFunctionsException catch (e) {
      throw mapError(e, longJob: timeout != null);
    }
  }

  /// [OrganizationAdminService.mapCallableError], except that a long job that
  /// did not answer in time is still working, not a network error.
  static AppException mapError(
    FirebaseFunctionsException e, {
    required bool longJob,
  }) => longJob && e.code == 'deadline-exceeded'
      ? StillWorkingException(
          'This is taking longer than usual and is still being worked on. '
          'Wait a few minutes, then open this page again.',
          cause: e,
        )
      : OrganizationAdminService.mapCallableError(e);

  /// Creates a plan. [projectId] is optional: without it the project is
  /// established from the documents on first publication.
  Future<String> createPlan({
    required String organizationId,
    String? projectId,
    required String title,
    String? siteId,
  }) async =>
      (await _call('createSafetyPlan', {
            'organizationId': organizationId,
            'projectId': ?projectId,
            'title': title,
            'siteId': ?siteId,
          }))['planId']!
          as String;

  Future<String> startVersion({
    required String organizationId,
    required String planId,
    required bool amendment,
  }) async =>
      (await _call('startSafetyPlanVersion', {
            'organizationId': organizationId,
            'planId': planId,
            'kind': amendment ? 'amendment' : 'original',
          }))['versionId']!
          as String;

  /// Uploads one source document through the chunked callables.
  /// [onProgress] receives the fraction sent (0–1).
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
    final start = await _call('startSafetyPlanDocumentUpload', {
      'organizationId': organizationId,
      'planId': planId,
      'versionId': versionId,
      'fileName': fileName,
      'contentType': contentType,
      'sha256': sha256Hex(bytes),
      'sizeBytes': bytes.length,
      'documentId': ?documentId,
      'title': ?title,
      'role': ?role,
    });
    final sessionId = start['sessionId']! as String;
    final chunks = base64Chunks(bytes, (start['chunkBytes']! as num).toInt());
    for (var i = 0; i < chunks.length; i++) {
      await _call('uploadSafetyPlanDocumentChunk', {
        'organizationId': organizationId,
        'sessionId': sessionId,
        'index': i,
        'data': chunks[i],
      });
      onProgress?.call((i + 1) / chunks.length);
    }
    await _call('completeSafetyPlanDocumentUpload', {
      'organizationId': organizationId,
      'sessionId': sessionId,
    });
  }

  /// Uploads a new operational Gantt revision for an already published site.
  /// It does not amend or write the published Safety Plan/AHA version.
  Future<Map<Object?, Object?>> uploadSiteGanttRevision({
    required String organizationId,
    required String siteId,
    required Uint8List bytes,
    required String fileName,
    required String contentType,
    void Function(double fraction)? onProgress,
  }) async {
    final start = await _call('startSiteGanttRevisionUpload', {
      'organizationId': organizationId,
      'siteId': siteId,
      'fileName': fileName,
      'contentType': contentType,
      'sha256': sha256Hex(bytes),
      'sizeBytes': bytes.length,
    });
    final sessionId = start['sessionId']! as String;
    final chunks = base64Chunks(bytes, (start['chunkBytes']! as num).toInt());
    for (var i = 0; i < chunks.length; i++) {
      await _call('uploadSafetyPlanDocumentChunk', {
        'organizationId': organizationId,
        'sessionId': sessionId,
        'index': i,
        'data': chunks[i],
      });
      onProgress?.call((i + 1) / chunks.length);
    }
    return _call('completeSafetyPlanDocumentUpload', {
      'organizationId': organizationId,
      'sessionId': sessionId,
    });
  }

  Future<Map<Object?, Object?>> runSiteGanttExtraction({
    required String organizationId,
    required String siteId,
  }) => _call('runProjectGanttExtraction', {
    'organizationId': organizationId,
    'siteId': siteId,
    'requestId': newRequestId(),
  });

  Future<Map<Object?, Object?>> siteGanttExtraction({
    required String organizationId,
    required String siteId,
  }) => _call('getProjectGanttExtraction', {
    'organizationId': organizationId,
    'siteId': siteId,
  });

  /// Downloads a whole revision through `readSafetyPlanDocumentChunk`.
  Future<Uint8List> readDocument({
    required String organizationId,
    required String planId,
    required String documentId,
    required String revisionId,
  }) async {
    final out = BytesBuilder(copy: false);
    var offset = 0;
    while (true) {
      final chunk = await _call('readSafetyPlanDocumentChunk', {
        'organizationId': organizationId,
        'planId': planId,
        'documentId': documentId,
        'revisionId': revisionId,
        'offset': offset,
      });
      final bytes = base64Decode(chunk['data']! as String);
      out.add(bytes);
      offset += bytes.length;
      if (bytes.isEmpty || offset >= (chunk['totalSize']! as num).toInt()) {
        return out.takeBytes();
      }
    }
  }

  Map<String, Object?> _version(String org, String plan, String version) => {
    'organizationId': org,
    'planId': plan,
    'versionId': version,
  };

  Future<void> addItem({
    required String organizationId,
    required String planId,
    required String versionId,
    required PlanItemType type,
    required Map<String, String> fields,
    required String sourceText,
    required List<PlanCitation> citations,
    String? parentItemId,
  }) => _call('addSafetyPlanItem', {
    ..._version(organizationId, planId, versionId),
    'type': type.name,
    'fields': fields,
    'sourceText': sourceText,
    'citations': [for (final c in citations) c.toJson()],
    'parentItemId': ?parentItemId,
  });

  Future<void> correctItem({
    required String organizationId,
    required String planId,
    required String versionId,
    required String itemId,
    required String reason,
    Map<String, String>? fields,
    List<PlanCitation>? citations,
  }) => _call('correctSafetyPlanItem', {
    ..._version(organizationId, planId, versionId),
    'itemId': itemId,
    'reason': reason,
    'fields': ?fields,
    if (citations != null) 'citations': [for (final c in citations) c.toJson()],
  });

  Future<void> withdrawItem({
    required String organizationId,
    required String planId,
    required String versionId,
    required String itemId,
    required String reason,
  }) => _call('withdrawSafetyPlanItem', {
    ..._version(organizationId, planId, versionId),
    'itemId': itemId,
    'reason': reason,
  });

  Future<void> reviewItem({
    required String organizationId,
    required String planId,
    required String versionId,
    required String itemId,
    required bool verified,
    String? note,
  }) => _call('verifySafetyPlanItem', {
    ..._version(organizationId, planId, versionId),
    'itemId': itemId,
    'decision': verified ? 'verified' : 'disputed',
    'note': ?note,
  });

  Future<void> raiseIssue({
    required String organizationId,
    required String planId,
    required String versionId,
    required String type,
    required String description,
    List<String> itemIds = const [],
    List<PlanCitation> citations = const [],
  }) => _call('raiseSafetyPlanIssue', {
    ..._version(organizationId, planId, versionId),
    'type': type,
    'description': description,
    'itemIds': itemIds,
    'citations': [for (final c in citations) c.toJson()],
  });

  Future<void> resolveIssue({
    required String organizationId,
    required String planId,
    required String versionId,
    required String issueId,
    required String resolution,
    required String note,
    List<PlanCitation> citations = const [],
  }) => _call('resolveSafetyPlanIssue', {
    ..._version(organizationId, planId, versionId),
    'issueId': issueId,
    'resolution': resolution,
    'note': note,
    'citations': [for (final c in citations) c.toJson()],
  });

  /// The Safety Officer's decision on one advisory note, in their own words.
  Future<void> decideNote({
    required String organizationId,
    required String planId,
    required String versionId,
    required String proposalId,
    required String decision,
  }) => _call('decideSafetyPlanAdvisoryNote', {
    ..._version(organizationId, planId, versionId),
    'proposalId': proposalId,
    'decision': decision,
  });

  Future<void> submitForReview(String org, String plan, String version) =>
      _call('submitSafetyPlanForReview', _version(org, plan, version));

  /// The Safety Officer starts the review of a draft the Admin has not
  /// submitted (same checks as the Admin's submit).
  Future<void> startReview(String org, String plan, String version) =>
      _call('startSafetyPlanReview', _version(org, plan, version));

  Future<void> returnToAdmin(
    String org,
    String plan,
    String version,
    String reason,
  ) => _call('returnSafetyPlanToAdmin', {
    ..._version(org, plan, version),
    'reason': reason,
  });

  /// Safety Officer: verifies every remaining unverified item after
  /// confirming they were checked against their cited pages. Returns how
  /// many were verified and how many were skipped (never their own).
  Future<({int verified, int skipped, String? firstReason})> verifyAll(
    String org,
    String plan,
    String version,
  ) async {
    final m = await _call('verifyAllSafetyPlanItems', {
      ..._version(org, plan, version),
      'confirmChecked': true,
    }, timeout: longJob);
    final skipped = (m['skipped'] as List?) ?? const [];
    return (
      verified: (m['verified'] as num?)?.toInt() ?? 0,
      skipped: (m['skippedCount'] as num?)?.toInt() ?? 0,
      firstReason: skipped.isEmpty
          ? null
          : (skipped.first as Map)['reason'] as String?,
    );
  }

  Future<void> completeReview(String org, String plan, String version) =>
      _call('completeSafetyPlanReview', _version(org, plan, version));

  Future<void> reopen(String org, String plan, String version, String reason) =>
      _call('reopenSafetyPlanVersion', {
        ..._version(org, plan, version),
        'reason': reason,
      });

  Future<void> withdrawVersion(
    String org,
    String plan,
    String version,
    String reason,
  ) => _call('withdrawSafetyPlanVersion', {
    ..._version(org, plan, version),
    'reason': reason,
  });

  Future<void> determineImpact({
    required String organizationId,
    required String planId,
    required String versionId,
    required bool material,
    required List<String> affectedAreas,
    String? note,
  }) => _call('determineSafetyPlanAmendmentImpact', {
    ..._version(organizationId, planId, versionId),
    'materiallyAffectsSafety': material,
    'affectedAreas': affectedAreas,
    'note': ?note,
  });

  /// Publishes; [projectDecision] settles the project of a plan created
  /// from its documents (`{kind: create}` or `{kind: link, projectId}`).
  Future<void> publish(
    String org,
    String plan,
    String version, {
    Map<String, Object?>? projectDecision,
  }) => _call('publishSafetyPlanVersion', {
    ..._version(org, plan, version),
    'projectDecision': ?projectDecision,
  });

  /// The project a first publication would establish from the documents,
  /// with existing projects that look the same.
  Future<PlanProjectIdentity> projectIdentity(
    String org,
    String plan,
    String version,
  ) async => PlanProjectIdentity.fromMap(
    await _call('getPlanProjectIdentity', _version(org, plan, version)),
  );

  Future<PlanVersionSummary> summary(
    String org,
    String plan,
    String version,
  ) async => PlanVersionSummary.fromMap(
    await _call('getSafetyPlanVersionSummary', _version(org, plan, version)),
  );

  Future<List<PlanVersionSummary>> reviewQueue(String organizationId) async {
    final result = await _call('getSafetyPlanReviewQueue', {
      'organizationId': organizationId,
    });
    return [
      for (final entry in (result['entries'] as List?) ?? const [])
        if (entry is Map) PlanVersionSummary.fromMap(entry),
    ];
  }

  Future<List<PlanVersionSummary>> publicationQueue(
    String organizationId,
  ) async {
    final result = await _call('getSafetyPlanPublicationQueue', {
      'organizationId': organizationId,
    });
    return [
      for (final entry in (result['entries'] as List?) ?? const [])
        if (entry is Map) PlanVersionSummary.fromMap(entry),
    ];
  }

  // ------------------------------------------------- P6 AI extraction

  /// The version's extraction runs and proposals, and whether extraction
  /// may run at all (the G6/G7 transmission gate). Admin only.
  Future<AiExtractionState> aiExtraction(
    String org,
    String plan,
    String version,
  ) async => AiExtractionState.fromMap(
    await _call('getSafetyPlanAiExtraction', _version(org, plan, version)),
  );

  Future<Map<Object?, Object?>> runGanttExtraction({
    required String organizationId,
    required String planId,
    required String versionId,
  }) async {
    try {
      return await _call('runProjectGanttExtraction', {
        'organizationId': organizationId,
        'planId': planId,
        'versionId': versionId,
        'requestId': List<int>.generate(
          16,
          (_) => Random.secure().nextInt(16),
        ).map((n) => n.toRadixString(16)).join(),
      }, timeout: longJob);
    } on DataException catch (error) {
      final cause = error.cause;
      if (cause is FirebaseFunctionsException &&
          (cause.code == 'internal' || cause.code == 'unknown')) {
        throw DataException(
          'Gantt extraction failed unexpectedly. An administrator can '
          'review the secure server diagnostic.',
          cause: cause,
        );
      }
      rethrow;
    }
  }

  Future<Map<Object?, Object?>> ganttExtraction({
    required String organizationId,
    required String planId,
    required String versionId,
  }) => _call('getProjectGanttExtraction', {
    'organizationId': organizationId,
    'planId': planId,
    'versionId': versionId,
  });

  /// Runs Gemini extraction on the draft's documents. One request id per
  /// press, so a retried call never starts a second run.
  ///
  /// P15: this one callable is pinned to its own Cloud Functions region
  /// ([region], from [AiExtractionState.runRegion]); it is called there and
  /// never in a default region. Without a region nothing is called.
  Future<void> runAiExtraction(
    String org,
    String plan,
    String version, {
    required String? region,
    String? requestId,
  }) async {
    if (region == null || region.isEmpty) {
      throw const DataException(
        'AI extraction is not configured for this deployment.',
      );
    }
    try {
      final result = await _regional(region)
          .httpsCallable(
            'runSafetyPlanAiExtraction',
            options: HttpsCallableOptions(timeout: longJob),
          )
          .call<Map<Object?, Object?>>({
            ..._version(org, plan, version),
            'requestId': requestId ?? newRequestId(),
          });
      if (result.data['status'] == 'failed') {
        throw DataException(
          _extractionFailureMessage(
            result.data['errorCode'] as String?,
            result.data['errorMessage'] as String?,
          ),
        );
      }
    } on FirebaseFunctionsException catch (e) {
      if (e.code == 'internal' || e.code == 'unknown') {
        throw DataException(
          'Gemini extraction failed unexpectedly. An administrator can '
          'review the secure server diagnostic.',
          cause: e,
        );
      }
      throw mapError(e, longJob: true);
    }
  }

  String _extractionFailureMessage(String? code, String? serverMessage) {
    if (serverMessage != null &&
        serverMessage.trim().isNotEmpty &&
        code != 'internal' &&
        code != 'unavailable') {
      return serverMessage;
    }
    return switch (code) {
      'auth' =>
        'Gemini could not authenticate. Ask an administrator to '
            'check the approved extraction identity and Vertex AI access.',
      'regionNotApproved' =>
        'Gemini extraction is blocked by its approved '
            'region configuration. Ask an administrator to check the deployment.',
      'unreadableDocument' =>
        'Gemini could not read this document. Check '
            'the file and upload a clear PDF or image.',
      'rateLimited' => 'Gemini is temporarily rate limited. Try again later.',
      'timeout' || 'network' || 'unavailable' =>
        'Gemini could not complete '
            'the request because the service was unavailable. Try again later.',
      'blocked' =>
        'Gemini declined this document. Review the source file '
            'and ask an administrator to inspect the secure diagnostic.',
      'invalidResponse' || 'truncated' =>
        'Gemini returned an incomplete '
            'extraction response. Try a smaller document or ask an administrator '
            'to inspect the secure diagnostic.',
      _ =>
        'Gemini extraction failed unexpectedly. An administrator can '
            'review the secure server diagnostic.',
    };
  }

  /// The Functions client for [region] (the injected client in tests).
  FirebaseFunctions _regional(String region) {
    if (_injected != null) return _injected;
    if (Firebase.apps.isEmpty) {
      throw const DataException(
        'Cannot reach the safety service right now. Please try again.',
      );
    }
    final functions = FirebaseFunctions.instanceFor(region: region);
    if (FirebaseTarget.useEmulators) {
      functions.useFunctionsEmulator(
        FirebaseTarget.emulatorHost,
        FirebaseTarget.functionsPort,
      );
    }
    return functions;
  }

  /// Adopts a proposal as an ordinary unverified item (or, for a finding,
  /// an open issue). [fields], [sourceText] and [parentItemId] are the
  /// Admin's corrections and choices; absent means "as proposed".
  /// Admin: adopts every undecided proposal as proposed (same rules as
  /// one by one). Returns how many were adopted and skipped, the first
  /// skip reason, and every skipped proposal id + reason (the server
  /// caps the list) so the panel can report partial success honestly.
  /// With [submit] the server also hands the package to the Safety Officer
  /// in the same call, when the site is in the draft.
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
    final m = await _call('adoptAllSafetyPlanAiProposals', {
      ..._version(org, plan, version),
      'type': ?type,
      if (submit) 'submit': true,
    }, timeout: longJob);
    final skipped = (m['skipped'] as List?) ?? const [];
    return (
      adopted: (m['adopted'] as num?)?.toInt() ?? 0,
      skipped: (m['skippedCount'] as num?)?.toInt() ?? 0,
      firstReason: skipped.isEmpty
          ? null
          : (skipped.first as Map)['reason'] as String?,
      skippedDetails: [
        for (final s in skipped)
          if (s is Map && s['proposalId'] is String)
            (
              proposalId: s['proposalId'] as String,
              reason: s['reason'] as String?,
            ),
      ],
      submitted: m['submitted'] == true,
    );
  }

  Future<void> adoptAiProposal({
    required String organizationId,
    required String planId,
    required String versionId,
    required String proposalId,
    Map<String, String>? fields,
    String? sourceText,
    String? parentItemId,
  }) => _call('adoptSafetyPlanAiProposal', {
    ..._version(organizationId, planId, versionId),
    'proposalId': proposalId,
    'fields': ?fields,
    'sourceText': ?sourceText,
    'parentItemId': ?parentItemId,
  });

  /// Rejects a proposal, with an optional reason.
  Future<void> rejectAiProposal({
    required String organizationId,
    required String planId,
    required String versionId,
    required String proposalId,
    String? reason,
  }) => _call('rejectSafetyPlanAiProposal', {
    ..._version(organizationId, planId, versionId),
    'proposalId': proposalId,
    'reason': ?reason,
  });

  /// Defers a proposal (a reason is required); it stays undecided.
  Future<void> deferAiProposal({
    required String organizationId,
    required String planId,
    required String versionId,
    required String proposalId,
    required String reason,
  }) => _call('deferSafetyPlanAiProposal', {
    ..._version(organizationId, planId, versionId),
    'proposalId': proposalId,
    'reason': reason,
  });

  /// A fresh request id (8–64 of [A-Za-z0-9_-]).
  static String newRequestId() {
    final r = Random.secure();
    return 'x${DateTime.now().microsecondsSinceEpoch}-'
        '${List.generate(8, (_) => r.nextInt(256).toRadixString(16).padLeft(2, '0')).join()}';
  }
}
