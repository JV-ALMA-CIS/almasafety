import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/errors/app_exception.dart';
import '../../../core/services/firestore_service.dart';
import '../../../core/services/session_controller.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/widgets/accent_card.dart';
import '../../../core/widgets/async_error_view.dart';
import '../../../core/widgets/choice_list.dart';
import '../../../core/widgets/feature_header.dart';
import '../../../l10n/l10n.dart';
import '../../../l10n/safety_labels.dart';
import '../../organizations/data/project_repository.dart';
import '../../organizations/data/site_repository.dart';
import '../../organizations/domain/project.dart';
import '../../organizations/domain/site.dart';
import '../data/safety_review_service.dart';
import '../data/schedule_service.dart';
import '../domain/schedule_models.dart';
import 'safety_review_screen.dart';
import 'schedule_dialogs.dart';
import 'schedule_work_screen.dart';
import 'site_crews_screen.dart';
import 'work_calendar.dart';
import 'work_days.dart';
import 'work_schedule_screen.dart' show initialScheduleWeekOf, mondayOf;

/// Why a Gantt row for this week can or cannot be planned.
enum GanttRowStatus {
  /// One published, verified, unblocked activity matches: plan it.
  ready,

  /// No published activity has this name.
  noMatch,

  /// More than one published activity has this name.
  multipleMatches,

  /// The matching activity cannot be scheduled (gap, Stop Work, not
  /// verified) — the server's own reasons are shown.
  blocked,

  /// More than one Gantt row this week resolves to the same published
  /// activity. Nothing is planned from them automatically: the Site
  /// Manager plans it once, by hand, after checking the Gantt.
  duplicateRows,
}

/// One Gantt activity that falls in the planned week and is not yet on it.
class PlannerGanttRow {
  const PlannerGanttRow({
    required this.name,
    required this.days,
    required this.status,
    this.workPackage,
    this.activity,
    this.runId,
    this.proposalId,
    this.linkable = false,
  });

  final String name;
  final String? workPackage;

  /// The week's days (today or later) inside the Gantt start–end dates.
  final List<String> days;
  final GanttRowStatus status;
  final CatalogueActivity? activity;
  final String? runId;
  final String? proposalId;

  /// Whether the entry can carry the Gantt row as its source (the server
  /// accepts the link only when the row's activity name is the published
  /// activity's name and the row is still a proposal).
  final bool linkable;
}

/// The Gantt rows to show for [view]'s week: rows whose dates overlap the
/// week (from today on) and whose activity is not already scheduled.
/// Matching mirrors `populateScheduleFromGantt` and is DISPLAY ONLY — the
/// schedule callables check every write again.
///
/// Gantt rows carry no stable link to a Safety Plan item (the extraction
/// reads the programme document), so a row matches by activity name and,
/// when the row has one, work package — exactly as the server does. The
/// row's own stable ids (run and proposal) are sent with the entry, and
/// the server re-checks that link. Anything ambiguous is never offered as
/// ready: no match, several published activities with the name, or
/// several Gantt rows for the same activity.
({List<PlannerGanttRow> rows, int undated}) plannerGanttRows({
  required List<Map<Object?, Object?>> proposals,
  required ScheduleCatalogue catalogue,
  required ScheduleWeekView view,
}) {
  String text(Map<Object?, Object?> row, String key) {
    final value = row[key];
    return value is String ? value.trim() : '';
  }

  final rows = <PlannerGanttRow>[];
  var undated = 0;
  for (final proposal in proposals) {
    final start = text(proposal, 'startDate');
    final end = text(proposal, 'endDate');
    if (start.isEmpty || end.isEmpty || end.compareTo(start) < 0) {
      undated++;
      continue;
    }
    final days = [
      for (final day in view.days)
        if (day.compareTo(start) >= 0 &&
            day.compareTo(end) <= 0 &&
            day.compareTo(view.today) >= 0)
          day,
    ];
    if (days.isEmpty) continue;
    final sub = text(proposal, 'subactivity');
    final name = sub.isNotEmpty ? sub : text(proposal, 'activity');
    if (name.isEmpty) continue;
    final package = text(proposal, 'workPackage');
    final matches = catalogue.activities.where((a) {
      if (a.name.trim().toLowerCase() != name.toLowerCase()) return false;
      if (package.isEmpty) return true;
      return (a.requirements.workPackageName ?? '').trim().toLowerCase() ==
          package.toLowerCase();
    }).toList();
    final match = matches.length == 1 ? matches.single : null;
    if (match != null &&
        view.entries.any(
          (e) => e.isScheduled && e.activityItemId == match.activityItemId,
        )) {
      continue;
    }
    final status = matches.isEmpty
        ? GanttRowStatus.noMatch
        : matches.length > 1
        ? GanttRowStatus.multipleMatches
        : match!.blocked
        ? GanttRowStatus.blocked
        : GanttRowStatus.ready;
    final runId = proposal['runId'];
    final proposalId = proposal['id'];
    rows.add(
      PlannerGanttRow(
        name: name,
        workPackage: package.isEmpty ? null : package,
        days: days,
        status: status,
        activity: match,
        runId: runId is String ? runId : null,
        proposalId: proposalId is String ? proposalId : null,
        linkable:
            match != null &&
            runId is String &&
            proposalId is String &&
            proposal['status'] == 'proposed' &&
            text(proposal, 'activity').toLowerCase() ==
                match.name.trim().toLowerCase(),
      ),
    );
  }
  // Two or more rows for the same activity this week: flag every one.
  final perActivity = <String, int>{};
  for (final r in rows) {
    if (r.status == GanttRowStatus.ready) {
      final id = r.activity!.activityItemId;
      perActivity[id] = (perActivity[id] ?? 0) + 1;
    }
  }
  return (
    rows: [
      for (final r in rows)
        if (r.status == GanttRowStatus.ready &&
            perActivity[r.activity!.activityItemId]! > 1)
          PlannerGanttRow(
            name: r.name,
            workPackage: r.workPackage,
            days: r.days,
            status: GanttRowStatus.duplicateRows,
            activity: r.activity,
            runId: r.runId,
            proposalId: r.proposalId,
          )
        else
          r,
    ],
    undated: undated,
  );
}

/// What the planner shows for one site-week.
class _PlannerData {
  const _PlannerData({
    required this.view,
    required this.catalogue,
    required this.crews,
    required this.gantt,
    required this.undated,
    required this.ganttStale,
  });

  final ScheduleWeekView view;
  final ScheduleCatalogue catalogue;
  final SiteCrews crews;
  final List<PlannerGanttRow> gantt;
  final int undated;
  final bool ganttStale;
}

/// UPGRADE PHASE 1 — the Site Manager's Weekly Planner.
///
/// With several sites it opens on every project's week at a glance; tapping
/// one opens it. A site's week starts with ONE button, "Schedule work"
/// ([ScheduleWorkScreen]: what, which days, which Foremen, urgent). Below it
/// the week's Gantt activities wait for a Foreman, planned work can be
/// changed, and one action publishes the week.
///
/// Only the Site Manager owns scheduling, and only Foremen are chosen: each
/// brings their own crew. Every rule is the server's (`schedule_callable.ts`
/// and `schedule_planning_callable.ts`); refusals are shown as they are.
/// "Publish week" is the existing issue step.
class WeeklyPlannerScreen extends StatefulWidget {
  const WeeklyPlannerScreen({
    super.key,
    this.service,
    this.siteRepository,
    this.projectRepository,
    this.initialWeekStart,
    this.safetyReviewService,
  });

  final ScheduleService? service;
  final SiteRepository? siteRepository;

  /// Project names for the all-projects view; injected in tests.
  final ProjectRepository? projectRepository;

  /// P1 weekly safety review client (injected in tests).
  final SafetyReviewService? safetyReviewService;

  /// Injected in tests; otherwise the current week.
  final String? initialWeekStart;

  @override
  State<WeeklyPlannerScreen> createState() => _WeeklyPlannerScreenState();
}

class _WeeklyPlannerScreenState extends State<WeeklyPlannerScreen> {
  late final ScheduleService _service = widget.service ?? ScheduleService();
  late final SafetyReviewService _reviews =
      widget.safetyReviewService ?? SafetyReviewService();
  late String _weekStart =
      widget.initialWeekStart ?? initialScheduleWeekOf(DateTime.now());
  String? _siteId;
  Future<_PlannerData>? _data;
  bool _busy = false;
  Stream<List<Site>>? _sites;
  ProjectRepository? _projectRepository;
  Stream<List<Project>>? _projects;
  String? _sitesOrg;
  Map<String, String> _siteNames = const {};

  /// Every site's [_overviewWeek] at a glance.
  Future<List<SiteWeekSummary>>? _overview;
  String? _overviewWeek;
  String _siteQuery = '';

  Future<_PlannerData> _fetch(String org, String siteId) async {
    final results = await Future.wait<Object>([
      _service.weekView(org, siteId, _weekStart),
      _service.catalogue(org, siteId),
      _service.siteCrews(org, siteId),
    ]);
    final view = results[0] as ScheduleWeekView;
    final catalogue = results[1] as ScheduleCatalogue;
    var proposals = const <Map<Object?, Object?>>[];
    var stale = false;
    if (catalogue.baselineVersionId != null) {
      try {
        final gantt = await _service.siteGantt(org, siteId);
        final run = gantt['run'];
        stale = run is Map && run['stale'] == true;
        proposals = [
          for (final row in (gantt['activities'] as List?) ?? const [])
            if (row is Map) Map<Object?, Object?>.from(row),
        ];
      } on AppException {
        // No Gantt for this site: activities are added by hand.
      }
    }
    final planned = stale
        ? (rows: const <PlannerGanttRow>[], undated: 0)
        : plannerGanttRows(
            proposals: proposals,
            catalogue: catalogue,
            view: view,
          );
    return _PlannerData(
      view: view,
      catalogue: catalogue,
      crews: results[2] as SiteCrews,
      gantt: planned.rows,
      undated: planned.undated,
      ganttStale: stale,
    );
  }

  void _load(String org) {
    final site = _siteId;
    _data = site == null ? null : _fetch(org, site);
    if (site == null) _overviewWeek = null;
  }

  void _shiftWeek(String org, int weeks) {
    final current = DateTime.parse('${_weekStart}T00:00:00Z');
    setState(() {
      _weekStart = current
          .add(Duration(days: 7 * weeks))
          .toIso8601String()
          .substring(0, 10);
      _load(org);
    });
  }

  Future<void> _pickWeek(String org) async {
    final selected = await showDatePicker(
      context: context,
      initialDate: DateTime.parse('${_weekStart}T12:00:00'),
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
      helpText: context.l10n.wsPickWeek,
    );
    if (selected == null || !mounted) return;
    setState(() {
      _weekStart = mondayOf(selected);
      _load(org);
    });
  }

  /// Runs [act], shows [done] or the server's refusal, then reloads.
  Future<void> _run(
    String org,
    String done,
    Future<void> Function() act,
  ) async {
    setState(() => _busy = true);
    try {
      await act();
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(done)));
      }
    } on AppException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(localizedError(context.l10n, e))),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _load(org);
        });
      }
    }
  }

  /// The week's schedule id, opening the week first when needed.
  Future<String> _ensureWeek(String org, ScheduleWeekView view) async {
    if (view.hasWeek) return view.scheduleId!;
    await _service.openWeek(org, view.siteId, view.weekStart);
    return '${view.siteId}_${view.weekStart}';
  }

  /// A change to a published week needs a reason; null when cancelled.
  Future<String?> _reasonIfPublished(ScheduleWeekView view) async {
    if (!view.isIssued) return '';
    return askChangeReason(context);
  }

  @override
  Widget build(BuildContext context) {
    final session = context.watch<SessionController>();
    final org = session.activeOrganizationId;
    final l10n = context.l10n;
    if (org == null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Text(l10n.wsNotForAdmin, textAlign: TextAlign.center),
        ),
      );
    }
    if (_sites == null || _sitesOrg != org) {
      _sitesOrg = org;
      _sites =
          (widget.siteRepository ??
                  SiteRepository(
                    firestoreService: FirestoreService(),
                    organizationId: org,
                  ))
              .watchAll();
      _projectRepository =
          widget.projectRepository ??
          (Firebase.apps.isEmpty
              ? null
              : ProjectRepository(
                  firestoreService: FirestoreService(),
                  organizationId: org,
                ));
    }
    return StreamBuilder<List<Site>>(
      stream: _sites,
      builder: (context, snapshot) {
        final sites = snapshot.data ?? const <Site>[];
        if (_siteId == null && sites.length == 1) {
          _siteId = sites.single.id;
          _load(org);
        }
        _siteNames = {for (final s in sites) s.id: s.name};
        final data = _data;
        return Column(
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.all(AppSpacing.md),
                children: [
                  FeatureHeader(
                    title: l10n.wpTitle,
                    subtitle: l10n.wpSubtitle,
                    icon: Icons.calendar_month,
                    color: AppColors.projects,
                  ),
                  const SizedBox(height: AppSpacing.md),
                  if (sites.length > 1 && _siteId != null)
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            _siteNames[_siteId] ?? '',
                            style: AppTextStyles.titleLarge,
                          ),
                        ),
                        TextButton.icon(
                          onPressed: () => setState(() {
                            _siteId = null;
                            _load(org);
                          }),
                          icon: const Icon(Icons.grid_view),
                          label: Text(l10n.pwAllProjects),
                        ),
                      ],
                    ),
                  _weekNavigator(org),
                  if (_siteId == null && sites.length > 1)
                    _allProjects(org, sites),
                  if (data != null)
                    FutureBuilder<_PlannerData>(
                      future: data,
                      builder: (context, snap) {
                        if (snap.hasError) {
                          return AsyncErrorView(error: snap.error);
                        }
                        final planner = snap.data;
                        if (planner == null) {
                          return const LinearProgressIndicator();
                        }
                        return _body(context, org, planner);
                      },
                    ),
                ],
              ),
            ),
            if (data != null)
              FutureBuilder<_PlannerData>(
                future: data,
                builder: (context, snap) {
                  final planner = snap.data;
                  if (planner == null) return const SizedBox.shrink();
                  return _publishBar(context, org, planner);
                },
              ),
          ],
        );
      },
    );
  }

  /// Every project's week: what is published, what still needs a Foreman.
  Widget _allProjects(String org, List<Site> sites) {
    if (_overviewWeek != _weekStart) {
      _overviewWeek = _weekStart;
      _overview = _service.overview(org, _weekStart);
      _projects = _projectRepository?.watchAll();
    }
    final l10n = context.l10n;
    return StreamBuilder<List<Project>>(
      stream: _projects,
      builder: (context, projects) => FutureBuilder<List<SiteWeekSummary>>(
        future: _overview,
        builder: (context, snap) {
          final summaries = {
            for (final s in snap.data ?? const <SiteWeekSummary>[]) s.siteId: s,
          };
          final names = {
            for (final p in projects.data ?? const <Project>[]) p.id: p.name,
          };
          final query = _siteQuery.trim().toLowerCase();
          final shown = [
            for (final s in sites)
              if (query.isEmpty ||
                  s.name.toLowerCase().contains(query) ||
                  (names[s.projectId] ?? '').toLowerCase().contains(query))
                s,
          ]..sort((a, b) => a.name.compareTo(b.name));
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(l10n.pwAllProjectsHint, style: AppTextStyles.bodyMedium),
              const SizedBox(height: AppSpacing.sm),
              if (sites.length > 6) ...[
                TextField(
                  decoration: InputDecoration(
                    prefixIcon: const Icon(Icons.search),
                    hintText: l10n.pwSearchProjects,
                    border: const OutlineInputBorder(),
                    isDense: true,
                  ),
                  onChanged: (value) => setState(() => _siteQuery = value),
                ),
                const SizedBox(height: AppSpacing.sm),
              ],
              // A site opens even when the overview could not be read.
              if (snap.hasError)
                AsyncErrorView(error: snap.error)
              else if (!snap.hasData)
                const LinearProgressIndicator()
              else ...[
                WorkCalendar(
                  weekStart: _weekStart,
                  today: DateTime.now().toIso8601String().substring(0, 10),
                  sites: [
                    for (final site in shown)
                      (
                        id: site.id,
                        name: site.name,
                        work: summaries[site.id]?.work ?? const [],
                      ),
                  ],
                  onOpenSite: (id) => _openSite(org, id),
                ),
                const SizedBox(height: AppSpacing.md),
              ],
              for (final site in shown)
                _siteCard(org, site, names[site.projectId], summaries[site.id]),
            ],
          );
        },
      ),
    );
  }

  Widget _siteCard(
    String org,
    Site site,
    String? projectName,
    SiteWeekSummary? week,
  ) {
    final l10n = context.l10n;
    final published = week?.status == 'issued';
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
      child: AccentCard(
        key: ValueKey('site-${site.id}'),
        color: week == null || !week.hasPlan
            ? AppColors.primaryBright
            : week.needForeman > 0
            ? AppColors.warning
            : published
            ? AppColors.success
            : AppColors.projects,
        icon: Icons.location_city,
        title: site.name,
        body: projectName == null || projectName == site.name
            ? null
            : projectName,
        badges: [
          if (week != null && !week.hasPlan)
            AccentBadge(label: l10n.pwNoPlanYet, color: AppColors.primaryBright)
          else if (week != null) ...[
            AccentBadge(
              label: published
                  ? l10n.wpPublished
                  : week.status == 'draft'
                  ? l10n.wpDraft
                  : l10n.wpNotStarted,
              color: published ? AppColors.success : AppColors.projects,
            ),
            AccentBadge(
              label: l10n.pwActivitiesCount(week.activities),
              color: AppColors.primaryBright,
            ),
            if (week.needForeman > 0)
              AccentBadge(
                label: l10n.pwNeedForeman(week.needForeman),
                color: AppColors.warning,
              ),
            if (week.urgent > 0)
              AccentBadge(
                label: l10n.pwUrgentCount(week.urgent),
                color: AppColors.stop,
              ),
          ],
        ],
        trailing: const Icon(Icons.chevron_right),
        onTap: () => _openSite(org, site.id),
      ),
    );
  }

  void _openSite(String org, String siteId) => setState(() {
    _siteId = siteId;
    _load(org);
  });

  Widget _weekNavigator(String org) {
    final l10n = context.l10n;
    return Row(
      children: [
        IconButton(
          tooltip: l10n.wsPrevWeek,
          icon: const Icon(Icons.chevron_left),
          onPressed: () => _shiftWeek(org, -1),
        ),
        Expanded(
          child: TextButton.icon(
            onPressed: () => _pickWeek(org),
            icon: const Icon(Icons.calendar_month_outlined),
            label: Text(
              l10n.wsWeekOf(_weekStart),
              style: AppTextStyles.titleLarge,
              textAlign: TextAlign.center,
            ),
            style: TextButton.styleFrom(minimumSize: const Size.fromHeight(48)),
          ),
        ),
        IconButton(
          tooltip: l10n.wsNextWeek,
          icon: const Icon(Icons.chevron_right),
          onPressed: () => _shiftWeek(org, 1),
        ),
      ],
    );
  }

  Widget _body(BuildContext context, String org, _PlannerData data) {
    final l10n = context.l10n;
    final view = data.view;
    final stale = view.hasWeek && !view.onCurrentBaseline;
    final rebaseTrouble =
        view.rebaseStatus == 'failed' || view.rebaseStatus == 'pending';
    final canEdit = !stale && data.catalogue.baselineVersionId != null;
    final planned = [
      for (final e in view.entries)
        if (e.isScheduled) e,
    ];
    final other = [
      for (final e in view.entries)
        if (!e.isScheduled) e,
    ];
    final ready = [
      for (final r in data.gantt)
        if (r.status == GanttRowStatus.ready) r,
    ];
    final attention = [
      for (final r in data.gantt)
        if (r.status != GanttRowStatus.ready) r,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FilledButton.icon(
          key: const ValueKey('schedule-work'),
          style: FilledButton.styleFrom(
            minimumSize: const Size.fromHeight(56),
            backgroundColor: AppColors.projects,
            foregroundColor: AppColors.onColor(AppColors.projects),
          ),
          onPressed: _busy || !canEdit ? null : () => _scheduleWork(org, data),
          icon: const Icon(Icons.add_circle_outline),
          label: Text(l10n.pwTitle),
        ),
        const SizedBox(height: AppSpacing.sm),
        Wrap(
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.xs,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            OutlinedButton.icon(
              onPressed: _busy ? null : () => _openCrews(context, org, data),
              icon: const Icon(Icons.groups_outlined),
              label: Text(l10n.wpCrews),
            ),
            Chip(
              label: Text(
                view.isIssued
                    ? l10n.wpPublished
                    : view.hasWeek
                    ? l10n.wpDraft
                    : l10n.wpNotStarted,
              ),
            ),
            if (data.catalogue.baselineVersionNumber != null)
              Chip(
                label: Text(
                  l10n.wsBaselineV('${data.catalogue.baselineVersionNumber}'),
                ),
              ),
          ],
        ),
        if (data.catalogue.baselineVersionId == null)
          _notice(
            AppColors.warning,
            Icons.menu_book_outlined,
            l10n.wpNoBaselineTitle,
            l10n.wpNoBaselineBody,
          ),
        if (stale || rebaseTrouble)
          Padding(
            padding: const EdgeInsets.only(top: AppSpacing.sm),
            child: AccentCard(
              color: AppColors.stop,
              icon: Icons.sync_problem,
              title: stale ? l10n.wsSuperseded : l10n.wsSwitchPending,
              body:
                  '${l10n.wsSwitchBody('${view.currentBaselineVersion ?? '-'}')}'
                  '${view.rebaseError == null ? '' : l10n.wsLastError(view.rebaseError!)}',
              actions: [
                TextButton(
                  onPressed: _busy
                      ? null
                      : () => _run(
                          org,
                          l10n.wsSwitchDone,
                          () => _service.retrySwitchOver(org, view.siteId),
                        ),
                  child: Text(l10n.wsRetrySwitch),
                ),
              ],
            ),
          ),
        if (data.ganttStale)
          _notice(
            AppColors.warning,
            Icons.timeline,
            l10n.wpGanttStaleTitle,
            l10n.wpGanttStaleBody,
          ),
        if (view.isIssued)
          _notice(
            AppColors.success,
            Icons.verified_outlined,
            l10n.wpPublishedTitle,
            l10n.wpPublishedBody,
          ),
        const SizedBox(height: AppSpacing.md),
        if (planned.isNotEmpty) ...[
          WorkCalendar(
            weekStart: view.weekStart,
            today: view.today,
            sites: [
              (
                id: view.siteId,
                name: null,
                work: [
                  for (final e in planned)
                    PlannedDayWork(
                      name: e.activityName,
                      days: e.days,
                      urgent: e.urgent,
                      needsForeman: e.foremanUid.isEmpty,
                    ),
                ],
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
        ],
        if (ready.isNotEmpty) ...[
          _sectionTitle(l10n.wpToPlan(ready.length), Icons.timeline),
          for (final row in ready) _readyCard(context, org, data, row, canEdit),
        ],
        _sectionTitle(l10n.wpPlanned(planned.length), Icons.event_available),
        if (planned.isEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.sm),
            child: Text(
              ready.isEmpty ? l10n.wpNothingPlannedNoGantt : l10n.wpNothingYet,
              style: AppTextStyles.bodyMedium,
            ),
          ),
        for (var i = 0; i < planned.length; i++)
          _entryCard(context, org, data, planned, i, canEdit),
        if (attention.isNotEmpty || data.undated > 0) ...[
          _sectionTitle(
            l10n.wpNeedsAttention(attention.length + data.undated),
            Icons.report_gmailerrorred,
          ),
          for (final row in attention)
            _attentionCard(context, org, data, row, canEdit),
          if (data.undated > 0)
            Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.sm),
              child: Text(
                l10n.wpUndated(data.undated),
                style: AppTextStyles.bodyMedium,
              ),
            ),
        ],
        for (final e in other) _otherCard(context, view, e),
        const SizedBox(height: AppSpacing.md),
        Text(
          l10n.wsTimeZone(view.timeZone, view.today),
          style: AppTextStyles.bodyMedium,
        ),
      ],
    );
  }

  Widget _notice(Color color, IconData icon, String title, String body) =>
      Padding(
        padding: const EdgeInsets.only(top: AppSpacing.sm),
        child: AccentCard(color: color, icon: icon, title: title, body: body),
      );

  Widget _sectionTitle(String title, IconData icon) => Padding(
    padding: const EdgeInsets.only(top: AppSpacing.sm, bottom: AppSpacing.sm),
    child: Row(
      children: [
        Icon(icon, color: AppColors.projects),
        const SizedBox(width: AppSpacing.sm),
        Expanded(child: Text(title, style: AppTextStyles.titleLarge)),
      ],
    ),
  );

  /// Bottom sheet: choose one Foreman (with their crew size).
  Future<String?> _chooseForeman(SiteCrews crews, {String? current}) {
    final l10n = context.l10n;
    return showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheet) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: SingleChildScrollView(
            child: crews.foremen.isEmpty
                ? Text(l10n.wpNoForemen, style: AppTextStyles.bodyMedium)
                : ChoiceList<String>(
                    label: l10n.wpChooseForeman,
                    items: [
                      for (final f in crews.foremen)
                        ChoiceItem(
                          value: f.uid,
                          title: f.name,
                          subtitle: l10n.wpCrewCount(
                            crews.crewOf(f.uid).length,
                          ),
                          icon: Icons.engineering,
                        ),
                    ],
                    selected: current,
                    onChanged: (uid) => Navigator.of(sheet).pop(uid),
                  ),
          ),
        ),
      ),
    );
  }

  /// Bottom sheet: add or remove individuals for one activity.
  Future<List<String>?> _adjustCrew(SiteCrews crews, List<String> current) {
    final l10n = context.l10n;
    var selected = {...current};
    return showModalBottomSheet<List<String>>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheet) => StatefulBuilder(
        builder: (context, setSheet) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.md),
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(l10n.wpAdjustCrewHint, style: AppTextStyles.bodyMedium),
                  const SizedBox(height: AppSpacing.sm),
                  MultiChoiceList<String>(
                    label: l10n.wpCrewLabel,
                    items: [
                      for (final w in crews.workers)
                        ChoiceItem(
                          value: w.uid,
                          title: w.name,
                          subtitle: w.primaryForemanUid == null
                              ? l10n.wpNoPrimaryForeman
                              : l10n.wpPrimaryForemanIs(
                                  crews.nameOf(w.primaryForemanUid!),
                                ),
                        ),
                    ],
                    selected: selected,
                    onChanged: (next) => setSheet(() => selected = next),
                  ),
                  const SizedBox(height: AppSpacing.md),
                  FilledButton(
                    onPressed: () =>
                        Navigator.of(sheet).pop(selected.toList()..sort()),
                    child: Text(l10n.wpSaveCrew),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _readyCard(
    BuildContext context,
    String org,
    _PlannerData data,
    PlannerGanttRow row,
    bool canEdit,
  ) {
    final l10n = context.l10n;
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
      child: AccentCard(
        key: ValueKey('plan-${row.activity!.activityItemId}'),
        color: AppColors.projects,
        icon: Icons.timeline,
        title: row.name,
        badges: [
          AccentBadge(label: l10n.wpFromGantt, color: AppColors.projects),
        ],
        details: [
          AccentDetail(icon: Icons.event, text: daysLabel(context, row.days)),
          if (row.workPackage != null)
            AccentDetail(icon: Icons.folder_outlined, text: row.workPackage!),
        ],
        actions: [
          FilledButton.icon(
            onPressed: _busy || !canEdit
                ? null
                : () => _planGanttRow(context, org, data, row),
            icon: const Icon(Icons.engineering),
            label: Text(l10n.wpAssignForeman),
          ),
        ],
      ),
    );
  }

  Future<void> _planGanttRow(
    BuildContext context,
    String org,
    _PlannerData data,
    PlannerGanttRow row,
  ) async {
    final foreman = await _chooseForeman(data.crews);
    if (foreman == null || !mounted) return;
    final l10n = this.context.l10n;
    await _run(org, l10n.wpPlannedDone(row.name), () async {
      final scheduleId = await _ensureWeek(org, data.view);
      await _service.scheduleActivity(
        organizationId: org,
        scheduleId: scheduleId,
        activityItemId: row.activity!.activityItemId,
        days: row.days,
        foremanUid: foreman,
        ganttRunId: row.linkable ? row.runId : null,
        ganttProposalId: row.linkable ? row.proposalId : null,
      );
    });
  }

  Widget _entryCard(
    BuildContext context,
    String org,
    _PlannerData data,
    List<ScheduleEntry> planned,
    int index,
    bool canEdit,
  ) {
    final l10n = context.l10n;
    final view = data.view;
    final e = planned[index];
    final cleared = e.clearance.executable;
    final editable = canEdit && !e.isMakeSafe;
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
      child: AccentCard(
        key: ValueKey('entry-${e.entryId}'),
        color: e.isMakeSafe
            ? AppColors.stop
            : e.foremanUid.isEmpty
            ? AppColors.warning
            : cleared
            ? AppColors.success
            : AppColors.warning,
        icon: e.isMakeSafe ? Icons.construction : Icons.engineering,
        title: e.activityName,
        badges: [
          if (e.urgent)
            AccentBadge(label: l10n.pwUrgent, color: AppColors.stop),
          if (e.isMakeSafe)
            AccentBadge(label: l10n.wpMakeSafe, color: AppColors.stop),
          if (e.isManual)
            AccentBadge(label: l10n.pwNotInPlan, color: AppColors.warning),
          if (e.foremanUid.isEmpty)
            AccentBadge(label: l10n.wsForemanNeeded, color: AppColors.warning)
          else
            AccentBadge(
              label: cleared ? l10n.wsCleared : l10n.wsNotCleared,
              color: cleared ? AppColors.success : AppColors.hazards,
            ),
          if (e.clearance.outstandingBriefings.isNotEmpty)
            AccentBadge(
              label: l10n.wsBriefingsOutstanding(
                e.clearance.outstandingBriefings.length,
              ),
              color: AppColors.warning,
            ),
          // P1: the Safety Officer's weekly review; the Site Manager sees
          // its state and responds to findings.
          if (e.safetyReview != null && e.safetyReview!.applies) ...[
            AccentBadge(
              label: localizedReviewStatus(l10n, e.safetyReview!.status),
              color: e.safetyReview!.status == 'reviewed'
                  ? AppColors.success
                  : AppColors.riskAssessments,
            ),
            if (e.safetyReview!.openBlocking > 0)
              AccentBadge(
                label: l10n.wsBlockingFindings(e.safetyReview!.openBlocking),
                color: AppColors.stop,
              ),
          ],
        ],
        details: [
          AccentDetail(icon: Icons.event, text: daysLabel(context, e.days)),
          if (e.subActivities.isNotEmpty)
            AccentDetail(
              icon: Icons.checklist,
              text: l10n.pwSubActivities(e.subActivities.join(', ')),
            ),
          AccentDetail(
            icon: Icons.engineering,
            text: e.foremanUid.isEmpty
                ? l10n.wsForemanAssign
                : l10n.wsForeman(view.nameOf(e.foremanUid)),
          ),
          AccentDetail(
            icon: Icons.groups,
            text: l10n.wpCrewCount(e.crewUids.length),
          ),
          if (e.manualControls != null)
            AccentDetail(
              icon: Icons.shield_outlined,
              text: l10n.pwControls(e.manualControls!),
            ),
          for (final r in e.clearance.reasons)
            AccentDetail(icon: Icons.block, text: r),
          if (e.makeSafeReason != null)
            AccentDetail(
              icon: Icons.construction,
              text: l10n.wsMakeSafeReason(e.makeSafeReason!),
            ),
          if (e.manualReason != null)
            AccentDetail(icon: Icons.edit_note, text: e.manualReason!),
        ],
        actions: [
          if (editable)
            FilledButton.tonalIcon(
              onPressed: _busy
                  ? null
                  : () => _changeForeman(context, org, data, e),
              icon: const Icon(Icons.engineering),
              label: Text(
                e.foremanUid.isEmpty
                    ? l10n.wpAssignForeman
                    : l10n.wpChangeForeman,
              ),
            ),
          if (editable && e.foremanUid.isNotEmpty)
            TextButton.icon(
              onPressed: _busy
                  ? null
                  : () => _changeCrew(context, org, data, e),
              icon: const Icon(Icons.group_add_outlined),
              label: Text(l10n.wpAdjustCrew),
            ),
          if (e.safetyReview != null && view.hasWeek)
            TextButton.icon(
              onPressed: () async {
                await Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => SafetyReviewScreen(
                      organizationId: org,
                      scheduleId: view.scheduleId!,
                      entryId: e.entryId,
                      service: _reviews,
                    ),
                  ),
                );
                if (mounted) setState(() => _load(org));
              },
              icon: const Icon(Icons.fact_check_outlined),
              label: Text(l10n.wsSafetyReview),
            ),
          if (canEdit)
            PopupMenuButton<String>(
              tooltip: l10n.wpMore,
              enabled: !_busy,
              onSelected: (choice) =>
                  _more(context, org, data, planned, index, choice),
              itemBuilder: (_) => [
                if (editable)
                  PopupMenuItem(value: 'edit', child: Text(l10n.wpEditDays)),
                if (editable)
                  PopupMenuItem(
                    value: 'urgent',
                    child: Text(
                      e.urgent ? l10n.pwUnmarkUrgent : l10n.pwMarkUrgent,
                    ),
                  ),
                if (editable && index > 0)
                  PopupMenuItem(value: 'up', child: Text(l10n.wsMoveUp)),
                if (editable && index < planned.length - 1)
                  PopupMenuItem(value: 'down', child: Text(l10n.wsMoveDown)),
                PopupMenuItem(value: 'cancel', child: Text(l10n.wsCancelWork)),
              ],
            ),
        ],
      ),
    );
  }

  Future<void> _changeForeman(
    BuildContext context,
    String org,
    _PlannerData data,
    ScheduleEntry e,
  ) async {
    final foreman = await _chooseForeman(
      data.crews,
      current: e.foremanUid.isEmpty ? null : e.foremanUid,
    );
    if (foreman == null || foreman == e.foremanUid || !mounted) return;
    // People added to THIS activity on top of the old Foreman's crew are
    // never dropped silently: the Site Manager confirms the new crew.
    final usual = data.crews.crewOf(e.foremanUid).toSet();
    final added = [
      for (final uid in e.crewUids)
        if (!usual.contains(uid)) uid,
    ];
    var crew = data.crews.crewOf(foreman);
    if (added.isNotEmpty) {
      final confirmed = await _adjustCrew(
        data.crews,
        {...crew, ...added}.toList(),
      );
      if (confirmed == null || !mounted) return;
      crew = confirmed;
    }
    final reason = await _reasonIfPublished(data.view);
    if (reason == null || !mounted) return;
    await _run(
      org,
      this.context.l10n.wsChanged,
      () => _service.changeActivity(
        organizationId: org,
        scheduleId: data.view.scheduleId!,
        entryId: e.entryId,
        foremanUid: foreman,
        crewUids: crew,
        reason: reason.isEmpty ? null : reason,
      ),
    );
  }

  Future<void> _changeCrew(
    BuildContext context,
    String org,
    _PlannerData data,
    ScheduleEntry e,
  ) async {
    final crew = await _adjustCrew(data.crews, e.crewUids);
    if (crew == null || !mounted) return;
    if ((List.of(e.crewUids)..sort()).join(',') == crew.join(',')) return;
    final reason = await _reasonIfPublished(data.view);
    if (reason == null || !mounted) return;
    await _run(
      org,
      this.context.l10n.wsChanged,
      () => _service.changeActivity(
        organizationId: org,
        scheduleId: data.view.scheduleId!,
        entryId: e.entryId,
        crewUids: crew,
        reason: reason.isEmpty ? null : reason,
      ),
    );
  }

  Future<void> _more(
    BuildContext context,
    String org,
    _PlannerData data,
    List<ScheduleEntry> planned,
    int index,
    String choice,
  ) async {
    final view = data.view;
    final e = planned[index];
    final l10n = context.l10n;
    switch (choice) {
      case 'edit':
        final form = await showChangeWorkForm(
          context,
          entry: e,
          weekDays: view.days,
          today: view.today,
          suggestions:
              data.catalogue.activities
                  .where((a) => a.activityItemId == e.activityItemId)
                  .firstOrNull
                  ?.subActivities ??
              const [],
        );
        if (form == null || !mounted) return;
        final reason = await _reasonIfPublished(view);
        if (reason == null || !mounted) return;
        await _run(
          org,
          l10n.wsChanged,
          () => _service.changeActivity(
            organizationId: org,
            scheduleId: view.scheduleId!,
            entryId: e.entryId,
            days: form.days,
            subActivities: form.subActivities,
            reason: reason.isEmpty ? null : reason,
          ),
        );
      case 'urgent':
        await _run(
          org,
          l10n.wsChanged,
          () => _service.changeActivity(
            organizationId: org,
            scheduleId: view.scheduleId!,
            entryId: e.entryId,
            urgent: !e.urgent,
          ),
        );
      case 'up':
      case 'down':
        final reason = await _reasonIfPublished(view);
        if (reason == null || !mounted) return;
        final order = [for (final x in planned) x.entryId];
        final moved = order.removeAt(index);
        order.insert(index + (choice == 'up' ? -1 : 1), moved);
        await _run(
          org,
          l10n.wsOrderChanged,
          () => _service.resequence(
            org,
            view.scheduleId!,
            order,
            reason: reason.isEmpty ? null : reason,
          ),
        );
      case 'cancel':
        final reason = await askChangeReason(context, title: l10n.wsCancelWork);
        if (reason == null || !mounted) return;
        await _run(
          org,
          l10n.wsCancelledDone,
          () =>
              _service.cancelActivity(org, view.scheduleId!, e.entryId, reason),
        );
    }
  }

  Widget _attentionCard(
    BuildContext context,
    String org,
    _PlannerData data,
    PlannerGanttRow row,
    bool canEdit,
  ) {
    final l10n = context.l10n;
    final why = switch (row.status) {
      GanttRowStatus.noMatch => [l10n.wpNoMatch],
      GanttRowStatus.multipleMatches => [l10n.wpMultipleMatches],
      GanttRowStatus.duplicateRows => [l10n.wpDuplicateRows],
      GanttRowStatus.blocked => row.activity?.blockMessages ?? const [],
      GanttRowStatus.ready => const <String>[],
    };
    final card = AccentCard(
      color: AppColors.warning,
      icon: Icons.warning_amber,
      title: row.name,
      details: [
        AccentDetail(icon: Icons.event, text: daysLabel(context, row.days)),
        for (final reason in why)
          AccentDetail(icon: Icons.info_outline, text: reason),
      ],
    );
    // Two extracted activities can share one name (two "WP-01"s).
    // The row is ambiguous BY NAME, but the Site Manager can still
    // plan it: tap to choose exactly which published activity (by
    // ID) this row is. One entry per tap; the row stays listed
    // until its duplicates are each planned or the week covers them.
    if (row.status != GanttRowStatus.multipleMatches || !canEdit) {
      return Padding(
        padding: const EdgeInsets.only(bottom: AppSpacing.sm),
        child: card,
      );
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
      child: InkWell(
        onTap: _busy ? null : () => _planDuplicate(context, org, data, row),
        child: card,
      ),
    );
  }

  /// Chooses WHICH of the same-named published activities a Gantt
  /// row means (by ID, never by name), then plans it like any
  /// ready row — without carrying the Gantt link, which the server
  /// would reject for an ambiguous name.
  Future<void> _planDuplicate(
    BuildContext context,
    String org,
    _PlannerData data,
    PlannerGanttRow row,
  ) async {
    final l10n = context.l10n;
    final candidates = data.catalogue.activities
        .where(
          (a) =>
              a.name.trim().toLowerCase() == row.name.trim().toLowerCase() &&
              a.blockMessages.isEmpty,
        )
        .toList();
    if (candidates.isEmpty) return;
    final chosen = await showDialog<CatalogueActivity>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(row.name),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final a in candidates)
                ListTile(
                  title: Text(a.name),
                  subtitle: Text(
                    [
                      if (a.requirements.workPackageName != null)
                        a.requirements.workPackageName!,
                      if ((a.requirements.trade ?? '').isNotEmpty)
                        a.requirements.trade!,
                    ].join(' · '),
                  ),
                  onTap: () => Navigator.of(dialogContext).pop(a),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(l10n.commonCancel),
          ),
        ],
      ),
    );
    if (chosen == null || !mounted || !context.mounted) return;
    await _planGanttRow(
      context,
      org,
      data,
      PlannerGanttRow(
        name: row.name,
        days: row.days,
        status: GanttRowStatus.ready,
        workPackage: row.workPackage,
        activity: chosen,
        runId: row.runId,
        proposalId: row.proposalId,
      ),
    );
  }

  Widget _otherCard(
    BuildContext context,
    ScheduleWeekView view,
    ScheduleEntry e,
  ) {
    final l10n = context.l10n;
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
      child: AccentCard(
        color: AppColors.primaryBright,
        icon: Icons.event_busy,
        title: e.activityName,
        dimmed: true,
        badges: [AccentBadge(label: e.status, color: AppColors.primaryBright)],
        details: [
          AccentDetail(icon: Icons.event, text: daysLabel(context, e.days)),
          if (e.cancellationReason != null)
            AccentDetail(
              icon: Icons.cancel_outlined,
              text: l10n.wsCancelled(e.cancellationReason!),
            ),
        ],
      ),
    );
  }

  /// Opens the planning page, then shows the week the new work is in.
  Future<void> _scheduleWork(String org, _PlannerData data) async {
    final week = await Navigator.of(context).push<String>(
      MaterialPageRoute(
        builder: (_) => ScheduleWorkScreen(
          organizationId: org,
          siteId: data.view.siteId,
          siteName: _siteNames[data.view.siteId] ?? '',
          today: data.view.today,
          catalogue: data.catalogue,
          crews: data.crews,
          service: _service,
        ),
      ),
    );
    if (!mounted) return;
    setState(() {
      _weekStart = week ?? _weekStart;
      _load(org);
    });
  }

  Future<void> _openCrews(
    BuildContext context,
    String org,
    _PlannerData data,
  ) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => SiteCrewsScreen(
          organizationId: org,
          siteId: data.view.siteId,
          service: _service,
        ),
      ),
    );
    if (mounted) setState(() => _load(org));
  }

  Widget _publishBar(BuildContext context, String org, _PlannerData data) {
    final l10n = context.l10n;
    final view = data.view;
    final scheduled = view.entries.where((e) => e.isScheduled).toList();
    final stale = view.hasWeek && !view.onCurrentBaseline;
    final canPublish =
        view.hasWeek && !view.isIssued && !stale && scheduled.isNotEmpty;
    if (view.isIssued) return const SizedBox.shrink();
    final hint = scheduled.isEmpty
        ? l10n.wpPublishNeedsWork
        : l10n.wpPublishReady(scheduled.length);
    return Material(
      elevation: 8,
      color: Theme.of(context).colorScheme.surface,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.md,
            AppSpacing.sm,
            AppSpacing.md,
            AppSpacing.sm,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                hint,
                style: AppTextStyles.bodyMedium,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: AppSpacing.xs),
              FilledButton.icon(
                key: const ValueKey('publish-week'),
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(52),
                ),
                onPressed: _busy || !canPublish
                    ? null
                    : () => _publish(context, org, data),
                icon: const Icon(Icons.send),
                label: Text(l10n.wpPublishWeek),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _publish(
    BuildContext context,
    String org,
    _PlannerData data,
  ) async {
    final l10n = context.l10n;
    final view = data.view;
    final scheduled = view.entries.where((e) => e.isScheduled).toList();
    final missing = [
      for (final e in scheduled)
        if (e.foremanUid.isEmpty) e.activityName,
    ];
    final people = {
      for (final e in scheduled) ...[
        if (e.foremanUid.isNotEmpty) e.foremanUid,
        ...e.crewUids,
      ],
    };
    final confirmed = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheet) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(l10n.wpPublishTitle, style: AppTextStyles.titleLarge),
                const SizedBox(height: AppSpacing.sm),
                Text(
                  l10n.wpPublishSummary(scheduled.length, people.length),
                  style: AppTextStyles.bodyMedium,
                ),
                if (missing.isNotEmpty) ...[
                  const SizedBox(height: AppSpacing.sm),
                  AccentCard(
                    color: AppColors.warning,
                    icon: Icons.engineering,
                    title: l10n.wpPublishMissingForeman(missing.length),
                    details: [
                      for (final name in missing)
                        AccentDetail(icon: Icons.chevron_right, text: name),
                    ],
                  ),
                ] else ...[
                  const SizedBox(height: AppSpacing.sm),
                  Text(l10n.wpPublishAfter, style: AppTextStyles.bodyMedium),
                ],
                const SizedBox(height: AppSpacing.md),
                FilledButton(
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(52),
                  ),
                  onPressed: missing.isNotEmpty
                      ? null
                      : () => Navigator.of(sheet).pop(true),
                  child: Text(l10n.wpPublishWeek),
                ),
                TextButton(
                  onPressed: () => Navigator.of(sheet).pop(false),
                  child: Text(l10n.wpNotYet),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (confirmed != true || !mounted) return;
    await _run(
      org,
      this.context.l10n.wpPublishedDone,
      () => _service.issueWeek(org, view.scheduleId!),
    );
  }
}
