import 'package:cloud_firestore/cloud_firestore.dart';
import '../../../core/errors/app_exception.dart';
import 'notification_type.dart';

/// UPGRADE PHASE 2: the alert category of a notification (spec §7).
enum AlertCategory {
  /// A — scheduled activity briefings.
  activityBriefing('A'),

  /// B — immediate alerts: hazards, incidents, Stop Work, failed
  /// inspections, restriction changes. Never grouped.
  immediate('B'),

  /// C — activity-specific reminders: hazards, controls, PPE.
  activityReminder('C'),

  /// D — training and acknowledgement.
  training('D');

  const AlertCategory(this.id);
  final String id;

  static AlertCategory? tryFromId(Object? id) {
    for (final c in values) {
      if (c.id == id) return c;
    }
    return null;
  }
}

/// UPGRADE PHASE 2: the alert part of a notification, written only by the
/// server (`notification_pipeline.ts`).
///
/// **Acknowledging an alert only records that the person has seen it.** It
/// never means a hazard is controlled, a corrective action is complete,
/// work is cleared to continue, or a briefing or training is done.
class AlertInfo {
  const AlertInfo({
    required this.category,
    required this.kind,
    this.items = const [],
    this.count = 1,
    this.acknowledgedAt,
    this.escalated = false,
  });

  final AlertCategory category;
  final String kind;

  /// What a grouped alert lists, one line each (A, C, D).
  final List<String> items;
  final int count;
  final DateTime? acknowledgedAt;

  /// A follow-up sent because someone else had not acknowledged an alert.
  final bool escalated;

  bool get isAcknowledged => acknowledgedAt != null;

  /// Null when [data] is not a well-formed alert — the notification then
  /// shows as a plain one.
  static AlertInfo? tryParse(Object? data) {
    if (data is! Map) return null;
    final category = AlertCategory.tryFromId(data['category']);
    final kind = data['kind'];
    if (category == null || kind is! String || kind.isEmpty) return null;
    final items = <String>[
      for (final i
          in (data['items'] is List ? data['items'] as List : const []))
        if (i is Map &&
            i['label'] is String &&
            (i['label'] as String).isNotEmpty)
          i['label'] as String,
    ];
    final count = data['count'];
    final acknowledgedAt = data['acknowledgedAt'];
    return AlertInfo(
      category: category,
      kind: kind,
      items: items,
      count: count is int && count > 0
          ? count
          : (items.isEmpty ? 1 : items.length),
      acknowledgedAt: acknowledgedAt is Timestamp
          ? acknowledgedAt.toDate()
          : null,
      escalated: kind == 'alertEscalated',
    );
  }
}

/// The part of the inbox a notification is listed under.
enum NotificationGroup {
  /// Something is wrong now, or the Safety Officer sent an alert.
  safetyAlerts,

  /// The planned work: crew briefings, safety reminders, inductions and
  /// meetings.
  crewBriefings,

  /// Tasks and news about the records.
  other,
}

/// One notification for one user, stored flat at
/// `organizations/{organizationId}/notifications/{id}` — a sibling of
/// `safety_alerts`/`corrective_actions`, matching
/// `FirestorePaths.notifications`'s already-reserved top-level shape.
///
/// **Personal data, unlike every other collection in this stage.** A
/// notification belongs to exactly one [recipientUid] and is readable only
/// by that user (plus a System Administrator) — see `firestore.rules`'s
/// treatment of this collection, which is scoped narrower than the usual
/// "any org member" grant, mirroring `worker_learning_records`'s own
/// "owning worker only" read boundary.
///
/// **This is a data/service foundation only.** Nothing in this codebase yet
/// calls `createNotification` (the internal helper in
/// `functions/src/notification_callable.ts`) from any other feature —
/// Safety Alerts, Corrective Actions, Daily Safety Meetings and Safety
/// Learning do not automatically generate notifications yet. That wiring is
/// deliberately out of scope for this stage; what exists here is the model,
/// the read/mark-as-read callables, and the server-side helper future
/// features can call safely once that wiring is built.
///
/// [relatedEntityType]/[relatedEntityId] are a loose, optional pointer back
/// to whatever raised the notification (e.g. `relatedEntityType:
/// "safetyAlert"`, `relatedEntityId` set to that alert's own id) — carried
/// as plain strings
/// rather than a typed reference, since a notification may eventually point
/// at any one of several unrelated collections and this model does not need
/// to resolve or validate that link itself.
///
/// Created exclusively server-side (see `createNotification` in
/// `notification_callable.ts`); marked read exclusively through
/// `markNotificationRead`/`markAllNotificationsRead`, both scoped to the
/// caller's own [recipientUid] — see
/// `functions/src/notification_callable.ts`. Read-only client-side,
/// mirroring [SafetyAlert].
class AppNotification {
  const AppNotification({
    required this.id,
    required this.organizationId,
    required this.recipientUid,
    required this.type,
    required this.title,
    required this.message,
    required this.isRead,
    this.relatedEntityType,
    this.relatedEntityId,
    this.route,
    this.createdAt,
    this.readAt,
    this.alert,
  });

  final String id;
  final String organizationId;
  final String recipientUid;
  final AppNotificationType type;
  final String title;
  final String message;

  /// A loose pointer to the entity this notification relates to (e.g.
  /// `"safetyAlert"`), when there is one. Carried as a plain string, not a
  /// typed reference — see this class's doc comment.
  final String? relatedEntityType;

  /// The id of the entity named by [relatedEntityType], when there is one.
  final String? relatedEntityId;
  final String? route;
  final bool isRead;
  final DateTime? createdAt;
  final DateTime? readAt;

  /// UPGRADE PHASE 2: set when this notification is an alert (A–D).
  final AlertInfo? alert;

  NotificationGroup get group => switch (alert?.category) {
    AlertCategory.immediate => NotificationGroup.safetyAlerts,
    AlertCategory.activityBriefing ||
    AlertCategory.activityReminder ||
    AlertCategory.training => NotificationGroup.crewBriefings,
    null => switch (type) {
      AppNotificationType.safetyAlert ||
      AppNotificationType.stopWork ||
      AppNotificationType.hazard ||
      AppNotificationType.incident => NotificationGroup.safetyAlerts,
      AppNotificationType.safetyLearning ||
      AppNotificationType.safetyMeeting => NotificationGroup.crewBriefings,
      _ => NotificationGroup.other,
    },
  };

  /// Parses a notification document. Throws [DataException] on a missing or
  /// malformed document — see [SafetyAlert.fromFirestore] for why.
  factory AppNotification.fromFirestore(
    DocumentSnapshot<Map<String, dynamic>> doc,
  ) {
    final data = doc.data();
    if (data == null) {
      throw const DataException('That notification could not be loaded.');
    }
    return AppNotification.fromMap(doc.id, data);
  }

  factory AppNotification.fromMap(String id, Map<String, dynamic> data) {
    final type = AppNotificationType.tryFromId(data['type'] as String?);
    if (type == null) {
      throw const DataException('That notification has an unrecognised type.');
    }
    final organizationId = data['organizationId'] as String?;
    if (organizationId == null || organizationId.isEmpty) {
      throw const DataException('That notification has no organization.');
    }
    final recipientUid = data['recipientUid'] as String?;
    if (recipientUid == null || recipientUid.isEmpty) {
      throw const DataException('That notification has no recipient.');
    }
    final title = data['title'] as String?;
    if (title == null || title.isEmpty) {
      throw const DataException('That notification has no title.');
    }
    final message = data['message'] as String?;
    if (message == null || message.isEmpty) {
      throw const DataException('That notification has no message.');
    }
    final relatedEntityType = data['relatedEntityType'] as String?;
    final relatedEntityId = data['relatedEntityId'] as String?;
    final route = data['route'] as String?;
    return AppNotification(
      id: id,
      organizationId: organizationId,
      recipientUid: recipientUid,
      type: type,
      title: title,
      message: message,
      relatedEntityType:
          (relatedEntityType != null && relatedEntityType.isNotEmpty)
          ? relatedEntityType
          : null,
      relatedEntityId: (relatedEntityId != null && relatedEntityId.isNotEmpty)
          ? relatedEntityId
          : null,
      route: route,
      isRead: data['isRead'] as bool? ?? false,
      createdAt: (data['createdAt'] as Timestamp?)?.toDate(),
      readAt: (data['readAt'] as Timestamp?)?.toDate(),
      alert: AlertInfo.tryParse(data['alert']),
    );
  }
}
