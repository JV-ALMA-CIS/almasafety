import 'package:cloud_firestore/cloud_firestore.dart';

/// How serious a stop is. Recorded for reporting only: it never changes who
/// may authorise work to resume (always a Safety Officer).
enum StopWorkSeverity {
  low,
  medium,
  high,
  critical;

  static StopWorkSeverity? tryFromId(Object? id) {
    for (final value in values) {
      if (value.name == id) return value;
    }
    return null;
  }
}

/// How the person who called a stop relates to the site — the ids
/// `stop_work_callable.ts` accepts.
enum StopWorkCaller {
  worker,
  foreman,
  siteManager,
  safetyOfficer,
  subcontractor,
  occupant,
  visitor,
  client,
  other;

  static StopWorkCaller? tryFromId(Object? id) {
    for (final value in values) {
      if (value.name == id) return value;
    }
    return null;
  }
}

/// A danger everyone on the site must be told about at once — the ids
/// `site_emergency_alert.ts` accepts.
enum EmergencyKind {
  fire,
  collapse,
  water,
  storm,
  electrical,
  other;

  static EmergencyKind? tryFromId(Object? id) {
    for (final value in values) {
      if (value.name == id) return value;
    }
    return null;
  }
}

/// What may be recorded as done in an emergency — the ids
/// `stop_work_callable.ts` accepts.
enum EmergencyAction {
  evacuated,
  areaClosed,
  firstAid,
  ambulance,
  fireService,
  police,
  powerOff;

  static EmergencyAction? tryFromId(Object? id) {
    for (final value in values) {
      if (value.name == id) return value;
    }
    return null;
  }
}

/// What happened during a stop. Numbers only: nobody hurt is named.
class StopWorkEmergency {
  const StopWorkEmergency({
    required this.danger,
    this.actions = const [],
    this.hurtCount = 0,
    this.hospitalCount = 0,
    this.hospital,
    this.note,
    this.recordedByName,
    this.recordedAt,
  });

  /// Whether anyone was in danger or hurt.
  final bool danger;
  final List<EmergencyAction> actions;
  final int hurtCount;
  final int hospitalCount;
  final String? hospital;
  final String? note;
  final String? recordedByName;
  final DateTime? recordedAt;

  static StopWorkEmergency? fromMap(Object? raw) {
    if (raw is! Map || raw['danger'] is! bool) return null;
    return StopWorkEmergency(
      danger: raw['danger'] as bool,
      actions: [
        for (final id in (raw['actions'] as List?) ?? const [])
          ?EmergencyAction.tryFromId(id),
      ],
      hurtCount: (raw['hurtCount'] as num?)?.toInt() ?? 0,
      hospitalCount: (raw['hospitalCount'] as num?)?.toInt() ?? 0,
      hospital: raw['hospital'] as String?,
      note: raw['note'] as String?,
      recordedByName: raw['recordedByName'] as String?,
      recordedAt: (raw['recordedAt'] as Timestamp?)?.toDate(),
    );
  }
}

/// One headcount: a Foreman's own crew, or the whole site.
class StopWorkHeadcount {
  const StopWorkHeadcount({
    required this.wholeSite,
    required this.expected,
    required this.accounted,
    this.name,
    this.note,
    this.at,
  });

  final bool wholeSite;
  final int expected;
  final int accounted;

  /// Who counted.
  final String? name;
  final String? note;
  final DateTime? at;

  bool get complete => accounted >= expected;

  static List<StopWorkHeadcount> listFrom(Object? raw) => [
    for (final count in raw is Map ? raw.values : const <Object?>[])
      if (count is Map)
        StopWorkHeadcount(
          wholeSite: count['wholeSite'] == true,
          expected: (count['expected'] as num?)?.toInt() ?? 0,
          accounted: (count['accounted'] as num?)?.toInt() ?? 0,
          name: count['name'] as String?,
          note: count['note'] as String?,
          at: (count['at'] as Timestamp?)?.toDate(),
        ),
  ]..sort((a, b) => (a.name ?? '').compareTo(b.name ?? ''));
}

/// Someone else who raised the same emergency, and what they added.
class AlsoRaised {
  const AlsoRaised({this.name, this.location, this.details, this.at});

  final String? name;
  final String? location;
  final String? details;
  final DateTime? at;

  static List<AlsoRaised> listFrom(Object? raw) => [
    for (final item in raw is List ? raw : const <Object?>[])
      if (item is Map)
        AlsoRaised(
          name: item['name'] as String?,
          location: item['location'] as String?,
          details: item['details'] as String?,
          at: (item['at'] as Timestamp?)?.toDate(),
        ),
  ];
}

/// One stop of work at a site: `organizations/{org}/stop_work_events/{id}`.
/// Written only by `functions/src/stop_work_callable.ts`; never deleted.
class StopWorkEvent {
  const StopWorkEvent({
    required this.id,
    required this.siteId,
    required this.description,
    required this.isStopped,
    this.siteName,
    this.severity,
    this.location,
    this.baselineActivityItemId,
    this.recordedByName,
    this.recordedAt,
    this.calledByName,
    this.calledBy,
    this.calledByOrganization,
    this.isFromIncident = false,
    this.blockingActionIds = const [],
    this.resumedByName,
    this.resumedAt,
    this.resumptionNote,
    this.emergency,
    this.headcounts = const [],
    this.emergencyKind,
    this.alsoRaisedBy = const [],
  });

  final String id;
  final String siteId;
  final String? siteName;
  final String description;

  /// True until a Safety Officer authorises work to resume.
  final bool isStopped;
  final StopWorkSeverity? severity;
  final String? location;

  /// The one activity stopped, or null when the whole site is.
  final String? baselineActivityItemId;
  final String? recordedByName;
  final DateTime? recordedAt;

  /// Who called the stop, when that was not the person who recorded it.
  final String? calledByName;
  final StopWorkCaller? calledBy;
  final String? calledByOrganization;

  /// Created automatically from a serious or dangerous incident.
  final bool isFromIncident;

  /// Corrective actions that must be verified before work may resume.
  final List<String> blockingActionIds;
  final String? resumedByName;
  final DateTime? resumedAt;
  final String? resumptionNote;

  /// What happened, or null until it is recorded.
  final StopWorkEmergency? emergency;
  final List<StopWorkHeadcount> headcounts;

  /// Set when this is an emergency everyone on the site was alerted to.
  final EmergencyKind? emergencyKind;

  /// Others who raised the same emergency.
  final List<AlsoRaised> alsoRaisedBy;

  /// Throws a [FormatException] on a record without its core fields. A
  /// status this app does not know counts as still stopped.
  factory StopWorkEvent.fromFirestore(
    DocumentSnapshot<Map<String, dynamic>> doc,
  ) {
    final data = doc.data();
    final siteId = data?['siteId'];
    final description = data?['description'];
    if (data == null || siteId is! String || description is! String) {
      throw FormatException('Malformed stop work record: ${doc.id}');
    }
    String? text(Object? value) =>
        value is String && value.trim().isNotEmpty ? value.trim() : null;
    final reportedBy = data['reportedBy'];
    final caller = reportedBy is Map ? reportedBy : const <String, Object?>{};
    return StopWorkEvent(
      id: doc.id,
      siteId: siteId,
      siteName: text(data['siteName']),
      description: description,
      isStopped: data['status'] != 'resumed',
      severity: StopWorkSeverity.tryFromId(data['severity']),
      location: text(data['location']),
      baselineActivityItemId: text(data['baselineActivityItemId']),
      recordedByName: text(data['recordedByName']),
      recordedAt: (data['recordedAt'] as Timestamp?)?.toDate(),
      calledByName: text(caller['name']),
      calledBy: StopWorkCaller.tryFromId(caller['relationship']),
      calledByOrganization: text(caller['organizationName']),
      isFromIncident: data['source'] == 'incident',
      blockingActionIds: [
        for (final id
            in (data['blockingCorrectiveActionIds'] as List?) ?? const [])
          if (id is String) id,
      ],
      resumedByName: text(data['resumedByName']),
      resumedAt: (data['resumedAt'] as Timestamp?)?.toDate(),
      resumptionNote: text(data['resumptionNote']),
      emergency: StopWorkEmergency.fromMap(data['emergency']),
      headcounts: StopWorkHeadcount.listFrom(data['headcounts']),
      emergencyKind: EmergencyKind.tryFromId(data['emergencyKind']),
      alsoRaisedBy: AlsoRaised.listFrom(data['alsoRaisedBy']),
    );
  }
}
