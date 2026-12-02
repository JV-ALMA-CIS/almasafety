import 'dart:math';

import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';

import '../../../core/errors/app_exception.dart';
import '../../../core/offline/outbox.dart';
import '../../organizations/data/organization_admin_service.dart';
import '../domain/field_day.dart';

/// Client for the P5 field-day callables
/// (`functions/src/field_operations_callable.ts`). Holds no rules: who may
/// start, link or record what is decided by the server.
class FieldDayService {
  FieldDayService({FirebaseFunctions? functions, Outbox? outbox})
    : _injected = functions,
      _outboxOverride = outbox;

  final FirebaseFunctions? _injected;
  final Outbox? _outboxOverride;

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

  /// Today's scheduled activities for the signed-in Foreman or Worker.
  Future<FieldDay> myFieldDay(String organizationId) async => FieldDay.fromMap(
    await _call('getMyFieldDay', {'organizationId': organizationId}),
  );

  /// Starts (or extends) the Foreman's schedule-linked meeting for today
  /// at [siteId] covering [entries]. Idempotent; returns the meeting id.
  /// The deterministic id of [foremanUid]'s schedule-linked meeting at
  /// [siteId] on [date] — the server's `scheduledMeetingId`.
  static String meetingIdFor(String siteId, String date, String foremanUid) =>
      'sched-$siteId-$date-$foremanUid';

  /// Today's date on this device (`yyyy-MM-dd`) — the field day the
  /// Foreman means when starting with no signal.
  static String localDay([DateTime? now]) {
    final d = (now ?? DateTime.now()).toLocal();
    String two(int v) => v.toString().padLeft(2, '0');
    return '${d.year.toString().padLeft(4, '0')}-${two(d.month)}-${two(d.day)}';
  }

  /// Starts (or extends) today's schedule-linked meeting. Sent through the
  /// [Outbox] with the day it was started on: with no signal it is kept
  /// on this phone and replayed later — the server records it once (the
  /// id is deterministic) and REFUSES it explicitly if it only arrives on
  /// a later day. Returns the meeting id and whether it is still waiting
  /// on this phone.
  Future<({String id, bool savedOffline})> startScheduledMeeting({
    required String organizationId,
    required String siteId,
    required List<FieldEntry> entries,
    DateTime? now,
  }) async {
    final day = localDay(now);
    // Only to name the meeting while it waits on this phone; the server
    // derives the Foreman from the sign-in, never from the request.
    final uid = Firebase.apps.isEmpty
        ? ''
        : (FirebaseAuth.instance.currentUser?.uid ?? '');
    final id = meetingIdFor(siteId, day, uid);
    try {
      final result = await (_outboxOverride ?? Outbox.instance).send(
        callable: 'startScheduledMeeting',
        data: {
          'organizationId': organizationId,
          'siteId': siteId,
          'forDate': day,
          'entries': [
            for (final e in entries)
              {'scheduleId': e.scheduleId, 'entryId': e.entryId},
          ],
        },
        label: "Start today's meeting",
        caller: (name, data) async =>
            (await _require().httpsCallable(name).call<Object?>(data)).data,
      );
      final serverId = result is Map ? result['id'] as String? : null;
      return (id: serverId ?? id, savedOffline: false);
    } on SavedOfflineException {
      return (id: id, savedOffline: true);
    } on FirebaseFunctionsException catch (e) {
      throw OrganizationAdminService.mapCallableError(e);
    }
  }

  /// Records which plan AHAs were covered with the crew (the whole set).
  Future<void> setAhaCoverage({
    required String organizationId,
    required String meetingId,
    required List<String> ahaItemIds,
  }) => _call('setScheduledMeetingAhaCoverage', {
    'organizationId': organizationId,
    'meetingId': meetingId,
    'ahaItemIds': ahaItemIds,
  });

  /// Records a supplementary briefing (a meeting record — never learning
  /// evidence). Sent through the [Outbox]: with no signal it is kept on
  /// this phone (throwing [SavedOfflineException]) and replayed later with
  /// the same id, so it is stored once.
  Future<void> recordSupplementaryBriefing({
    required String organizationId,
    required String meetingId,
    required String entryId,
    required String topic,
    required List<String> workerUids,
    String? note,
    String? briefingId,
    bool lateArrival = false,
  }) async {
    try {
      await (_outboxOverride ?? Outbox.instance).send(
        callable: 'recordSupplementaryBriefing',
        data: {
          'organizationId': organizationId,
          'meetingId': meetingId,
          'briefingId': briefingId ?? newClientId(),
          'entryId': entryId,
          'topic': topic,
          'note': ?note,
          'workerUids': workerUids,
          if (lateArrival) 'lateArrival': true,
          'capturedAt': DateTime.now().toUtc().toIso8601String(),
        },
        label: 'Supplementary briefing - $topic',
        caller: (name, data) async =>
            (await _require().httpsCallable(name).call<Object?>(data)).data,
      );
    } on FirebaseFunctionsException catch (e) {
      throw OrganizationAdminService.mapCallableError(e);
    }
  }

  /// A fresh client id (8–64 of [A-Za-z0-9_-]).
  static String newClientId() {
    final r = Random.secure();
    return 'b${DateTime.now().microsecondsSinceEpoch}'
        '${List.generate(6, (_) => r.nextInt(36).toRadixString(36)).join()}';
  }
}
