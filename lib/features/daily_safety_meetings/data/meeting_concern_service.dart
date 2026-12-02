import 'dart:math';

import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_core/firebase_core.dart';
import '../../../core/errors/app_exception.dart';
import '../../../core/offline/outbox.dart';
import '../../organizations/data/organization_admin_service.dart';

/// Client for the `addMeetingConcern`/`updateMeetingConcern`/
/// `removeMeetingConcern` callables in
/// `functions/src/daily_safety_meeting_callable.ts`.
///
/// Mirrors [MeetingAttendanceService]: resolves [FirebaseFunctions.instance]
/// lazily so it can be constructed before `Firebase.initializeApp()` has
/// run — e.g. in widget tests. None of these callables accept a
/// `reportedBy` argument: the server derives the acting foreman from
/// `request.auth.uid`, mirroring every other write surface in this feature.
class MeetingConcernService {
  MeetingConcernService({FirebaseFunctions? functions, this._outbox})
    : _injected = functions;

  final FirebaseFunctions? _injected;
  final Outbox? _outbox;

  /// A fresh concern id (8–64 of [A-Za-z0-9_-]) chosen on this phone, so a
  /// concern saved with no signal is stored once when replayed.
  static String newConcernId() {
    final r = Random.secure();
    return 'c${DateTime.now().microsecondsSinceEpoch}'
        '${List.generate(6, (_) => r.nextInt(36).toRadixString(36)).join()}';
  }

  /// Adds a concern through the [Outbox] with an app-chosen id: with no
  /// signal it is kept on this phone (throwing [SavedOfflineException])
  /// and replayed later — stored once; the same id with other content is
  /// refused by the server, never overwritten. Returns the concern id.
  Future<String> addMeetingConcernOffline({
    required String organizationId,
    required String meetingId,
    required String description,
    required String category,
    String? entryId,
    String? concernId,
  }) async {
    final id = concernId ?? newConcernId();
    try {
      await (_outbox ?? Outbox.instance).send(
        callable: 'addMeetingConcern',
        data: {
          'organizationId': organizationId,
          'meetingId': meetingId,
          'concernId': id,
          'description': description,
          'category': category,
          'entryId': ?entryId,
        },
        label: 'Meeting concern',
        caller: (name, data) async =>
            (await _require().httpsCallable(name).call<Object?>(data)).data,
      );
    } on FirebaseFunctionsException catch (e) {
      throw OrganizationAdminService.mapCallableError(e);
    }
    return id;
  }

  FirebaseFunctions? get _functions {
    if (_injected != null) return _injected;
    if (Firebase.apps.isEmpty) return null;
    return FirebaseFunctions.instance;
  }

  FirebaseFunctions _require() {
    final functions = _functions;
    if (functions == null) {
      throw const DataException(
        'Cannot reach the safety service right now. Please try again.',
      );
    }
    return functions;
  }

  /// Adds a new concern to [meetingId] within [organizationId]. The server
  /// re-validates the caller is the meeting's own foreman on an
  /// `inProgress` meeting — nothing here is trusted from the client alone.
  /// Returns the new concern's id.
  Future<String> addMeetingConcern({
    required String organizationId,
    required String meetingId,
    required String description,
    required String category,
    String? entryId,
  }) async {
    final result = await _call<Map<Object?, Object?>>('addMeetingConcern', {
      'organizationId': organizationId,
      'meetingId': meetingId,
      'description': description,
      'category': category,
      'entryId': ?entryId,
    });
    return result['id'] as String? ?? '';
  }

  /// Edits an existing, unsaved-in-the-sense-of-`open` concern's
  /// description and/or category. The server re-checks the same
  /// meeting-own-foreman-and-`inProgress` chain as [addMeetingConcern], plus
  /// that [concernId] actually belongs to [meetingId].
  Future<void> updateMeetingConcern({
    required String organizationId,
    required String meetingId,
    required String concernId,
    String? description,
    String? category,
  }) => _call<Object?>('updateMeetingConcern', {
    'organizationId': organizationId,
    'meetingId': meetingId,
    'concernId': concernId,
    'description': ?description,
    'category': ?category,
  });

  /// Removes a concern from an in-progress meeting before it is completed.
  Future<void> removeMeetingConcern({
    required String organizationId,
    required String meetingId,
    required String concernId,
  }) => _call<Object?>('removeMeetingConcern', {
    'organizationId': organizationId,
    'meetingId': meetingId,
    'concernId': concernId,
  });

  Future<T> _call<T>(String name, [Map<String, Object?>? data]) async {
    try {
      final callable = _require().httpsCallable(name);
      final result = await callable.call<T>(data);
      return result.data;
    } on FirebaseFunctionsException catch (e) {
      throw OrganizationAdminService.mapCallableError(e);
    }
  }
}
