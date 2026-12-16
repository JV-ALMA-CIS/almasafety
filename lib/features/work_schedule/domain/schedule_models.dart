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

/// Natural (numeric-aware) comparison: "WP-01" sorts before "WP-02"
/// before "WP-10", unlike a plain lexicographic compare. Used to order
/// catalogue activities by work package, then name, so WP-01 is at the
/// TOP of the pickers instead of wherever the extraction left it
/// (previously WP-03 could sit above WP-01 and the Site Manager had to
/// scroll a 40+ activity list to find the earliest package).
int compareNatural(String a, String b) {
  final chunksA = _naturalChunks(a.toLowerCase());
  final chunksB = _naturalChunks(b.toLowerCase());
  final length = chunksA.length < chunksB.length
      ? chunksA.length
      : chunksB.length;
  for (var i = 0; i < length; i++) {
    final x = chunksA[i];
    final y = chunksB[i];
    final xn = int.tryParse(x);
    final yn = int.tryParse(y);
    final compared = (xn != null && yn != null)
        ? xn.compareTo(yn)
        : x.compareTo(y);
    if (compared != 0) return compared;
  }
  return chunksA.length.compareTo(chunksB.length);
}

List<String> _naturalChunks(String value) {
  final chunks = <String>[];
  final buffer = StringBuffer();
  var digit = false;
  for (var i = 0; i < value.length; i++) {
    final isDigit = int.tryParse(value[i]) != null;
    if (i > 0 && isDigit != digit) {
      chunks.add(buffer.toString());
      buffer.clear();
    }
    digit = isDigit;
    buffer.write(value[i]);
  }
  if (buffer.isNotEmpty) chunks.add(buffer.toString());
  return chunks;
}

/// Activities ordered by work package (natural order), then name.
/// Duplicate-named activities (two extracted "WP-01" items) keep both
/// entries, adjacent, each still separately schedulable by id.
int compareCatalogueActivities(CatalogueActivity a, CatalogueActivity b) {
  final byPackage = compareNatural(
    a.requirements.workPackageName ?? '',
    b.requirements.workPackageName ?? '',
  );
  if (byPackage != 0) return byPackage;
  final byName = compareNatural(a.name, b.name);
  if (byName != 0) return byName;
  return a.activityItemId.compareTo(b.activityItemId);
}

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
    this.subActivities = const [],
  });

  final String activityItemId;
  final String name;
  final List<String> blockMessages;

  /// Sub-activities used for this activity before, offered again.
  final List<String> subActivities;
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
              subActivities: _list(a['subActivities']),
            ),
      ]..sort(compareCatalogueActivities),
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
      ]..sort(compareCatalogueActivities),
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
    this.isManual = false,
    this.manualReason,
    this.manualControls,
    this.manualCheckedBy,
    this.urgent = false,
    this.subActivities = const [],
    this.makeSafeReviewOutcome,
    this.cancellationReason,
    this.safetyReview,
  });

  final String entryId;
  final String activityItemId;
  final String activityName;
  final bool isMakeSafe;

  /// A Site-Manager-added activity that is not in the Safety Plan
  /// (server kind `manual`, no baseline activity and no briefings). It is
  /// not cleared until a Safety Officer records its [manualControls].
  final bool isManual;
  final String? manualReason;
  final String? manualControls;
  final String? manualCheckedBy;

  /// The Site Manager marked it urgent; the crew is reminded.
  final bool urgent;

  /// Steps the Site Manager added, e.g. of scaffolding.
  final List<String> subActivities;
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
    isManual: m['kind'] == 'manual',
    manualReason: _s(m['manualReason']),
    manualControls: _s(_map(m['manualCheck'])['controls']),
    manualCheckedBy: _s(_map(m['manualCheck'])['byName']),
    urgent: m['urgent'] == true,
    subActivities: _list(m['subActivities']),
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

/// UPGRADE PHASE 1: a site's Foremen and Workers with each Worker's
/// primary Foreman on the site's project (`getSiteCrews`, Site Manager
/// only). A crew only PRE-FILLS a schedule entry; the server checks every
/// person again when the entry is saved.
class SiteCrews {
  const SiteCrews({
    required this.siteId,
    required this.projectId,
    required this.foremen,
    required this.workers,
  });

  final String siteId;
  final String projectId;
  final List<SchedulePerson> foremen;
  final List<CrewWorker> workers;

  /// The Workers whose primary Foreman is [foremanUid].
  List<String> crewOf(String foremanUid) => [
    for (final w in workers)
      if (w.primaryForemanUid == foremanUid) w.uid,
  ];

  String nameOf(String uid) =>
      foremen.where((p) => p.uid == uid).firstOrNull?.name ??
      workers.where((p) => p.uid == uid).firstOrNull?.name ??
      uid;

  static SiteCrews fromMap(Map<Object?, Object?> m) => SiteCrews(
    siteId: _s(m['siteId']) ?? '',
    projectId: _s(m['projectId']) ?? '',
    foremen: SchedulePerson.listFrom(m['foremen']),
    workers: [
      for (final w in _maps(m['workers']))
        if (w['uid'] is String)
          CrewWorker(
            uid: w['uid'] as String,
            name: _s(w['name']) ?? '',
            primaryForemanUid: _s(w['primaryForemanUid']),
          ),
    ],
  );
}

/// One Worker on a site and their primary Foreman, if any.
class CrewWorker {
  const CrewWorker({
    required this.uid,
    required this.name,
    this.primaryForemanUid,
  });

  final String uid;
  final String name;
  final String? primaryForemanUid;
}

/// One piece of work to plan: a Safety Plan activity, or a [name] typed by
/// the Site Manager when the plan does not list it.
class PlannedWork {
  const PlannedWork({
    this.activityItemId,
    this.name,
    this.subActivities = const [],
    this.foremanUids = const [],
  });

  final String? activityItemId;
  final String? name;
  final List<String> subActivities;
  final List<String> foremanUids;

  Map<String, Object?> toMap() => {
    'activityItemId': ?activityItemId,
    'name': ?name,
    'subActivities': subActivities,
    'foremanUids': foremanUids,
  };
}

/// What the server did with planned work (`scheduleWork`).
class PlannedWorkResult {
  const PlannedWorkResult({
    required this.created,
    this.weeks = const [],
    this.unpublished = const [],
    this.skipped = const [],
    this.leftOut = const [],
  });

  final int created;

  /// The weeks (Mondays) the work is in, and those the crews cannot see yet.
  final List<String> weeks;
  final List<String> unpublished;
  final List<({String activity, String? foreman, String reason})> skipped;

  /// Workers left out until they finish project induction.
  final List<String> leftOut;

  static PlannedWorkResult fromMap(Map<Object?, Object?> m) =>
      PlannedWorkResult(
        created: (m['created'] as num?)?.toInt() ?? 0,
        weeks: _list(m['weeks']),
        unpublished: _list(m['unpublished']),
        leftOut: _list(m['leftOut']),
        skipped: [
          for (final s in _maps(m['skipped']))
            (
              activity: _s(s['activity']) ?? '',
              foreman: _s(s['foreman']),
              reason: _s(s['reason']) ?? '',
            ),
        ],
      );
}

/// One site's week at a glance (`getScheduleOverview`).
class SiteWeekSummary {
  const SiteWeekSummary({
    required this.siteId,
    required this.status,
    required this.hasPlan,
    required this.activities,
    required this.needForeman,
    required this.urgent,
    this.work = const [],
  });

  final String siteId;

  /// What the calendar shows.
  final List<PlannedDayWork> work;

  /// `issued`, `draft` or `notStarted`.
  final String status;
  final bool hasPlan;
  final int activities;
  final int needForeman;
  final int urgent;

  static SiteWeekSummary fromMap(Map<Object?, Object?> m) => SiteWeekSummary(
    siteId: _s(m['siteId']) ?? '',
    status: _s(m['status']) ?? 'notStarted',
    hasPlan: m['hasPlan'] == true,
    activities: (m['activities'] as num?)?.toInt() ?? 0,
    needForeman: (m['needForeman'] as num?)?.toInt() ?? 0,
    urgent: (m['urgent'] as num?)?.toInt() ?? 0,
    work: [
      for (final w in (m['work'] as List?) ?? const [])
        if (w is Map)
          PlannedDayWork(
            name: _s(w['name']) ?? '',
            days: _list(w['days']),
            urgent: w['urgent'] == true,
            needsForeman: w['needsForeman'] == true,
          ),
    ],
  );
}

/// One activity as the week calendar shows it.
class PlannedDayWork {
  const PlannedDayWork({
    required this.name,
    required this.days,
    this.urgent = false,
    this.needsForeman = false,
  });

  final String name;
  final List<String> days;
  final bool urgent;
  final bool needsForeman;
}
