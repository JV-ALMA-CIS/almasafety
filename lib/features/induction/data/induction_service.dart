import 'dart:typed_data';

import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_storage/firebase_storage.dart';

import '../../../core/errors/app_exception.dart';
import '../../../core/services/pin_login_service.dart';
import '../../organizations/data/organization_admin_service.dart';
import '../domain/induction_models.dart';

/// UPGRADE PHASE 3b — client for the Phase 3a induction callables
/// (`functions/src/induction_callable.ts`). Every permission, scope and
/// workflow rule is enforced there; this only calls them.
///
/// Induction writes are never queued offline: an acknowledgement must be
/// the person's own, made while the server can confirm it.
class InductionService {
  InductionService({FirebaseFunctions? functions}) : _injected = functions;

  final FirebaseFunctions? _injected;

  FirebaseFunctions _require() {
    if (_injected != null) return _injected;
    if (Firebase.apps.isEmpty) {
      throw const NetworkException(
        'Cannot reach the safety service right now. Please try again.',
      );
    }
    return FirebaseFunctions.instance;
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
      final pinProblem = PinLoginService.confirmationProblem(e);
      if (pinProblem != null) throw pinProblem;
      // A fresh sign-in is needed (shared device): keep the
      // server's reason instead of a generic permission refusal.
      if (e.code == 'unauthenticated') {
        throw AuthException(
          e.message ?? 'Please sign in again, then try once more.',
          cause: e,
        );
      }
      throw OrganizationAdminService.mapCallableError(e);
    }
  }

  // ------------------------------------------------------------- content

  Future<InductionProgramme> getProgramme({
    required String organizationId,
    required String projectId,
  }) async => InductionProgramme.fromMap(
    await _call('getInductionProgramme', {
      'organizationId': organizationId,
      'projectId': projectId,
    }),
  );

  /// Admin or Safety Officer: creates a draft ([versionId] null) or
  /// changes one. The Safety Officer leads induction per project.
  Future<void> saveDraft({
    required String organizationId,
    required String projectId,
    String? versionId,
    required InductionContent content,
  }) => _call('saveInductionDraft', {
    'organizationId': organizationId,
    'projectId': projectId,
    'versionId': ?versionId,
    'content': content.toMap(),
  });

  /// Safety Officer: edits the Kiswahili; the version returns to the Admin.
  Future<void> editKiswahili({
    required String organizationId,
    required String projectId,
    required String versionId,
    required InductionLanguageContent sw,
  }) => _call('editInductionKiswahili', {
    'organizationId': organizationId,
    'projectId': projectId,
    'versionId': versionId,
    'sw': sw.toMap(),
  });

  /// Admin or Safety Officer: records the AI language-quality check of
  /// exactly [contentHash].
  Future<void> recordLanguageCheck({
    required String organizationId,
    required String projectId,
    required String versionId,
    required String contentHash,
    required String checkedOn,
    required List<LanguageCheckFinding> findings,
  }) => _call('recordInductionLanguageCheck', {
    'organizationId': organizationId,
    'projectId': projectId,
    'versionId': versionId,
    'check': {
      'result': findings.isEmpty ? 'noIssuesFound' : 'issuesFlagged',
      'areasChecked': languageCheckAreas,
      'findings': [for (final f in findings) f.toMap()],
      'checkedOn': checkedOn,
      'contentHash': contentHash,
    },
  });

  Future<void> adopt({
    required String organizationId,
    required String projectId,
    required String versionId,
  }) => _call('adoptInductionVersion', {
    'organizationId': organizationId,
    'projectId': projectId,
    'versionId': versionId,
  });

  Future<void> returnToAdmin({
    required String organizationId,
    required String projectId,
    required String versionId,
    required String reason,
  }) => _call('returnInductionVersion', {
    'organizationId': organizationId,
    'projectId': projectId,
    'versionId': versionId,
    'reason': reason,
  });

  Future<void> verify({
    required String organizationId,
    required String projectId,
    required String versionId,
  }) => _call('verifyInductionVersion', {
    'organizationId': organizationId,
    'projectId': projectId,
    'versionId': versionId,
    'safetyMeaningVerified': true,
  });

  Future<void> publish({
    required String organizationId,
    required String projectId,
    required String versionId,
  }) => _call('publishInductionVersion', {
    'organizationId': organizationId,
    'projectId': projectId,
    'versionId': versionId,
  });

  // ------------------------------------------------------------ register

  Future<InductionRegister> getRegister({
    required String organizationId,
    required String projectId,
  }) async => InductionRegister.fromMap(
    await _call('getInductionRegister', {
      'organizationId': organizationId,
      'projectId': projectId,
    }),
  );

  Future<void> signOff({
    required String organizationId,
    required String projectId,
    required List<String> workerUids,
  }) => _call('signOffAwaitingWorkers', {
    'organizationId': organizationId,
    'projectId': projectId,
    'workerUids': workerUids,
  });

  /// Returns the new session's id.
  Future<String> startSession({
    required String organizationId,
    required String projectId,
    required List<String> workerUids,
    String? assistingForemanUid,
  }) async {
    final result = await _call('startInductionSession', {
      'organizationId': organizationId,
      'projectId': projectId,
      'workerUids': workerUids,
      'assistingForemanUid': ?assistingForemanUid,
    });
    return result['sessionId'] as String? ?? '';
  }

  Future<void> closeSession({
    required String organizationId,
    required String sessionId,
  }) => _call('closeInductionSession', {
    'organizationId': organizationId,
    'sessionId': sessionId,
  });

  /// Foreman: the OPEN sessions recorded with this Foreman as the
  /// assisting Foreman. The server enforces the role, active membership
  /// and project/site scope; nothing else is listed.
  Future<List<InductionSessionSummary>> getAssistedSessions({
    required String organizationId,
  }) async {
    final result = await _call('getForemanAssistedInductionSessions', {
      'organizationId': organizationId,
    });
    final sessions = result['sessions'];
    return [
      if (sessions is List)
        for (final s in sessions.whereType<Map<Object?, Object?>>())
          InductionSessionSummary.fromMap(s),
    ];
  }

  // ------------------------------------------------------- acknowledgement

  Map<String, bool> get _allConfirmed => {
    for (final key in inductionStatementKeys) key: true,
  };

  /// The signed-in person's OWN acknowledgement.
  Future<void> acknowledge({
    required String organizationId,
    required String sessionId,
    required InductionAckMethod method,
  }) => _call('acknowledgeInduction', {
    'organizationId': organizationId,
    'sessionId': sessionId,
    'method': method.name,
    'answers': _allConfirmed,
  });

  /// ASSISTED, on the conductor's device: [workerPin] is the
  /// worker's own PIN.
  Future<void> acknowledgeAssisted({
    required String organizationId,
    required String sessionId,
    required String workerUid,
    required String workerPin,
  }) => _call('recordAssistedInductionAcknowledgement', {
    'organizationId': organizationId,
    'sessionId': sessionId,
    'workerUid': workerUid,
    'workerPin': workerPin,
    'answers': _allConfirmed,
  });

  Future<List<MyProjectInduction>> getMine({
    required String organizationId,
  }) async {
    final result = await _call('getMyInduction', {
      'organizationId': organizationId,
    });
    final projects = result['projects'];
    return [
      if (projects is List)
        for (final p in projects.whereType<Map<Object?, Object?>>())
          MyProjectInduction.fromMap(p),
    ];
  }

  // -------------------------------------------------------------- evidence

  /// Uploads one evidence file into the session's Storage folder and
  /// returns its verified metadata path for [attachEvidence]. The
  /// server re-checks the bucket before recording anything.
  Future<InductionEvidence> uploadEvidenceFile({
    required String organizationId,
    required String sessionId,
    required String fileName,
    required Uint8List bytes,
    required String contentType,
    required String kind,
  }) async {
    final safeName = fileName.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
    final path =
        'organizations/$organizationId/induction_sessions/$sessionId/$safeName';
    try {
      await FirebaseStorage.instance
          .ref(path)
          .putData(bytes, SettableMetadata(contentType: contentType));
    } on Object catch (e) {
      throw DataException('Failed to upload the evidence file.', cause: e);
    }
    return InductionEvidence(
      path: path,
      fileName: safeName,
      kind: kind,
      contentType: contentType,
      sizeBytes: bytes.length,
    );
  }

  /// A short-lived download URL for a stored evidence [path], so the
  /// legal-record documents (Safety Plan, signed forms) can be opened
  /// from the register. Storage rules still gate the read.
  Future<String> evidenceDownloadUrl(String path) async {
    try {
      return await FirebaseStorage.instance.ref(path).getDownloadURL();
    } on Object catch (e) {
      throw DataException('Failed to open the evidence file.', cause: e);
    }
  }

  /// Attaches already-uploaded [files] to a session (the project's
  /// Safety Plan, discussion record, signed acknowledgement/consent
  /// forms). The conductor (Safety Officer or Site Manager) only.
  Future<void> attachEvidence({
    required String organizationId,
    required String sessionId,
    required List<InductionEvidence> files,
  }) => _call('attachInductionEvidence', {
    'organizationId': organizationId,
    'sessionId': sessionId,
    'attachments': [
      for (final f in files)
        {
          'fileName': f.fileName,
          'path': f.path,
          'kind': f.kind,
          'contentType': f.contentType,
          'sizeBytes': f.sizeBytes,
        },
    ],
  });
}
