import 'safety_review_models.dart';

// R3 schedule read models. Every rule — what can be scheduled, blocks,
// clearance, briefings — is decided by `functions/src/schedule_callable.ts`;
// these only parse what the server returns, for display.

String? _s(Object? v) => v is String ? v : null;
List<String> _list(Object? v) =>
    (v as List?)?.whereType<String>().toList() ?? const [];
Map<Object?, Object?> _map(Object? v) => v is Map ? v : const {};

/// A person on the site, for the planner's pickers.
class SchedulePerson {
  const SchedulePerson({required this.uid, required this.name});
  final String uid;
  final String name;

  static List<SchedulePerson> listFrom(Object? raw) => [
    for (final p in (raw as List?) ?? const [])
      if (p is Map && p['uid'] is String)
        SchedulePerson(uid: p['uid'] as String, name: _s(p['name']) ?? ''),
  ];
}

/// The AHAs, hazards, controls and PPE snapshotted for an activity.
class ActivityRequirements {
  const ActivityRequirements({
    this.workPackageName,
    this.trade,
    this.ahas = const [],
    this.hazards = const [],
    this.controls = const [],
    this.ppe = const [],
  });

  final String? workPackageName;
  final String? trade;
  final List<String> ahas;
  final List<String> hazards;
  final List<String> controls;
  final List<String> ppe;

  static ActivityRequirements fromMap(Object? raw) {
    final m = _map(raw);
    List<String> texts(String key, String field) => [
      for (final x in (m[key] as List?) ?? const [])
        if (x is Map && x[field] is String) x[field] as String,
    ];
    return ActivityRequirements(
      workPackageName: _s(m['workPackageName']),
      trade: _s(m['trade']),
      ahas: texts('ahas', 'title'),
      hazards: texts('hazards', 'description'),
      controls: texts('controls', 'description'),
      ppe: _list(m['ppe']),
    );
  }
}

/// One schedulable baseline activity (`getSiteScheduleCatalogue`).
class CatalogueActivity {
  const CatalogueActivity({
    required this.activityItemId,
    required this.name,
    required this.blockMessages,
    required this.requirements,
  });

  final String activityItemId;
  final String name;
  final List<String> blockMessages;
  final ActivityRequirements requirements;

  bool get blocked => blockMessages.isNotEmpty;
}

/// What can be scheduled at a site, and who can be assigned.
class ScheduleCatalogue {
  const ScheduleCatalogue({
    required this.activities,
    required this.foremen,
    required this.workers,
    this.baselineVersionNumber,
  });

  final List<CatalogueActivity> activities;
  final List<SchedulePerson> foremen;
  final List<SchedulePerson> workers;
  final int? baselineVersionNumber;

  static ScheduleCatalogue fromMap(Map<Object?, Object?> m) {
    final people = _map(m['people']);
    return ScheduleCatalogue(
      baselineVersionNumber: (_map(m['baseline'])['versionNumber'] as num?)
          ?.toInt(),
      foremen: SchedulePerson.listFrom(people['foremen']),
      workers: SchedulePerson.listFrom(people['workers']),
      activities: [
        for (final a in (m['activities'] as List?) ?? const [])
          if (a is Map)
            CatalogueActivity(
              activityItemId: a['activityItemId'] as String,
              name: _s(a['name']) ?? '',
              blockMessages: _list(a['blockMessages']),
              requirements: ActivityRequirements.fromMap(a['requirements']),
            ),
      ],
    );
  }
}

/// The server's clearance for one entry.
class EntryClearance {
  const EntryClearance({
    required this.executable,
    required this.reasons,
    required this.outstandingBriefings,
  });

  final bool executable;
  final List<String> reasons;
  final List<String> outstandingBriefings;

  static EntryClearance fromMap(Object? raw) {
    final m = _map(raw);
    return EntryClearance(
      executable: m['executable'] == true,
      reasons: _list(m['reasons']),
      outstandingBriefings: _list(m['outstandingBriefings']),
    );
  }
}

/// One scheduled activity in a week.
class ScheduleEntry {
  const ScheduleEntry({
    required this.entryId,
    required this.activityItemId,
    required this.activityName,
    required this.isMakeSafe,
    required this.days,
    required this.foremanUid,
    required this.crewUids,
    required this.status,
    required this.clearance,
    required this.requirements,
    this.trade,
    this.makeSafeReason,
    this.makeSafeReviewOutcome,
    this.cancellationReason,
    this.safetyReview,
  });

  final String entryId;
  final String activityItemId;
  final String activityName;
  final bool isMakeSafe;
  final List<String> days;
  final String foremanUid;
  final List<String> crewUids;
  final String status;
  final EntryClearance clearance;
  final ActivityRequirements requirements;
  final String? trade;
  final String? makeSafeReason;
  final String? makeSafeReviewOutcome;
  final String? cancellationReason;

  /// P1 review summary — Site Managers and Safety Officers only (the
  /// server omits it for crews).
  final EntrySafetyReviewSummary? safetyReview;

  bool get isScheduled => status == 'scheduled';

  static ScheduleEntry fromMap(Map<Object?, Object?> m) => ScheduleEntry(
    entryId: m['entryId'] as String,
    activityItemId: _s(m['activityItemId']) ?? '',
    activityName: _s(m['activityName']) ?? '',
    isMakeSafe: m['kind'] == 'urgentMakeSafe',
    days: _list(m['days']),
    foremanUid: _s(m['foremanUid']) ?? '',
    crewUids: _list(m['crewUids']),
    status: _s(m['status']) ?? 'scheduled',
    clearance: EntryClearance.fromMap(m['clearance']),
    requirements: ActivityRequirements.fromMap(m['requirements']),
    trade: _s(m['trade']),
    makeSafeReason: _s(m['makeSafeReason']),
    makeSafeReviewOutcome: _s(_map(m['makeSafeReview'])['outcome']),
    cancellationReason: _s(m['cancellationReason']),
    safetyReview: EntrySafetyReviewSummary.fromMap(m['safetyReview']),
  );
}

/// One site-week (`getScheduleWeekView`).
class ScheduleWeekView {
  const ScheduleWeekView({
    required this.siteId,
    required this.weekStart,
    required this.days,
    required this.today,
    required this.timeZone,
    required this.canSchedule,
    required this.entries,
    required this.names,
    this.scheduleId,
    this.weekStatus,
    this.onCurrentBaseline = true,
    this.weekBaselineVersion,
    this.currentBaselineVersion,
    this.rebaseStatus,
    this.rebaseError,
  });

  final String siteId;
  final String weekStart;
  final List<String> days;
  final String today;
  final String timeZone;
  final bool canSchedule;
  final List<ScheduleEntry> entries;
  final Map<String, String> names;
  final String? scheduleId;
  final String? weekStatus;
  final bool onCurrentBaseline;
  final int? weekBaselineVersion;
  final int? currentBaselineVersion;
  final String? rebaseStatus;
  final String? rebaseError;

  bool get hasWeek => scheduleId != null;
  bool get isIssued => weekStatus == 'issued';
  String nameOf(String uid) => names[uid] ?? uid;

  static ScheduleWeekView fromMap(Map<Object?, Object?> m) {
    final week = m['week'] is Map ? m['week'] as Map : null;
    final rebase = _map(m['scheduleRebase']);
    return ScheduleWeekView(
      siteId: m['siteId'] as String,
      weekStart: m['weekStart'] as String,
      days: _list(m['days']),
      today: _s(m['today']) ?? '',
      timeZone: _s(m['timeZone']) ?? 'Africa/Nairobi',
      canSchedule: m['canSchedule'] == true,
      entries: [
        for (final e in (m['entries'] as List?) ?? const [])
          if (e is Map) ScheduleEntry.fromMap(e),
      ],
      names: {
        for (final e in _map(m['names']).entries)
          if (e.key is String && e.value is String)
            e.key as String: e.value as String,
      },
      scheduleId: _s(week?['scheduleId']),
      weekStatus: _s(week?['status']),
      onCurrentBaseline: week == null || week['onCurrentBaseline'] == true,
      weekBaselineVersion: (week?['baselineVersionNumber'] as num?)?.toInt(),
      currentBaselineVersion:
          (_map(m['currentBaseline'])['versionNumber'] as num?)?.toInt(),
      rebaseStatus: _s(rebase['status']),
      rebaseError: _s(rebase['error']),
    );
  }
}

/// One urgent make-safe record for the Safety Officer's review.
class MakeSafeRecord {
  const MakeSafeRecord({
    required this.scheduleId,
    required this.entryId,
    required this.siteId,
    required this.activityName,
    required this.days,
    required this.reason,
    required this.reviewStatus,
    this.reviewOutcome,
  });

  final String scheduleId;
  final String entryId;
  final String siteId;
  final String activityName;
  final List<String> days;
  final String reason;
  final String reviewStatus;
  final String? reviewOutcome;

  bool get pending => reviewStatus != 'reviewed';

  static MakeSafeRecord fromMap(Map<Object?, Object?> m) {
    final review = _map(m['review']);
    return MakeSafeRecord(
      scheduleId: m['scheduleId'] as String,
      entryId: m['entryId'] as String,
      siteId: _s(m['siteId']) ?? '',
      activityName: _s(m['activityName']) ?? '',
      days: _list(m['days']),
      reason: _s(m['reason']) ?? '',
      reviewStatus: _s(review['status']) ?? 'pendingReview',
      reviewOutcome: _s(review['outcome']),
    );
  }
}
