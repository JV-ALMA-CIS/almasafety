import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import '../../../core/errors/app_exception.dart';
import '../../../core/offline/outbox.dart';
import '../../organizations/data/organization_admin_service.dart';

/// Client for the `markNotificationRead`/`markAllNotificationsRead`
/// callables in `functions/src/notification_callable.ts`.
///
/// Mirrors [WorkerLearningService]: neither callable accepts a
/// `recipientUid` argument — the server derives the acting user from
/// `request.auth.uid`, which is the structural guarantee that a user can
/// never mark another user's notification read. There is deliberately no
/// `createNotification` method here: notification creation is a
/// server-side-only helper other Cloud Functions call directly (see
/// `notification_callable.ts`'s header note), not a client-callable
/// surface — a client cannot create a notification at all, satisfying this
/// stage's "client cannot create notifications" requirement structurally
/// rather than by convention.
class NotificationService {
  NotificationService({FirebaseFunctions? functions, Outbox? outbox})
    : _injected = functions,
      _outboxOverride = outbox;

  final FirebaseFunctions? _injected;
  final Outbox? _outboxOverride;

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

  /// Marks the caller's own notification [notificationId] as read.
  Future<void> markNotificationRead({
    required String organizationId,
    required String notificationId,
  }) => _call<Object?>('markNotificationRead', {
    'organizationId': organizationId,
    'notificationId': notificationId,
  });

  /// Marks every one of the caller's own unread notifications within
  /// [organizationId] as read in one call.
  Future<void> markAllNotificationsRead({required String organizationId}) =>
      _call<Object?>('markAllNotificationsRead', {
        'organizationId': organizationId,
      });

  /// UPGRADE PHASE 2: records that the caller has SEEN their own alert
  /// [notificationId]. Only that — it never controls a hazard, completes a
  /// corrective action, clears work or completes a briefing.
  Future<void> acknowledgeAlert({
    required String organizationId,
    required String notificationId,
  }) => _call<Object?>('acknowledgeAlert', {
    'organizationId': organizationId,
    'notificationId': notificationId,
  });

  /// Safety Officer: sends a safety alert NOW to a site's Foremen
  /// and crew (e.g. a harness reminder because today is scaffolding).
  /// The server checks the Safety Officer role and every recipient.
  /// Returns how many people were alerted.
  Future<int> sendSafetyAlert({
    required String organizationId,
    required String siteId,
    required String title,
    required String message,
  }) async {
    final data = await _call<Object?>('sendSafetyAlert', {
      'organizationId': organizationId,
      'siteId': siteId,
      'title': title,
      'message': message,
    });
    return data is Map ? (data['sent'] as num?)?.toInt() ?? 0 : 0;
  }

  /// UPGRADE PHASE 2: who was sent the urgent (B) alerts about one record,
  /// and who has acknowledged them. Site Manager and Safety Officer only —
  /// the server checks.
  Future<AlertAcknowledgements> alertAcknowledgements({
    required String organizationId,
    required String relatedEntityType,
    required String relatedEntityId,
  }) async {
    final data = await _call<Object?>('getAlertAcknowledgements', {
      'organizationId': organizationId,
      'relatedEntityType': relatedEntityType,
      'relatedEntityId': relatedEntityId,
    });
    return AlertAcknowledgements.fromMap(data);
  }

  /// Records that the signed-in person OPENED their notification (and
  /// [clicked] through to its page) — engagement telemetry only (P2a).
  ///
  /// It is deliberately separate from [markNotificationRead]: it never marks
  /// anything read, and it never counts as watching a video, a briefing or
  /// any learning acknowledgement. Sent through the [Outbox], so an open
  /// made without signal is replayed later with the time it happened on
  /// this device. Best effort: it never throws and never blocks the tap.
  Future<void> recordInteraction({
    required String organizationId,
    required String notificationId,
    required bool clicked,
    String source = 'inbox',
    DateTime? capturedAt,
  }) async {
    if (_functions == null && _outboxOverride == null) return;
    try {
      await (_outboxOverride ?? Outbox.instance).send(
        callable: 'recordNotificationInteraction',
        data: {
          'organizationId': organizationId,
          'notificationId': notificationId,
          'kinds': ['opened', if (clicked) 'clicked'],
          'source': source,
          'capturedAt': (capturedAt ?? DateTime.now())
              .toUtc()
              .toIso8601String(),
        },
        label: 'Notification opened',
        caller: (name, data) async =>
            (await _require().httpsCallable(name).call<Object?>(data)).data,
      );
    } on Object catch (e) {
      // Saved for later (offline) or refused: never shown to the person.
      debugPrint('Notification open not recorded now: $e');
    }
  }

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

/// UPGRADE PHASE 2: one person sent an urgent alert, and whether they have
/// acknowledged it (seen it — never that anything is controlled).
class AlertRecipientStatus {
  const AlertRecipientStatus({
    required this.uid,
    required this.name,
    this.readAt,
    this.acknowledgedAt,
  });

  final String uid;
  final String name;
  final DateTime? readAt;
  final DateTime? acknowledgedAt;
}

/// UPGRADE PHASE 2: who was alerted about one record, and who has
/// acknowledged.
class AlertAcknowledgements {
  const AlertAcknowledgements({required this.recipients});

  final List<AlertRecipientStatus> recipients;

  int get alerted => recipients.length;
  int get acknowledged =>
      recipients.where((r) => r.acknowledgedAt != null).length;

  static DateTime? _time(Object? millis) => millis is num
      ? DateTime.fromMillisecondsSinceEpoch(millis.toInt())
      : null;

  factory AlertAcknowledgements.fromMap(Object? data) {
    final list = data is Map && data['recipients'] is List
        ? data['recipients'] as List
        : const [];
    return AlertAcknowledgements(
      recipients: [
        for (final r in list)
          if (r is Map && r['uid'] is String)
            AlertRecipientStatus(
              uid: r['uid'] as String,
              name: r['name'] is String ? r['name'] as String : '',
              readAt: _time(r['readAt']),
              acknowledgedAt: _time(r['acknowledgedAt']),
            ),
      ],
    );
  }
}
