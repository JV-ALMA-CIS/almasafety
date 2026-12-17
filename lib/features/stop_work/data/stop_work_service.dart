import 'dart:math';

import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_core/firebase_core.dart';

import '../../../core/errors/app_exception.dart';
import '../../../core/offline/outbox.dart';
import '../../organizations/data/organization_admin_service.dart';
import '../domain/stop_work_event.dart';

/// Client for `functions/src/stop_work_callable.ts`. The server decides who
/// may do what: anyone on site records a stop (crews at their own sites), the
/// site's Foremen, the Site Manager and Safety Officers record what happened
/// and the headcount, and only a Safety Officer authorises work to resume.
class StopWorkService {
  StopWorkService({this._functions, Outbox? outbox})
    : _outbox = outbox ?? Outbox.instance;

  final FirebaseFunctions? _functions;
  final Outbox _outbox;

  /// A new id for one stop. Sending the same one twice records one stop, so
  /// a form keeps its id across retries.
  static String newSubmissionId() {
    const chars = 'abcdefghijklmnopqrstuvwxyz0123456789';
    final random = Random.secure();
    return [
      for (var i = 0; i < 24; i++) chars[random.nextInt(chars.length)],
    ].join();
  }

  /// Records a stop. With no signal it waits on this phone and
  /// [SavedOfflineException] is thrown. Pass [calledByName] and [calledBy]
  /// when someone else called the stop.
  Future<void> record({
    required String organizationId,
    required String siteId,
    required String submissionId,
    required String description,
    required StopWorkSeverity severity,
    String? baselineActivityItemId,
    String? location,
    String? calledByName,
    StopWorkCaller? calledBy,
    String? calledByOrganization,
  }) => _send('Stop Work', {
    'organizationId': organizationId,
    'siteId': siteId,
    'clientSubmissionId': submissionId,
    'description': description,
    'severity': severity.name,
    'baselineActivityItemId': ?baselineActivityItemId,
    'location': ?location,
    if (calledBy != null && calledByName != null)
      'reportedBy': {
        'name': calledByName,
        'relationship': calledBy.name,
        'organizationName': ?calledByOrganization,
      },
  });

  /// Raises an emergency: everyone on the site is alerted at once and the
  /// whole site is stopped. [raisedAt] lets a late alert (no signal) say
  /// when it was raised. Throws [SavedOfflineException] like [record].
  Future<void> raiseEmergency({
    required String organizationId,
    required String siteId,
    required String submissionId,
    required EmergencyKind kind,
    required DateTime raisedAt,
    String? details,
  }) => _send('EMERGENCY', {
    'organizationId': organizationId,
    'siteId': siteId,
    'clientSubmissionId': submissionId,
    'emergencyKind': kind.name,
    'raisedAt': raisedAt.toUtc().toIso8601String(),
    'description': ?details,
  });

  Future<void> _send(String label, Map<String, Object?> data) async {
    try {
      await _outbox.send(
        callable: 'recordStopWork',
        label: label,
        data: data,
        caller: _functions == null
            ? null
            : (name, data) async =>
                  (await _functions.httpsCallable(name).call<Object?>(data))
                      .data,
      );
    } on FirebaseFunctionsException catch (e) {
      throw OrganizationAdminService.mapCallableError(e);
    }
  }

  /// Records what happened; the latest answer replaces the one before.
  Future<void> recordEmergency({
    required String organizationId,
    required String stopWorkId,
    required StopWorkEmergency emergency,
  }) => _call('recordStopWorkEmergency', {
    'organizationId': organizationId,
    'stopWorkId': stopWorkId,
    'danger': emergency.danger,
    'actions': [for (final action in emergency.actions) action.name],
    'hurtCount': emergency.hurtCount,
    'hospitalCount': emergency.hospitalCount,
    'hospital': ?emergency.hospital,
    'note': ?emergency.note,
  });

  /// Records a headcount: the caller's own crew for a Foreman, the whole
  /// site for the Site Manager or a Safety Officer.
  Future<void> recordHeadcount({
    required String organizationId,
    required String stopWorkId,
    required int expected,
    required int accounted,
    String? note,
  }) => _call('recordStopWorkHeadcount', {
    'organizationId': organizationId,
    'stopWorkId': stopWorkId,
    'expected': expected,
    'accounted': accounted,
    'note': ?note,
  });

  /// Makes [correctiveActionId] one that must be verified before resuming.
  Future<void> linkAction({
    required String organizationId,
    required String stopWorkId,
    required String correctiveActionId,
  }) => _call('linkStopWorkBlockingAction', {
    'organizationId': organizationId,
    'stopWorkId': stopWorkId,
    'correctiveActionId': correctiveActionId,
  });

  /// Safety Officer: removes an action linked in error, with the [reason].
  Future<void> unlinkAction({
    required String organizationId,
    required String stopWorkId,
    required String correctiveActionId,
    required String reason,
  }) => _call('unlinkStopWorkBlockingAction', {
    'organizationId': organizationId,
    'stopWorkId': stopWorkId,
    'correctiveActionId': correctiveActionId,
    'reason': reason,
  });

  /// Safety Officer: authorises work to resume. Refused by the server while
  /// any linked action is not completed. Deliberately never queued offline.
  Future<void> authorizeResumption({
    required String organizationId,
    required String stopWorkId,
    required String note,
  }) => _call('authorizeStopWorkResumption', {
    'organizationId': organizationId,
    'stopWorkId': stopWorkId,
    'resumptionNote': note,
  });

  Future<void> _call(String name, Map<String, Object?> data) async {
    final functions =
        _functions ??
        (Firebase.apps.isEmpty ? null : FirebaseFunctions.instance);
    if (functions == null) {
      throw const DataException(
        'Cannot reach the safety service right now. Please try again.',
      );
    }
    try {
      await functions.httpsCallable(name).call<Object?>(data);
    } on FirebaseFunctionsException catch (e) {
      throw OrganizationAdminService.mapCallableError(e);
    }
  }
}
