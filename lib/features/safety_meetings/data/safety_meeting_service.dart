import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_storage/firebase_storage.dart';
import '../../../core/errors/app_exception.dart';
import '../../organizations/data/organization_admin_service.dart';
import '../domain/safety_meeting.dart';

/// Client for `functions/src/safety_meeting_callable.ts`.
class SafetyMeetingService {
  SafetyMeetingService({
    FirebaseFunctions? functions,
    this._firestore,
    this._storage,
  }) : _injected = functions;

  final FirebaseFunctions? _injected;
  final FirebaseFirestore? _firestore;
  final FirebaseStorage? _storage;

  FirebaseFunctions _require() {
    final injected = _injected;
    if (injected != null) return injected;
    if (Firebase.apps.isEmpty) {
      throw const DataException(
        'Cannot reach the safety service right now. Please try again.',
      );
    }
    return FirebaseFunctions.instance;
  }

  /// Pre-allocates a meeting id so attachments/signatures can be
  /// uploaded into `organizations/{org}/safety_meetings/{id}/...`
  /// before recording. Returns '' when no Firebase app is available
  /// (tests) — the callable then allocates the id itself.
  String allocateMeetingId(String organizationId) {
    final firestore = _firestore;
    if (firestore != null) {
      return firestore
          .collection('organizations/$organizationId/safety_meetings')
          .doc()
          .id;
    }
    if (Firebase.apps.isEmpty) return '';
    return FirebaseFirestore.instance
        .collection('organizations/$organizationId/safety_meetings')
        .doc()
        .id;
  }

  /// Uploads one attachment/signature file to this meeting's folder
  /// and returns its verified metadata for [record]. The callable
  /// re-checks the object in the bucket before recording it.
  Future<SafetyMeetingAttachment> uploadMeetingAttachment({
    required String organizationId,
    required String meetingId,
    required String fileName,
    required Uint8List bytes,
    required String contentType,
    String kind = 'document',
    String? attendeeName,
    String? attendeeUid,
  }) async {
    try {
      final storage = _storage ?? FirebaseStorage.instance;
      final safeName = fileName
          .replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_')
          .replaceAll(RegExp(r'_+'), '_');
      final storedName =
          '${DateTime.now().microsecondsSinceEpoch}-$safeName';
      final ref = storage
          .ref('organizations/$organizationId/safety_meetings/$meetingId')
          .child(storedName);
      await ref.putData(
        bytes,
        SettableMetadata(contentType: contentType),
      );
      return SafetyMeetingAttachment(
        fileName: storedName,
        path: ref.fullPath,
        contentType: contentType,
        sizeBytes: bytes.length,
        kind: kind,
        attendeeName: attendeeName,
        attendeeUid: attendeeUid,
      );
    } on Object catch (e) {
      throw DataException('Failed to upload the attachment.', cause: e);
    }
  }

  /// Records a meeting that has taken place; returns its id. [siteId] is
  /// null only for a monthly supervisory meeting covering every site.
  /// [subjects] are the recorder's own subjects (title + sub-points);
  /// [meetingId] is the pre-allocated id [uploadMeetingAttachment]
  /// uploaded into, when attachments were attached.
  Future<String> record({
    required String organizationId,
    required SafetyMeetingKind kind,
    required String? siteId,
    required DateTime date,
    required List<SafetyMeetingSubject> subjects,
    required List<String> topics,
    required List<String> attendeeUids,
    List<String> otherAttendees = const [],
    List<String> concerns = const [],
    String? notes,
    SafetyMeetingMinutes? minutes,
    String? meetingId,
    List<SafetyMeetingAttachment> attachments = const [],
  }) async {
    try {
      final result = await _require()
          .httpsCallable('recordSafetyMeeting')
          .call<Map<Object?, Object?>>({
            'organizationId': organizationId,
            'kind': kind.id,
            'siteId': siteId,
            'date': meetingDateId(date),
            'subjects': [for (final s in subjects) s.toMap()],
            'topics': topics,
            'attendeeUids': attendeeUids,
            'otherAttendees': otherAttendees,
            'concerns': concerns,
            'notes': ?notes,
            if (minutes != null && !minutes.isEmpty)
              'minutes': minutes.toMap(),
            if (meetingId != null && meetingId.isNotEmpty)
              'meetingId': meetingId,
            if (attachments.isNotEmpty)
              'attachments': [for (final a in attachments) a.toMap()],
          });
      return result.data['id'] as String? ?? '';
    } on FirebaseFunctionsException catch (e) {
      throw OrganizationAdminService.mapCallableError(e);
    }
  }
}
