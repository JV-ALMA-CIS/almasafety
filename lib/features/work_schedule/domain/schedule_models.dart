import 'safety_review_models.dart';

// R3 schedule read models. Every rule — what can be scheduled, blocks,
// clearance, briefings — is decided by `functions/src/schedule_callable.ts`;
// these only parse what the server returns, for display.

String? _s(Object? v) => v is String ? v : null;
List<String> _list(Object? v) =>
    (v as List?)?.whereType<String>().toList() ?? const [];
Map<Object?, Object?> _map(Object? v) => v is Map ? v : const {};
List<Map<Object?, Object?>> _maps(Object? v) => [
  for (final item in (v as List?) ?? const [])
    if (item is Map) item,
];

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
    this.ahaItems = const [],
    this.hazardItems = const [],
    this.controlItems = const [],
  });

  final String? workPackageName;
  final String? trade;
  final List<String> ahas;
  final List<String> hazards;
  final List<String> controls;
  final List<String> ppe;
  final List<ActivityAha> ahaItems;
  final List<ActivityPlanHazard> hazardItems;
  final List<ActivityPlanControl> controlItems;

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
      ahaItems: [
        for (final item in _maps(m['ahas']))
          ActivityAha(
            id: _s(item['id']) ?? '',
            title: _s(item['title']) ?? '',
            description: _s(item['description']),
            isSiteWide: item['siteWide'] == true,
          ),
      ],
      hazardItems: [
        for (final item in _maps(m['hazards']))
          ActivityPlanHazard(
            id: _s(item['id']) ?? '',
            ahaItemId: _s(item['ahaId']) ?? '',
            description: _s(item['description']) ?? '',
            riskRating: _s(item['riskRating']),
          ),
      ],
      controlItems: [
        for (final item in _maps(m['controls']))
          ActivityPlanControl(
            id: _s(item['id']) ?? '',
            hazardItemId: _s(item['hazardId']) ?? '',
            description: _s(item['description']) ?? '',
            controlType: _s(item['controlType']),
          ),
      ],
    );
  }
}

class ActivityAha {
  const ActivityAha({
    required this.id,
    required this.title,
    this.description,
    this.isSiteWide = false,
  });

  final String id;
  final String title;
  final String? description;
  final bool isSiteWide;
}

class ActivityPlanHazard {
  const ActivityPlanHazard({
    required this.id,
    required this.ahaItemId,
    required this.description,
    this.riskRating,
  });

  final String id;
  final String ahaItemId;
  final String description;
  final String? riskRating;
}

class ActivityPlanControl {
  const ActivityPlanControl({
    required this.id,
    required this.hazardItemId,
    required this.description,
    this.controlType,
  });

  final String id;
  final String hazardItemId;
  final String description;
  final String? controlType;
}

class PlanHazardSelection {
  const PlanHazardSelection({
    required this.planId,
    required this.versionId,
    required this.versionNumber,
    required this.activityItemId,
    required this.activityName,
    required this.ahaItemId,
    required this.ahaTitle,
    required this.hazardItemId,
    required this.hazardDescription,
    this.riskRating,
    this.ahaIsSiteWide = false,
  });

  final String planId;
  final String versionId;
  final int? versionNumber;
  final String activityItemId;
  final String activityName;
  final String ahaItemId;
  final String ahaTitle;
  final String hazardItemId;
  final String hazardDescription;
  final String? riskRating;
  final bool ahaIsSiteWide;

  String get selectionKey => '$activityItemId:$hazardItemId';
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
    this.baselinePlanId,
    this.baselineVersionId,
    this.baselineVersionNumber,
  });

  final List<CatalogueActivity> activities;
  final List<SchedulePerson> foremen;
  final List<SchedulePerson> workers;
  final String? baselinePlanId;
  final String? baselineVersionId;
  final int? baselineVersionNumber;

  static ScheduleCatalogue fromMap(Map<Object?, Object?> m) {
    final people = _map(m['people']);
    final baseline = _map(m['baseline']);
    return ScheduleCatalogue(
      baselinePlanId: _s(baseline['planId']),
      baselineVersionId: _s(baseline['versionId']),
      baselineVersionNumber: (baseline['versionNumber'] as num?)?.toInt(),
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

/// One active project's published Safety Plan as viewed by the crew.
class ProjectPlanCatalogue {
  const ProjectPlanCatalogue({
    required this.projectId,
    required this.projectName,
    required this.siteId,
    required this.siteName,
    this.planId,
    this.versionId,
    this.versionNumber,
    this.activities = const [],
  });

  final String projectId;
  final String projectName;
  final String siteId;
  final String siteName;
  final String? planId;
  final String? versionId;
  final int? versionNumber;
  final List<CatalogueActivity> activities;

  bool get hasPublishedBaseline => planId != null && versionId != null;

  static ProjectPlanCatalogue fromMap(Map<Object?, Object?> m) {
    final baseline = _map(m['baseline']);
    return ProjectPlanCatalogue(
      projectId: _s(m['projectId']) ?? '',
      projectName: _s(m['projectName']) ?? '',
      siteId: _s(m['siteId']) ?? '',
      siteName: _s(m['siteName']) ?? '',
      planId: _s(baseline['planId']),
      versionId: _s(baseline['versionId']),
      versionNumber: (baseline['versionNumber'] as num?)?.toInt(),
      activities: [
        for (final a in _maps(m['activities']))
          CatalogueActivity(
            activityItemId: _s(a['activityItemId']) ?? '',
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
