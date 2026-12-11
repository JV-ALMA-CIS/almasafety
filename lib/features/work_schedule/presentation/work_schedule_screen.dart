import '../../../l10n/safety_labels.dart';
import '../../../l10n/l10n.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/errors/app_exception.dart';
import '../../../core/services/firestore_service.dart';
import '../../../core/services/session_controller.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/widgets/accent_card.dart';
import '../../../core/widgets/choice_list.dart';
import '../../../core/widgets/feature_header.dart';
import '../../authentication/domain/app_role.dart';
import '../../authentication/domain/membership.dart';
import '../../organizations/data/site_repository.dart';
import '../../organizations/domain/site.dart';
import '../../safety_plans/presentation/safety_plan_dialogs.dart';
import '../data/safety_review_service.dart';
import '../data/schedule_service.dart';
import '../domain/schedule_models.dart';
import 'safety_review_screen.dart';
import 'schedule_dialogs.dart';
import '../../../core/widgets/async_error_view.dart';

/// The Monday of the week containing [date] — used only to NAVIGATE
/// between weeks. Every date rule is checked by the server in the site's
/// own time zone.
String mondayOf(DateTime date) {
  final day = DateTime.utc(date.year, date.month, date.day);
  final monday = day.subtract(Duration(days: day.weekday - 1));
  return monday.toIso8601String().substring(0, 10);
}

/// Open next week's calendar any day so managers can stage upcoming work
/// while the current week is already in progress.
String initialScheduleWeekOf(DateTime date) =>
    mondayOf(date.add(Duration(days: 8 - date.weekday)));

/// R3 — the work schedule.
///
///  - Site Manager: plans any site's weeks (open, schedule, change,
///    cancel, reorder, issue) and retries a failed schedule switch-over.
///  - Safety Officer: every site's schedule read-only, and the urgent
///    make-safe records for independent review.
///  - Foreman / Worker: the work they are assigned to, read-only.
///  - The system-only Admin has no access (the route refuses it).
///
/// Every status, block, clearance and outstanding briefing shown comes
/// from `getScheduleWeekView`; every action is an R3 callable whose
/// refusal is shown as it is.
class WorkScheduleScreen extends StatefulWidget {
  const WorkScheduleScreen({
    super.key,
    this.service,
    this.siteRepository,
    this.initialWeekStart,
    this.safetyReviewService,
  });

  final ScheduleService? service;

  /// P1 weekly safety review client (injected in tests).
  final SafetyReviewService? safetyReviewService;
  final SiteRepository? siteRepository;

  /// Injected in tests; otherwise this week.
  final String? initialWeekStart;

  @override
  State<WorkScheduleScreen> createState() => _WorkScheduleScreenState();
}

class _WorkScheduleScreenState extends State<WorkScheduleScreen> {
  late final ScheduleService _service = widget.service ?? ScheduleService();
  late final SafetyReviewService _reviews =
      widget.safetyReviewService ?? SafetyReviewService();
  int _queueGeneration = 0;
  late String _weekStart =
      widget.initialWeekStart ?? initialScheduleWeekOf(DateTime.now());
  String? _siteId;
  String? _catalogueSiteId;
  String? _catalogueBaselineVersionId;
  Future<ScheduleWeekView>? _view;
  Future<ScheduleCatalogue>? _catalogue;
  Future<Map<Object?, Object?>>? _gantt;
  String? _ganttBaselineKey;
  Future<List<MakeSafeRecord>>? _makeSafe;
  bool _busy = false;

  void _load(String org) {
    final site = _siteId;
    _view = site == null ? null : _service.weekView(org, site, _weekStart);
  }

  void _loadCatalogue(String org) {
    final site = _siteId;
    _catalogue = site == null ? null : _service.catalogue(org, site);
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
          if (_catalogue != null) _loadCatalogue(org);
          if (_makeSafe != null) _makeSafe = _service.makeSafeRecords(org);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = context.watch<SessionController>();
    final org = session.activeOrganizationId;
    final membership = session.activeMembership;
    if (session.profile?.isPlatformAdministrator == true ||
        org == null ||
        membership == null ||
        membership.status != MembershipStatus.active) {
      return Center(
        child: Padding(
          padding: EdgeInsets.all(AppSpacing.lg),
          child: Text(
            context.l10n.wsNotForAdmin,
            style: AppTextStyles.bodyMedium,
            textAlign: TextAlign.center,
          ),
        ),
      );
    }
    final isOfficer = membership.role == AppRole.safetyOfficer;
    final isSiteManager = membership.role == AppRole.siteManager;
    final crewOnly =
        membership.role == AppRole.foreman || membership.role == AppRole.worker;
    if (isOfficer && _makeSafe == null) {
      _makeSafe = _service.makeSafeRecords(org);
    }
    final repository =
        widget.siteRepository ??
        SiteRepository(
          firestoreService: FirestoreService(),
          organizationId: org,
        );
    final sites = crewOnly
        ? repository.watchByIds(membership.siteIds)
        : repository.watchAll();

    return StreamBuilder<List<Site>>(
      stream: sites,
      builder: (context, snapshot) {
        final list = snapshot.data ?? const <Site>[];
        if (_siteId == null && list.length == 1) {
          _siteId = list.single.id;
          _load(org);
        }
        final selectedSite = list
            .where((site) => site.id == _siteId)
            .firstOrNull;
        if (isSiteManager &&
            selectedSite != null &&
            (_catalogueSiteId != selectedSite.id ||
                _catalogueBaselineVersionId !=
                    selectedSite.activeBaselineVersionId)) {
          _catalogueSiteId = selectedSite.id;
          _catalogueBaselineVersionId = selectedSite.activeBaselineVersionId;
          _loadCatalogue(org);
        }
        final l10n = context.l10n;
        final ganttKey = selectedSite == null
            ? null
            : '${selectedSite.activeBaselinePlanId}/'
                  '${selectedSite.activeBaselineVersionId}';
        if (isSiteManager &&
            selectedSite != null &&
            selectedSite.activeBaselinePlanId != null &&
            selectedSite.activeBaselineVersionId != null &&
            _ganttBaselineKey != ganttKey) {
          _ganttBaselineKey = ganttKey;
          _gantt = _service.ganttProposals(
            organizationId: org,
            planId: selectedSite.activeBaselinePlanId!,
            versionId: selectedSite.activeBaselineVersionId!,
            siteId: selectedSite.id,
          );
        }
        return ListView(
          padding: const EdgeInsets.all(AppSpacing.md),
          children: [
            FeatureHeader(
              title: l10n.wsTitle,
              subtitle: crewOnly
                  ? l10n.wsSubCrew
                  : isOfficer
                  ? l10n.wsSubOfficer
                  : l10n.wsSubManager,
              icon: Icons.calendar_month,
              color: AppColors.projects,
            ),
            const SizedBox(height: AppSpacing.md),
            ChoiceList<String>(
              label: l10n.wsSite,
              items: [
                for (final s in list) ChoiceItem(value: s.id, title: s.name),
              ],
              selected: _siteId,
              onChanged: (v) => setState(() {
                _siteId = v;
                _catalogueSiteId = null;
                _ganttBaselineKey = null;
                _gantt = null;
                _load(org);
              }),
            ),
            const SizedBox(height: AppSpacing.sm),
            Row(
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
                    style: TextButton.styleFrom(
                      minimumSize: const Size.fromHeight(48),
                    ),
                  ),
                ),
                IconButton(
                  tooltip: l10n.wsNextWeek,
                  icon: const Icon(Icons.chevron_right),
                  onPressed: () => _shiftWeek(org, 1),
                ),
              ],
            ),
            if (_view != null)
              FutureBuilder<ScheduleWeekView>(
                future: _view,
                builder: (context, viewSnapshot) {
                  if (viewSnapshot.hasError) {
                    final error = viewSnapshot.error;
                    return Text(
                      error is AppException
                          ? localizedError(l10n, error)
                          : l10n.wsLoadError,
                    );
                  }
                  final view = viewSnapshot.data;
                  if (view == null) return const LinearProgressIndicator();
                  return _week(context, org, view);
                },
              ),
            if (isOfficer) ...[
              const SizedBox(height: AppSpacing.lg),
              Text(l10n.wsWeeklyReview, style: AppTextStyles.titleLarge),
              const SizedBox(height: AppSpacing.sm),
              SafetyReviewQueue(
                key: ValueKey('queue-$_queueGeneration'),
                organizationId: org,
                service: _reviews,
              ),
              const SizedBox(height: AppSpacing.lg),
              Text(l10n.wsMakeSafeRecords, style: AppTextStyles.titleLarge),
              const SizedBox(height: AppSpacing.sm),
              FutureBuilder<List<MakeSafeRecord>>(
                future: _makeSafe,
                builder: (context, recordsSnapshot) {
                  if (recordsSnapshot.hasError) {
                    return AsyncErrorView(
                      error: recordsSnapshot.error,
                      compact: true,
                    );
                  }
                  final records = recordsSnapshot.data;
                  if (records == null) return const LinearProgressIndicator();
                  if (records.isEmpty) {
                    return Text(
                      l10n.wsNoMakeSafe,
                      style: AppTextStyles.bodyMedium,
                    );
                  }
                  return Column(
                    children: [
                      for (final r in records) _makeSafeCard(context, org, r),
                    ],
                  );
                },
              ),
            ],
          ],
        );
      },
    );
  }

  Widget _week(BuildContext context, String org, ScheduleWeekView view) {
    final manage = view.canSchedule;
    final stale = view.hasWeek && !view.onCurrentBaseline;
    final rebaseTrouble =
        view.rebaseStatus == 'failed' || view.rebaseStatus == 'pending';
    final l10n = context.l10n;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (manage && _catalogue != null)
          FutureBuilder<ScheduleCatalogue>(
            future: _catalogue,
            builder: (context, snapshot) {
              if (snapshot.hasError) {
                return AsyncErrorView(error: snapshot.error, compact: true);
              }
              final catalogue = snapshot.data;
              if (catalogue == null) return const LinearProgressIndicator();
              return _catalogueSection(catalogue, view);
            },
          ),
        if (manage && _gantt != null && _catalogue != null)
          FutureBuilder<Map<Object?, Object?>>(
            future: _gantt,
            builder: (context, ganttSnapshot) {
              final payload = ganttSnapshot.data;
              if (ganttSnapshot.hasError || payload == null) {
                return const SizedBox.shrink();
              }
              final rawRows = (payload['activities'] as List?) ?? const [];
              final rawFindings = (payload['findings'] as List?) ?? const [];
              final rawChanges = (payload['changes'] as List?) ?? const [];
              final runPayload = payload['run'];
              final staleGantt =
                  runPayload is Map && runPayload['stale'] == true;
              if (rawRows.isEmpty &&
                  rawFindings.isEmpty &&
                  rawChanges.isEmpty) {
                return const SizedBox.shrink();
              }
              return FutureBuilder<ScheduleCatalogue>(
                future: _catalogue,
                builder: (context, catalogueSnapshot) {
                  final catalogue = catalogueSnapshot.data;
                  if (catalogue == null) {
                    return const LinearProgressIndicator();
                  }
                  return _ganttSchedulePanel(
                    org,
                    view,
                    catalogue,
                    rawRows.whereType<Map>().toList(),
                    rawFindings.whereType<Map>().toList(),
                    rawChanges.whereType<Map>().toList(),
                    staleGantt,
                  );
                },
              );
            },
          ),
        Text(
          l10n.wsTimeZone(view.timeZone, view.today),
          style: AppTextStyles.bodyMedium,
        ),
        if (stale || rebaseTrouble) ...[
          const SizedBox(height: AppSpacing.sm),
          AccentCard(
            color: AppColors.stop,
            icon: Icons.sync_problem,
            title: stale ? l10n.wsSuperseded : l10n.wsSwitchPending,
            body:
                '${l10n.wsSwitchBody('${view.currentBaselineVersion ?? '-'}')}'
                '${view.rebaseError == null ? '' : l10n.wsLastError(view.rebaseError!)}',
            actions: [
              if (manage)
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
        ],
        const SizedBox(height: AppSpacing.sm),
        if (!view.hasWeek)
          manage
              ? ElevatedButton.icon(
                  onPressed: _busy
                      ? null
                      : () => _run(
                          org,
                          l10n.wsWeekOpened,
                          () => _service.openWeek(
                            org,
                            view.siteId,
                            view.weekStart,
                          ),
                        ),
                  icon: const Icon(Icons.add),
                  label: Text(l10n.wsOpenWeek),
                )
              : Text(l10n.wsNothingThisWeek, style: AppTextStyles.bodyMedium),
        if (view.hasWeek) ...[
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Chip(
                label: Text(view.isIssued ? l10n.wsIssued : l10n.wsDraftWeek),
              ),
              if (view.weekBaselineVersion != null)
                Chip(
                  label: Text(l10n.wsBaselineV('${view.weekBaselineVersion}')),
                ),
              if (manage && !stale) ...[
                ElevatedButton.icon(
                  onPressed: _busy ? null : () => _schedule(context, org, view),
                  icon: const Icon(Icons.post_add),
                  label: Text(
                    view.entries.any((entry) => entry.isScheduled)
                        ? l10n.wsScheduleAnother
                        : l10n.wsScheduleOne,
                  ),
                ),
                if (!view.isIssued)
                  ElevatedButton.icon(
                    onPressed: _busy
                        ? null
                        : () => _run(
                            org,
                            l10n.wsWeekIssued,
                            () => _service.issueWeek(org, view.scheduleId!),
                          ),
                    icon: const Icon(Icons.send),
                    label: Text(l10n.wsIssueWeek),
                  ),
              ],
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          if (manage &&
              !view.isIssued &&
              view.entries.any((entry) => entry.isScheduled))
            Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.md),
              child: AccentCard(
                color: AppColors.warning,
                icon: Icons.send_outlined,
                title: l10n.wsStillDraft,
                body: l10n.wsStillDraftBody,
              ),
            ),
          if (view.entries.isEmpty)
            Text(l10n.wsNothingYet, style: AppTextStyles.bodyMedium),
          if (view.entries.any((entry) => entry.isScheduled))
            Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.sm),
              child: Text(
                l10n.wsScheduledCount(
                  view.entries.where((entry) => entry.isScheduled).length,
                ),
                style: AppTextStyles.bodyMedium,
              ),
            ),
          for (var i = 0; i < view.entries.length; i++)
            _entryCard(context, org, view, i, manage && !stale),
        ],
      ],
    );
  }

  Widget _ganttSchedulePanel(
    String org,
    ScheduleWeekView view,
    ScheduleCatalogue catalogue,
    List<Map> proposals,
    List<Map> findings,
    List<Map> changes,
    bool staleGantt,
  ) {
    final runId = proposals.isEmpty ? null : proposals.first['runId'];
    String textOf(Map row, String key, [String fallback = '']) {
      final value = row[key];
      return value is String ? value : fallback;
    }

    List<String> datesFor(Map row) {
      final start = textOf(row, 'startDate');
      final end = textOf(row, 'endDate');
      if (start.isEmpty || end.isEmpty) return const [];
      return view.days
          .where(
            (day) =>
                day.compareTo(start) >= 0 &&
                day.compareTo(end) <= 0 &&
                day.compareTo(view.today) >= 0,
          )
          .toList();
    }

    final l10n = context.l10n;
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.md),
      child: AccentCard(
        color: AppColors.projects,
        icon: Icons.timeline,
        title: l10n.wsGanttTitle,
        body:
            '${staleGantt ? l10n.wsGanttStale : l10n.wsGanttAccept}'
            '${l10n.wsGanttRule}',
        badges: [
          AccentBadge(
            label: l10n.wsGanttEntries(proposals.length),
            color: AppColors.projects,
          ),
          if (findings.isNotEmpty)
            AccentBadge(
              label: l10n.wsUnclearEntries(findings.length),
              color: AppColors.warning,
            ),
        ],
        details: [
          for (final row in proposals)
            _ganttProposalDetail(row, view, catalogue, datesFor(row)),
          for (final finding in findings.take(10))
            AccentDetail(
              icon: Icons.help_outline,
              text: l10n.wsGanttNeedsReview(
                '${finding['page'] ?? '?'}',
                textOf(finding, 'description', l10n.wsUnclearRow),
              ),
            ),
          for (final removed in changes)
            AccentDetail(
              icon: Icons.remove_circle_outline,
              text: l10n.wsRemoved(
                '${removed['activity'] ?? l10n.wsUnnamedActivity}',
              ),
            ),
        ],
        actions: [
          if (runId is String && !staleGantt)
            FilledButton.icon(
              onPressed: _busy
                  ? null
                  : () => _populateFromGantt(org, view, catalogue, runId),
              icon: const Icon(Icons.playlist_add_check),
              label: Text(l10n.wsAcceptGantt),
            ),
        ],
      ),
    );
  }

  Future<void> _populateFromGantt(
    String org,
    ScheduleWeekView view,
    ScheduleCatalogue catalogue,
    String runId,
  ) async {
    setState(() => _busy = true);
    try {
      final result = await _service.populateFromGantt(
        organizationId: org,
        siteId: view.siteId,
        runId: runId,
      );
      if (!mounted) return;
      setState(() {
        _load(org);
        _loadCatalogue(org);
        if (catalogue.baselinePlanId != null &&
            catalogue.baselineVersionId != null) {
          _gantt = _service.ganttProposals(
            organizationId: org,
            planId: catalogue.baselinePlanId!,
            versionId: catalogue.baselineVersionId!,
            siteId: view.siteId,
          );
        }
      });
      final created = result['createdEntries'] ?? 0;
      final unresolved = result['unresolvedActivities'] ?? 0;
      final blocked = result['safetyBlockedActivities'] ?? 0;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            context.l10n.wsImported(
              (created as num).toInt(),
              (unresolved as num).toInt(),
              (blocked as num).toInt(),
            ),
          ),
        ),
      );
    } on AppException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(localizedError(context.l10n, e))),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  AccentDetail _ganttProposalDetail(
    Map row,
    ScheduleWeekView view,
    ScheduleCatalogue catalogue,
    List<String> days,
  ) {
    final l10n = context.l10n;
    final name = row['activity'] is String
        ? row['activity'] as String
        : l10n.wsUnnamedGantt;
    final normalizedName = name.trim().toLowerCase();
    final matches = catalogue.activities
        .where(
          (activity) => activity.name.trim().toLowerCase() == normalizedName,
        )
        .toList();
    final alreadyScheduled =
        matches.length == 1 &&
        view.entries.any(
          (entry) =>
              entry.activityItemId == matches.single.activityItemId &&
              entry.isScheduled &&
              entry.days.any(days.contains),
        );
    final package = row['workPackage'] is String
        ? ' · ${row['workPackage']}'
        : '';
    final dates = row['startDate'] is String && row['endDate'] is String
        ? '${row['startDate']} → ${row['endDate']}'
        : l10n.wsDatesReview;
    final changeLabel = switch (row['changeType']) {
      'added' => l10n.wsAdded,
      'datesChanged' => l10n.wsDatesChanged,
      _ => '',
    };
    return AccentDetail(
      icon: matches.length == 1 && !matches.single.blocked
          ? Icons.event_available
          : Icons.warning_amber,
      text:
          '$name$package · $dates · ${l10n.wsGanttPage('${row['page'] ?? '?'}')}'
          '$changeLabel'
          '${matches.isEmpty ? l10n.wsNoMatch : ''}'
          '${matches.length > 1 ? l10n.wsMultiMatch : ''}'
          '${matches.length == 1 && matches.single.blocked ? l10n.wsClearanceIncomplete : ''}'
          '${alreadyScheduled ? l10n.wsAlreadyScheduled : ''}',
    );
  }

  Widget _catalogueSection(ScheduleCatalogue catalogue, ScheduleWeekView view) {
    final version = catalogue.baselineVersionNumber;
    final l10n = context.l10n;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(l10n.wsActivitiesTitle, style: AppTextStyles.titleLarge),
        const SizedBox(height: AppSpacing.sm),
        if (version == null)
          Text(l10n.wsNoBaseline)
        else ...[
          Text(
            l10n.wsBaselineStatus('$version', view.weekStart),
            style: AppTextStyles.bodyMedium,
          ),
          if (catalogue.activities.isEmpty)
            Padding(
              padding: EdgeInsets.only(top: AppSpacing.sm),
              child: Text(l10n.wsNoActivities, style: AppTextStyles.bodyMedium),
            ),
          for (final activity in catalogue.activities)
            ListTile(
              key: ValueKey('catalogue-${activity.activityItemId}'),
              contentPadding: EdgeInsets.zero,
              leading: Icon(
                activity.blocked ? Icons.block : Icons.construction_outlined,
                color: activity.blocked ? AppColors.stop : AppColors.success,
              ),
              title: Text(
                activity.name.isEmpty ? l10n.wsUntitled : activity.name,
              ),
              subtitle: Text(
                [
                  if (activity.requirements.workPackageName?.isNotEmpty == true)
                    activity.requirements.workPackageName!,
                  if (activity.requirements.trade?.isNotEmpty == true)
                    l10n.wsTrade(activity.requirements.trade!),
                  if (activity.blocked)
                    ...activity.blockMessages
                  else if (view.entries.any(
                    (entry) =>
                        entry.activityItemId == activity.activityItemId &&
                        entry.isScheduled,
                  ))
                    l10n.wsScheduledThisWeek
                  else
                    l10n.wsNotScheduledThisWeek,
                ].join(' · '),
              ),
              trailing: Chip(
                label: Text(
                  activity.blocked
                      ? l10n.wsBlocked
                      : view.entries.any(
                          (entry) =>
                              entry.activityItemId == activity.activityItemId &&
                              entry.isScheduled,
                        )
                      ? l10n.wsScheduled
                      : l10n.wsNotScheduled,
                ),
              ),
            ),
        ],
        const SizedBox(height: AppSpacing.md),
      ],
    );
  }

  Widget _entryCard(
    BuildContext context,
    String org,
    ScheduleWeekView view,
    int index,
    bool manage,
  ) {
    final e = view.entries[index];
    final cleared = e.clearance.executable;
    final scheduled = view.entries.where((x) => x.isScheduled).toList();
    final position = scheduled.indexOf(e);
    final l10n = context.l10n;
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
      child: AccentCard(
        color: !e.isScheduled
            ? AppColors.primaryBright
            : e.isMakeSafe
            ? AppColors.stop
            : cleared
            ? AppColors.success
            : AppColors.warning,
        icon: e.isMakeSafe ? Icons.construction : Icons.engineering,
        title: e.activityName,
        dimmed: !e.isScheduled,
        badges: [
          if (e.isMakeSafe)
            AccentBadge(
              label: e.makeSafeReviewOutcome == null
                  ? l10n.wsMakeSafeAwaiting
                  : l10n.wsMakeSafeReviewed(e.makeSafeReviewOutcome!),
              color: AppColors.stop,
            ),
          AccentBadge(
            label: !e.isScheduled
                ? e.status
                : cleared
                ? l10n.wsCleared
                : l10n.wsNotCleared,
            color: cleared ? AppColors.success : AppColors.hazards,
          ),
          if (e.foremanUid.isEmpty)
            AccentBadge(label: l10n.wsForemanNeeded, color: AppColors.warning),
          if (e.clearance.outstandingBriefings.isNotEmpty)
            AccentBadge(
              label: l10n.wsBriefingsOutstanding(
                e.clearance.outstandingBriefings.length,
              ),
              color: AppColors.warning,
            ),
          if (e.safetyReview != null && !e.safetyReview!.applies)
            AccentBadge(
              label: l10n.reviewNotApplicable,
              color: AppColors.primaryBright,
            ),
          if (e.safetyReview != null &&
              e.safetyReview!.applies &&
              e.isScheduled) ...[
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
          AccentDetail(icon: Icons.event, text: e.days.join(', ')),
          AccentDetail(
            icon: Icons.engineering,
            text: e.foremanUid.isEmpty
                ? l10n.wsForemanAssign
                : l10n.wsForeman(view.nameOf(e.foremanUid)),
          ),
          if (e.crewUids.isNotEmpty)
            AccentDetail(
              icon: Icons.groups,
              text: l10n.wsCrew(e.crewUids.map(view.nameOf).join(', ')),
            ),
          if (e.trade != null)
            AccentDetail(icon: Icons.handyman, text: l10n.wsTrade(e.trade!)),
          if (e.requirements.ppe.isNotEmpty)
            AccentDetail(
              icon: Icons.health_and_safety,
              text: l10n.wsPpe(e.requirements.ppe.join(', ')),
            ),
          for (final h in e.requirements.hazards)
            AccentDetail(icon: Icons.warning_amber, text: l10n.wsHazard(h)),
          for (final c in e.requirements.controls)
            AccentDetail(icon: Icons.shield_outlined, text: l10n.wsControl(c)),
          if (e.clearance.outstandingBriefings.isNotEmpty)
            AccentDetail(
              icon: Icons.school_outlined,
              text: l10n.wsBriefingNeeded(
                e.clearance.outstandingBriefings.map(view.nameOf).join(', '),
              ),
            ),
          for (final r in e.clearance.reasons)
            AccentDetail(icon: Icons.block, text: r),
          if (e.makeSafeReason != null)
            AccentDetail(
              icon: Icons.construction,
              text: l10n.wsMakeSafeReason(e.makeSafeReason!),
            ),
          if (e.cancellationReason != null)
            AccentDetail(
              icon: Icons.cancel_outlined,
              text: l10n.wsCancelled(e.cancellationReason!),
            ),
        ],
        actions: [
          // P1: the weekly safety review — Safety Officer reviews; Site
          // Manager sees findings and responds. Never crews.
          // Also for historical entries: their records stay readable.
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
                if (mounted) {
                  setState(() {
                    _queueGeneration++;
                    _load(org);
                  });
                }
              },
              icon: const Icon(Icons.fact_check_outlined),
              label: Text(l10n.wsSafetyReview),
            ),
          if (manage && e.isScheduled && !e.isMakeSafe) ...[
            TextButton(
              onPressed: _busy ? null : () => _change(context, org, view, e),
              child: Text(l10n.wsChange),
            ),
            if (position > 0)
              IconButton(
                tooltip: l10n.wsMoveUp,
                icon: const Icon(Icons.arrow_upward),
                onPressed: _busy
                    ? null
                    : () => _move(context, org, view, scheduled, position, -1),
              ),
            if (position >= 0 && position < scheduled.length - 1)
              IconButton(
                tooltip: l10n.wsMoveDown,
                icon: const Icon(Icons.arrow_downward),
                onPressed: _busy
                    ? null
                    : () => _move(context, org, view, scheduled, position, 1),
              ),
          ],
          if (manage && e.isScheduled)
            TextButton(
              onPressed: _busy
                  ? null
                  : () async {
                      final reason = await promptForText(
                        context,
                        title: l10n.wsCancelWork,
                        label: l10n.wsReason,
                      );
                      if (reason == null || !mounted) return;
                      await _run(
                        org,
                        l10n.wsCancelledDone,
                        () => _service.cancelActivity(
                          org,
                          view.scheduleId!,
                          e.entryId,
                          reason,
                        ),
                      );
                    },
              child: Text(l10n.wsCancel),
            ),
        ],
      ),
    );
  }

  Widget _makeSafeCard(BuildContext context, String org, MakeSafeRecord r) =>
      Padding(
        padding: const EdgeInsets.only(bottom: AppSpacing.sm),
        child: AccentCard(
          color: r.pending ? AppColors.stop : AppColors.primaryBright,
          icon: Icons.construction,
          title: r.activityName,
          badges: [
            AccentBadge(
              label: r.pending
                  ? context.l10n.wsAwaitingYourReview
                  : context.l10n.wsReviewedOutcome('${r.reviewOutcome}'),
              color: AppColors.stop,
            ),
          ],
          details: [
            AccentDetail(icon: Icons.event, text: r.days.join(', ')),
            AccentDetail(icon: Icons.notes, text: r.reason),
          ],
          actions: [
            if (r.pending)
              TextButton(
                onPressed: _busy
                    ? null
                    : () async {
                        final result = await showMakeSafeReview(context, r);
                        if (result == null || !context.mounted) return;
                        await _run(
                          org,
                          context.l10n.wsReviewRecorded,
                          () => _service.reviewMakeSafe(
                            organizationId: org,
                            scheduleId: r.scheduleId,
                            entryId: r.entryId,
                            concern: result.concern,
                            note: result.note,
                          ),
                        );
                      },
                child: Text(context.l10n.wsReview),
              ),
          ],
        ),
      );

  Future<void> _schedule(
    BuildContext context,
    String org,
    ScheduleWeekView view,
  ) async {
    final catalogue = await _service.catalogue(org, view.siteId);
    if (!context.mounted) return;
    final form = await showScheduleForm(
      context,
      catalogue: catalogue,
      weekDays: view.days,
      today: view.today,
      weekIssued: view.isIssued,
    );
    if (form == null || !context.mounted) return;
    final l10n = context.l10n;
    var scheduledCount = 0;
    await _run(
      org,
      form.makeSafe
          ? l10n.wsMakeSafeRecorded
          : form.activityItemIds.length > 1
          ? l10n.wsScheduledN(form.activityItemIds.length)
          : l10n.wsScheduledDone,
      () async {
        for (final activityItemId in form.activityItemIds) {
          try {
            await _service.scheduleActivity(
              organizationId: org,
              scheduleId: view.scheduleId!,
              activityItemId: activityItemId,
              days: form.days,
              foremanUid: form.foremanUid,
              crewUids: form.crewUids,
              makeSafe: form.makeSafe,
              reason: form.reason,
            );
            scheduledCount++;
          } on AppException catch (e) {
            if (scheduledCount == 0) rethrow;
            throw DataException(
              l10n.wsPartial(
                scheduledCount,
                form.activityItemIds.length,
                localizedError(l10n, e),
              ),
            );
          }
        }
      },
    );
  }

  Future<void> _change(
    BuildContext context,
    String org,
    ScheduleWeekView view,
    ScheduleEntry entry,
  ) async {
    final catalogue = await _service.catalogue(org, view.siteId);
    if (!context.mounted) return;
    final form = await showScheduleForm(
      context,
      catalogue: catalogue,
      weekDays: view.days,
      today: view.today,
      weekIssued: view.isIssued,
      existing: entry,
    );
    if (form == null || !context.mounted) return;
    await _run(
      org,
      context.l10n.wsChanged,
      () => _service.changeActivity(
        organizationId: org,
        scheduleId: view.scheduleId!,
        entryId: entry.entryId,
        days: form.days,
        foremanUid: form.foremanUid,
        crewUids: form.crewUids,
        reason: form.reason,
      ),
    );
  }

  Future<void> _move(
    BuildContext context,
    String org,
    ScheduleWeekView view,
    List<ScheduleEntry> scheduled,
    int position,
    int delta,
  ) async {
    String? reason;
    if (view.isIssued) {
      reason = await promptForText(
        context,
        title: context.l10n.wsReorderTitle,
        label: context.l10n.wsReorderReason,
      );
      if (reason == null) return;
    }
    if (!context.mounted) return;
    final order = [for (final e in scheduled) e.entryId];
    final moved = order.removeAt(position);
    order.insert(position + delta, moved);
    await _run(
      org,
      context.l10n.wsOrderChanged,
      () => _service.resequence(org, view.scheduleId!, order, reason: reason),
    );
  }
}
