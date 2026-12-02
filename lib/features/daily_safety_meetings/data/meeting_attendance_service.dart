import '../../../core/offline/outbox.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_core/firebase_core.dart';
import '../../../core/errors/app_exception.dart';
import '../../organizations/data/organization_admin_service.dart';

/// Client for the `recordMeetingAttendance` callable in
/// `functions/src/daily_safety_meeting_callable.ts`.
///
/// Mirrors [DailySafetyMeetingService]: resolves [FirebaseFunctions.instance]
/// lazily so it can be constructed before `Firebase.initializeApp()` has
/// run — e.g. in widget tests. This callable does not accept a `recordedBy`
/// argument: the server derives the acting foreman from `request.auth.uid`,
/// mirroring every other write surface in this feature.
class MeetingAttendanceService {
  MeetingAttendanceService({FirebaseFunctions? functions, this._outbox})
    : _injected = functions;

  final FirebaseFunctions? _injected;
  final Outbox? _outbox;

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

  /// Records or updates [workerId]'s attendance status on [meetingId] within
  /// [organizationId]. The server re-validates the caller is the meeting's
  /// own foreman, that [workerId] belongs to the meeting's own site, and
  /// that [workerId] is not the caller themself — nothing here is trusted
  /// from the client alone.
  ///
  /// [briefedInPerson] marks a worker present even though today's lessons
  /// are not complete, recording that the Foreman briefed them face to
  /// face; the server ignores it when nothing is outstanding.
  ///
  /// With no signal the mark is saved on this phone (throwing
  /// [SavedOfflineException]) and sent when the connection comes back;
  /// sending the same mark twice just records it again.
  Future<void> recordMeetingAttendance({
    required String organizationId,
    required String meetingId,
    required String workerId,
    required String status,
    bool briefedInPerson = false,
    String? note,
    String? basisStatus,
  }) async {
    try {
      await (_outbox ?? Outbox.instance).send(
        callable: 'recordMeetingAttendance',
        data: {
          'organizationId': organizationId,
          'meetingId': meetingId,
          'workerId': workerId,
          'status': status,
          if (briefedInPerson) 'briefedInPerson': true,
          'note': ?note,
          // What this phone showed before the change ("none" for no
          // record): a mark changed meanwhile elsewhere is refused, never
          // silently overwritten.
          'basisStatus': ?basisStatus,
        },
        label: 'Meeting attendance',
        caller: (name, data) async =>
            (await _require().httpsCallable(name).call<Object?>(data)).data,
      );
    } on FirebaseFunctionsException catch (e) {
      throw OrganizationAdminService.mapCallableError(e);
    }
  }
}
