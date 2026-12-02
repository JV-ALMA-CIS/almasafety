/// P5 — today's field day from the R3 weekly schedule
/// (`getMyFieldDay`, `functions/src/field_operations_callable.ts`), and
/// the schedule fields of a schedule-linked meeting.
///
/// Every status here is RECORD-ONLY: shown to help the Foreman and the
/// crew, never a clearance decision (the PPE effect, D-6, and meeting
/// attendance as a pre-work gate, D-11, are undecided).
library;

String _s(Object? v, [String fallback = '']) =>
    v is String && v.trim().isNotEmpty ? v : fallback;
String? _sn(Object? v) => v is String && v.trim().isNotEmpty ? v : null;
List<Map<Object?, Object?>> _maps(Object? v) => [
  if (v is List)
    for (final e in v)
      if (e is Map) e,
];
List<String> _strings(Object? v) => [
  if (v is List)
    for (final e in v)
      if (e is String) e,
];

/// An AHA of the published plan, as snapshotted on a scheduled entry.
class PlanAha {
  const PlanAha({required this.id, required this.title});

  final String id;
  final String title;

  static List<PlanAha> listFrom(Object? raw) => [
    for (final m in _maps(raw))
      PlanAha(id: _s(m['id']), title: _s(m['title'], 'AHA')),
  ];
}

/// One crew member of a scheduled activity, with their record-only
/// statuses for today.
class FieldCrewMember {
  const FieldCrewMember({
    required this.uid,
    required this.name,
    required this.briefing,
    this.preStartOutcome,
  });

  final String uid;
  final String name;

  /// R4 briefing requirement: `satisfied`, `required` or `none`.
  final String briefing;

  /// Today's Pre-Start outcome (`go`, `goCorrected`, `stop`) or null.
  final String? preStartOutcome;

  static FieldCrewMember fromMap(Map<Object?, Object?> m) => FieldCrewMember(
    uid: _s(m['uid']),
    name: _s(m['name'], _s(m['uid'])),
    briefing: _s(m['briefing'], 'none'),
    preStartOutcome: _sn(m['preStartOutcome']),
  );
}

/// One scheduled activity that is field work today.
class FieldEntry {
  const FieldEntry({
    required this.scheduleId,
    required this.entryId,
    required this.activityName,
    required this.kind,
    required this.foremanName,
    required this.stopWorkActive,
    required this.ahas,
    required this.ppe,
    required this.hazards,
    required this.controls,
    required this.myBriefing,
    required this.crew,
  });

  final String scheduleId;
  final String entryId;
  final String activityName;
  final String kind;
  final String foremanName;
  final bool stopWorkActive;
  final List<PlanAha> ahas;
  final List<String> ppe;
  final List<String> hazards;
  final List<String> controls;
  final String myBriefing;
  final List<FieldCrewMember> crew;

  bool get isMakeSafe => kind == 'urgentMakeSafe';

  static FieldEntry fromMap(Map<Object?, Object?> m) => FieldEntry(
    scheduleId: _s(m['scheduleId']),
    entryId: _s(m['entryId']),
    activityName: _s(m['activityName'], 'Scheduled activity'),
    kind: _s(m['kind'], 'normal'),
    foremanName: _s(m['foremanName']),
    stopWorkActive: m['stopWorkActive'] == true,
    ahas: PlanAha.listFrom(m['ahas']),
    ppe: _strings(m['ppe']),
    hazards: [
      for (final h in _maps(m['hazards']))
        _sn(h['riskRating']) == null
            ? _s(h['description'])
            : '${_s(h['description'])} (risk: ${_s(h['riskRating'])})',
    ],
    controls: [for (final c in _maps(m['controls'])) _s(c['description'])],
    myBriefing: _s(m['myBriefing'], 'none'),
    crew: [for (final c in _maps(m['crew'])) FieldCrewMember.fromMap(c)],
  );
}

/// A schedule-linked meeting already started today.
class FieldMeetingRef {
  const FieldMeetingRef({required this.id, required this.status});

  final String id;
  final String status;

  bool get inProgress => status == 'inProgress';
}

/// The field day at one site.
class FieldSite {
  const FieldSite({
    required this.siteId,
    required this.siteName,
    required this.openHazards,
    required this.entries,
    required this.meetings,
  });

  final String siteId;
  final String siteName;
  final int openHazards;
  final List<FieldEntry> entries;
  final List<FieldMeetingRef> meetings;

  FieldMeetingRef? get meeting => meetings.isEmpty ? null : meetings.first;

  static FieldSite fromMap(Map<Object?, Object?> m) => FieldSite(
    siteId: _s(m['siteId']),
    siteName: _s(m['siteName'], _s(m['siteId'])),
    openHazards: m['openHazards'] is num
        ? (m['openHazards'] as num).toInt()
        : 0,
    entries: [for (final e in _maps(m['entries'])) FieldEntry.fromMap(e)],
    meetings: [
      for (final x in _maps(m['meetings']))
        FieldMeetingRef(id: _s(x['id']), status: _s(x['status'])),
    ],
  );
}

/// Today's field day for the signed-in Foreman or Worker.
class FieldDay {
  const FieldDay({
    required this.date,
    required this.role,
    required this.sites,
    required this.myOpenCorrectiveActions,
  });

  final String date;
  final String role;
  final List<FieldSite> sites;
  final int myOpenCorrectiveActions;

  int get entryCount => sites.fold(0, (n, s) => n + s.entries.length);
  bool get isEmpty => entryCount == 0;

  static FieldDay fromMap(Map<Object?, Object?> m) => FieldDay(
    date: _s(m['date']),
    role: _s(m['role']),
    sites: [for (final s in _maps(m['sites'])) FieldSite.fromMap(s)],
    myOpenCorrectiveActions: m['myOpenCorrectiveActions'] is num
        ? (m['myOpenCorrectiveActions'] as num).toInt()
        : 0,
  );
}

/// A scheduled activity linked to a meeting (snapshot at linking).
class ScheduleLink {
  const ScheduleLink({
    required this.scheduleId,
    required this.entryId,
    required this.activityName,
    required this.crewUids,
    required this.ahas,
    required this.ppe,
  });

  final String scheduleId;
  final String entryId;
  final String activityName;
  final List<String> crewUids;
  final List<PlanAha> ahas;
  final List<String> ppe;

  static List<ScheduleLink> listFrom(Object? raw) => [
    for (final m in _maps(raw))
      ScheduleLink(
        scheduleId: _s(m['scheduleId']),
        entryId: _s(m['entryId']),
        activityName: _s(m['activityName'], 'Scheduled activity'),
        crewUids: _strings(m['crewUids']),
        ahas: PlanAha.listFrom(m['ahas']),
        ppe: _strings(m['ppe']),
      ),
  ];
}

/// A supplementary briefing recorded at a schedule-linked meeting — a
/// meeting record, never R4 learning evidence.
class SupplementaryBriefing {
  const SupplementaryBriefing({
    required this.id,
    required this.entryId,
    required this.activityName,
    required this.topic,
    required this.workerUids,
    this.note,
    this.afterCompletion = false,
    this.lateArrival = false,
  });

  final String id;
  final String entryId;
  final String activityName;
  final String topic;
  final String? note;
  final List<String> workerUids;
  final bool afterCompletion;

  /// Given to people who arrived late (linked to their late attendance).
  final bool lateArrival;

  static List<SupplementaryBriefing> listFrom(Object? raw) => [
    for (final m in _maps(raw))
      SupplementaryBriefing(
        id: _s(m['id']),
        entryId: _s(m['entryId']),
        activityName: _s(m['activityName']),
        topic: _s(m['topic']),
        note: _sn(m['note']),
        workerUids: _strings(m['workerUids']),
        afterCompletion: m['afterCompletion'] == true,
        lateArrival: m['lateArrival'] == true,
      ),
  ];
}

/// One scheduled activity's status in a worker's Pre-Start Check.
class PreStartScheduledEntry {
  const PreStartScheduledEntry({
    required this.entryId,
    required this.activityName,
    required this.briefing,
    required this.ppe,
    required this.stopWorkActive,
  });

  final String entryId;
  final String activityName;
  final String briefing;
  final List<String> ppe;
  final bool stopWorkActive;

  static List<PreStartScheduledEntry> listFrom(Object? raw) => [
    for (final m in _maps(raw))
      PreStartScheduledEntry(
        entryId: _s(m['entryId']),
        activityName: _s(m['activityName'], 'Scheduled activity'),
        briefing: _s(m['briefing'], 'none'),
        ppe: _strings(m['ppe']),
        stopWorkActive: m['stopWorkActive'] == true,
      ),
  ];
}

/// The record-only status block of a scheduled Pre-Start Check.
class PreStartSchedule {
  const PreStartSchedule({
    required this.entries,
    required this.openHazardsAtSite,
    required this.myOpenCorrectiveActions,
  });

  final List<PreStartScheduledEntry> entries;
  final int openHazardsAtSite;
  final int myOpenCorrectiveActions;

  static PreStartSchedule? fromMap(Object? raw) {
    if (raw is! Map) return null;
    int n(Object? v) => v is num ? v.toInt() : 0;
    return PreStartSchedule(
      entries: PreStartScheduledEntry.listFrom(raw['entries']),
      openHazardsAtSite: n(raw['openHazardsAtSite']),
      myOpenCorrectiveActions: n(raw['myOpenCorrectiveActions']),
    );
  }
}

/// Human words for an R4 briefing status.
String briefingLabel(String status) => switch (status) {
  'satisfied' => 'Briefed',
  'required' => 'Briefing outstanding',
  _ => 'No briefing on record',
};
