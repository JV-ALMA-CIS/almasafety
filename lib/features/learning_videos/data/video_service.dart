import 'dart:convert';
import 'dart:typed_data';

import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';

import '../../../core/config/firebase_target.dart';
import '../../../core/errors/app_exception.dart';
import '../../../core/offline/outbox.dart';
import '../../organizations/data/organization_admin_service.dart';
import '../../safety_plans/data/safety_plan_service.dart'
    show base64Chunks, sha256Hex;
import '../domain/video_models.dart';

/// Thin client for the R4 video and learning callables. It holds NO
/// rules: every check (who may prepare, decide, publish, watch or
/// acknowledge; what counts as watched; when a briefing is met) is made by
/// `functions/src/video_callable.ts`, whose refusals are shown as they are.
///
/// Files never touch Cloud Storage from the app (D2 Revision 5): uploads
/// and playback go through chunked callables, and no URL is ever issued.
class VideoService {
  VideoService({FirebaseFunctions? functions, Outbox? outbox})
    : _injected = functions,
      _outboxOverride = outbox;

  final FirebaseFunctions? _injected;
  final Outbox? _outboxOverride;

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

  /// Sends through the offline outbox: saved on this phone (throwing
  /// [SavedOfflineException]) when there is no signal.
  Future<Object?> _sendOffline(
    String name,
    Map<String, Object?> data,
    String label,
  ) async {
    try {
      return await (_outboxOverride ?? Outbox.instance).send(
        callable: name,
        data: data,
        label: label,
        caller: (callable, payload) async =>
            (await _require().httpsCallable(callable).call<Object?>(payload))
                .data,
      );
    } on FirebaseFunctionsException catch (e) {
      throw OrganizationAdminService.mapCallableError(e);
    }
  }

  // ------------------------------------------------------------ content

  Future<VideoWorkspace> workspace(String org, String siteId) async =>
      VideoWorkspace.fromMap(
        await _call('getVideoWorkspace', {
          'organizationId': org,
          'siteId': siteId,
        }),
      );

  Future<VideoDetail> detail(String org, String videoId) async =>
      VideoDetail.fromMap(
        await _call('getVideoDetail', {
          'organizationId': org,
          'videoId': videoId,
        }),
      );

  /// Adds a video to the library before any plan is published (title
  /// only); its draft takes a file or a YouTube link. Returns its id.
  Future<({String videoId, String versionId})> createLibraryVideo(
    String org,
    String title,
  ) async {
    final m = await _call('createLibraryVideo', {
      'organizationId': org,
      'title': title,
    });
    return (
      videoId: m['videoId']! as String,
      versionId: m['versionId']! as String,
    );
  }

  /// The published videos the signed-in account may watch.
  Future<List<PublishedVideo>> publishedVideos(String org) async {
    final m = await _call('getPublishedVideos', {'organizationId': org});
    return [
      for (final v in (m['videos'] as List?) ?? const [])
        if (v is Map) PublishedVideo.fromMap(v),
    ];
  }

  /// The library videos not yet linked to adopted activities.
  Future<List<VideoSummary>> library(String org) async {
    final m = await _call('getVideoLibrary', {'organizationId': org});
    return [
      for (final v in (m['videos'] as List?) ?? const [])
        if (v is Map) VideoSummary.fromMap(v),
    ];
  }

  /// Links a library video to adopted activities of [siteId].
  Future<void> linkToActivities(
    String org,
    String videoId,
    String siteId,
    List<String> activityItemIds,
  ) => _call('linkVideoToActivities', {
    'organizationId': org,
    'videoId': videoId,
    'siteId': siteId,
    'activityItemIds': activityItemIds,
  });

  Future<String> createVideo(
    String org,
    String siteId,
    String title,
    List<String> activityItemIds,
  ) async =>
      (await _call('createVideo', {
            'organizationId': org,
            'siteId': siteId,
            'title': title,
            'activityItemIds': activityItemIds,
          }))['videoId']!
          as String;

  Future<void> createVersion(String org, String videoId) =>
      _call('createVideoVersion', {'organizationId': org, 'videoId': videoId});

  /// Uploads one language file of a draft version in chunks.
  Future<void> uploadFile({
    required String organizationId,
    required String videoId,
    required String versionId,
    required String language,
    required String fileName,
    required String contentType,
    required Uint8List bytes,
    required int durationSeconds,
    void Function(double progress)? onProgress,
  }) async {
    final start = await _call('startVideoUpload', {
      'organizationId': organizationId,
      'videoId': videoId,
      'versionId': versionId,
      'language': language,
      'fileName': fileName,
      'contentType': contentType,
      'sha256': sha256Hex(bytes),
      'sizeBytes': bytes.length,
      'durationSeconds': durationSeconds,
    });
    final sessionId = start['sessionId']! as String;
    final chunks = base64Chunks(bytes, (start['chunkBytes']! as num).toInt());
    for (var i = 0; i < chunks.length; i++) {
      await _call('uploadVideoChunk', {
        'organizationId': organizationId,
        'sessionId': sessionId,
        'index': i,
        'data': chunks[i],
      });
      onProgress?.call((i + 1) / chunks.length);
    }
    await _call('completeVideoUpload', {
      'organizationId': organizationId,
      'sessionId': sessionId,
    });
  }

  /// A DRAFT version's description and learning objectives.
  Future<void> setVersionDetails({
    required String organizationId,
    required String videoId,
    required String versionId,
    required String description,
    required List<String> learningObjectives,
  }) => _call('setVideoVersionDetails', {
    'organizationId': organizationId,
    'videoId': videoId,
    'versionId': versionId,
    'description': description,
    'learningObjectives': learningObjectives,
  });

  Future<void> archive(String org, String videoId, String reason) => _call(
    'archiveVideo',
    {'organizationId': org, 'videoId': videoId, 'reason': reason},
  );

  Future<void> restore(String org, String videoId, String reason) => _call(
    'restoreVideo',
    {'organizationId': org, 'videoId': videoId, 'reason': reason},
  );

  /// Upcoming scheduled activities without suitable published learning.
  Future<List<PreparationItem>> preparationQueue(String org) async {
    final m = await _call('getVideoPreparationQueue', {'organizationId': org});
    return [
      for (final i in (m['items'] as List?) ?? const [])
        if (i is Map) PreparationItem.fromMap(i),
    ];
  }

  Future<void> submitForReview(String org, String videoId, String versionId) =>
      _call('submitVideoForReview', {
        'organizationId': org,
        'videoId': videoId,
        'versionId': versionId,
      });

  /// Records the Admin's formal decision after the in-person review.
  Future<void> recordDecision({
    required String organizationId,
    required String videoId,
    required String versionId,
    required int versionNumber,
    required bool approve,
    required String reviewerName,
    required String capacity,
    required DateTime reviewedAt,
    String? rejectionReason,
    String? note,
  }) => _call('recordVideoDecision', {
    'organizationId': organizationId,
    'videoId': videoId,
    'versionId': versionId,
    'versionNumber': versionNumber,
    'decision': approve ? 'approved' : 'rejected',
    'inPersonReview': {
      'reviewerName': reviewerName,
      'capacity': capacity,
      'reviewedAt': isoWithOffset(reviewedAt),
    },
    'rejectionReason': ?rejectionReason,
    'note': ?note,
  });

  Future<void> publish(String org, String videoId, String versionId) => _call(
    'publishVideoVersion',
    {'organizationId': org, 'videoId': videoId, 'versionId': versionId},
  );

  Future<void> approveSharedWorkTypes(
    String org,
    String videoId,
    String versionId,
  ) => _call('approveVideoSharedWorkTypes', {
    'organizationId': org,
    'videoId': videoId,
    'versionId': versionId,
  });

  Future<void> withdraw(
    String org,
    String videoId,
    String versionId,
    String reason,
  ) => _call('withdrawVideoVersion', {
    'organizationId': org,
    'videoId': videoId,
    'versionId': versionId,
    'reason': reason,
  });

  /// Downloads a whole video file through the chunked callable (online
  /// only; kept in memory, never in a shared cache).
  Future<({Uint8List bytes, String contentType})> download({
    required String organizationId,
    required String videoId,
    required String versionId,
    required String language,
    void Function(double progress)? onProgress,
  }) async {
    final out = BytesBuilder(copy: false);
    var offset = 0;
    var contentType = 'video/mp4';
    while (true) {
      final chunk = await _call('readVideoChunk', {
        'organizationId': organizationId,
        'videoId': videoId,
        'versionId': versionId,
        'language': language,
        'offset': offset,
      });
      final bytes = base64Decode(chunk['data']! as String);
      final total = (chunk['totalSize']! as num).toInt();
      contentType = chunk['contentType'] as String? ?? contentType;
      out.add(bytes);
      offset += bytes.length;
      onProgress?.call(total == 0 ? 1 : offset / total);
      if (bytes.isEmpty || offset >= total) break;
    }
    return (bytes: out.takeBytes(), contentType: contentType);
  }

  // ------------------------------------------------------------ learning

  Future<({List<BriefingItem> briefings, List<LearningConcern> concerns})>
  myBriefings(String org) async {
    final m = await _call('getMyBriefings', {'organizationId': org});
    return (
      briefings: [
        for (final b in (m['briefings'] as List?) ?? const [])
          if (b is Map) BriefingItem.fromMap(b),
      ],
      concerns: [
        for (final c in (m['concerns'] as List?) ?? const [])
          if (c is Map) LearningConcern.fromMap(c),
      ],
    );
  }

  Future<CrewBriefings> crewBriefings(String org, String siteId) async =>
      CrewBriefings.fromMap(
        await _call('getCrewBriefings', {
          'organizationId': org,
          'siteId': siteId,
        }),
      );

  /// Records the parts of a video this person played themselves. Saved on
  /// this phone with no signal.
  /// Sets one language of a draft version to a YouTube LINK
  /// (`attachVideoLink`): kept distinct from an uploaded file.
  Future<void> attachLink({
    required String organizationId,
    required String videoId,
    required String versionId,
    required String language,
    required String url,
    required int durationSeconds,
    required bool usagePermitted,
  }) => _call('attachVideoLink', {
    'organizationId': organizationId,
    'videoId': videoId,
    'versionId': versionId,
    'language': language,
    'url': url,
    'durationSeconds': durationSeconds,
    'usagePermitted': usagePermitted,
  });

  /// For a YouTube link nothing can be measured: the person's own explicit
  /// declaration that they watched all of it (recorded as such).
  Future<Object?> declareExternalWatch({
    required String organizationId,
    required String videoId,
    required String versionId,
    required String language,
  }) => _sendOffline('recordVideoPlayback', {
    'organizationId': organizationId,
    'videoId': videoId,
    'versionId': versionId,
    'language': language,
    'declaredFullyWatched': true,
    'capturedAt': isoWithOffset(DateTime.now()),
  }, 'Video watched (declared)');

  Future<void> recordPlayback({
    required String organizationId,
    required String videoId,
    required String versionId,
    required String language,
    required List<List<double>> segments,
  }) => _sendOffline('recordVideoPlayback', {
    'organizationId': organizationId,
    'videoId': videoId,
    'versionId': versionId,
    'language': language,
    'segments': segments,
    'capturedAt': isoWithOffset(DateTime.now()),
  }, 'Video playback');

  static bool _isBriefing(Map<String, Object?> subject) =>
      subject['kind'] == 'alternativeBriefing';

  /// This person's OWN acknowledgement of a video (`acknowledgeLearning`)
  /// or — a SEPARATE record with its own statements — of an in-person
  /// briefing (`acknowledgeAlternativeBriefing`). Saved on this phone with
  /// no signal; resending is harmless.
  Future<void> acknowledge({
    required String organizationId,
    required Map<String, Object?> subject,
    required bool sharedDevice,
    String? question,
  }) {
    final briefing = _isBriefing(subject);
    final statements = briefing ? briefingAckStatements : ackStatements;
    return _sendOffline(
      briefing ? 'acknowledgeAlternativeBriefing' : 'acknowledgeLearning',
      {
        'organizationId': organizationId,
        if (briefing)
          'briefingId': subject['briefingId']
        else
          'subject': subject,
        'answers': {for (final k in statements.keys) k: true},
        'question': ?question,
        'method': sharedDevice ? 'sharedDevice' : 'ownDevice',
        'capturedAt': isoWithOffset(DateTime.now()),
        'clientRequestId':
            '${DateTime.now().microsecondsSinceEpoch}-${subject.hashCode}',
      },
      briefing ? 'Briefing acknowledgement' : 'Video acknowledgement',
    );
  }

  /// Foreman-assisted: the worker confirmed with their own fresh sign-in
  /// ([workerIdToken]). Online only. A video goes to
  /// `recordAssistedLearning`; an in-person briefing to its own
  /// `recordAssistedBriefingAcknowledgement`.
  Future<void> recordAssisted({
    required String organizationId,
    required String workerUid,
    required String workerIdToken,
    required Map<String, Object?> subject,
    List<List<double>>? segments,
    String? question,
  }) {
    final briefing = _isBriefing(subject);
    final statements = briefing ? briefingAckStatements : ackStatements;
    return _call(
      briefing
          ? 'recordAssistedBriefingAcknowledgement'
          : 'recordAssistedLearning',
      {
        'organizationId': organizationId,
        'workerUid': workerUid,
        'workerIdToken': workerIdToken,
        if (briefing)
          'briefingId': subject['briefingId']
        else ...{
          'subject': subject,
          'segments': ?segments,
        },
        'answers': {for (final k in statements.keys) k: true},
        'question': ?question,
        'capturedAt': isoWithOffset(DateTime.now()),
      },
    );
  }

  Future<void> recordAlternativeBriefing({
    required String organizationId,
    required String siteId,
    required String activityItemId,
    required List<String> workerUids,
    required DateTime deliveredAt,
    String? note,
  }) => _call('recordAlternativeBriefing', {
    'organizationId': organizationId,
    'siteId': siteId,
    'activityItemId': activityItemId,
    'workerUids': workerUids,
    'deliveredAt': isoWithOffset(deliveredAt),
    'note': ?note,
  });

  /// Cross-site R4 learning compliance (Safety Officer, Site Manager).
  Future<LearningCompliance> compliance(String org, {String? siteId}) async =>
      LearningCompliance.fromMap(
        await _call('getLearningCompliance', {
          'organizationId': org,
          'siteId': ?siteId,
        }),
      );

  // ------------------------------------------------------------ concerns

  /// Raises a concern; or, with [requestedLanguage], says the video is not
  /// in a language this person understands (`languageUnavailable`).
  Future<void> raiseConcern(
    String org,
    Map<String, Object?> subject,
    String? text, {
    String? requestedLanguage,
  }) => _call('raiseLearningConcern', {
    'organizationId': org,
    'subject': subject,
    'text': ?text,
    if (requestedLanguage != null) ...{
      'kind': 'languageUnavailable',
      'requestedLanguage': requestedLanguage,
    },
  });

  Future<
    ({
      List<LearningConcern> concerns,
      bool canRespond,
      Map<String, String> names,
    })
  >
  concerns(String org) async {
    final m = await _call('listLearningConcerns', {'organizationId': org});
    return (
      concerns: [
        for (final c in (m['concerns'] as List?) ?? const [])
          if (c is Map) LearningConcern.fromMap(c),
      ],
      canRespond: m['canRespond'] == true,
      names: {
        for (final e in ((m['names'] as Map?) ?? const {}).entries)
          if (e.key is String && e.value is String)
            e.key as String: e.value as String,
      },
    );
  }

  Future<void> respondToConcern(String org, String concernId, String text) =>
      _call('respondToLearningConcern', {
        'organizationId': org,
        'concernId': concernId,
        'response': text,
      });
}

/// ISO-8601 with this device's UTC offset, e.g. 2026-11-27T09:30:00+03:00.
String isoWithOffset(DateTime local) {
  final t = local.toLocal();
  final offset = t.timeZoneOffset;
  final sign = offset.isNegative ? '-' : '+';
  final h = offset.inHours.abs().toString().padLeft(2, '0');
  final m = (offset.inMinutes.abs() % 60).toString().padLeft(2, '0');
  String two(int v) => v.toString().padLeft(2, '0');
  return '${t.year.toString().padLeft(4, '0')}-${two(t.month)}-${two(t.day)}'
      'T${two(t.hour)}:${two(t.minute)}:${two(t.second)}$sign$h:$m';
}

/// Lets a WORKER confirm, on a Foreman's device, that they themselves made
/// the acknowledgement: they sign in with their own email and password in
/// a separate, temporary Firebase instance (the Foreman stays signed in),
/// and only the resulting short-lived ID token is sent — the server
/// verifies it. Nothing is stored; the instance is deleted at once.
class WorkerCredentialConfirmer {
  const WorkerCredentialConfirmer();

  /// The worker's uid and a fresh ID token.
  Future<({String uid, String idToken})> confirm(
    String email,
    String password,
  ) => _asWorker(email, password, (app, user) async {
    final token = await user.getIdToken(true);
    if (token == null) {
      throw const DataException('That sign-in could not be confirmed.');
    }
    return (uid: user.uid, idToken: token);
  });

  /// Sets the 4-digit PIN of [workerUid], who signs in here themselves. This
  /// device does not become one they can sign in on.
  Future<void> choosePin({
    required String workerUid,
    required String email,
    required String password,
    required String pin,
  }) => _asWorker(email, password, (app, user) async {
    if (user.uid != workerUid) {
      throw const DataException(
        'That is somebody else\'s account. Use your own email and password.',
      );
    }
    final functions = FirebaseFunctions.instanceFor(app: app);
    if (FirebaseTarget.useEmulators) {
      functions.useFunctionsEmulator(
        FirebaseTarget.emulatorHost,
        FirebaseTarget.functionsPort,
      );
    }
    try {
      await functions.httpsCallable('setLoginPin').call<Object?>({
        'pin': pin,
        'trustDevice': false,
      });
    } on FirebaseFunctionsException catch (e) {
      throw OrganizationAdminService.mapCallableError(e);
    }
  });

  Future<T> _asWorker<T>(
    String email,
    String password,
    Future<T> Function(FirebaseApp app, User user) action,
  ) async {
    final app = await Firebase.initializeApp(
      name: 'worker-confirm-${DateTime.now().microsecondsSinceEpoch}',
      options: Firebase.app().options,
    );
    try {
      final auth = FirebaseAuth.instanceFor(app: app);
      if (FirebaseTarget.useEmulators) {
        await auth.useAuthEmulator(
          FirebaseTarget.emulatorHost,
          FirebaseTarget.authPort,
        );
      }
      final credential = await auth.signInWithEmailAndPassword(
        email: email.trim(),
        password: password,
      );
      final user = credential.user;
      if (user == null) {
        throw const DataException('That sign-in could not be confirmed.');
      }
      try {
        return await action(app, user);
      } finally {
        await auth.signOut();
      }
    } on FirebaseAuthException catch (e) {
      if (e.code == 'network-request-failed') {
        throw NetworkException(
          'Network error. Check your connection and try again.',
          cause: e,
        );
      }
      throw const DataException(
        'That email and password did not work. The worker must sign in '
        'with their own account.',
      );
    } finally {
      await app.delete();
    }
  }
}
