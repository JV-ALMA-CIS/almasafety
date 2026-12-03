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
import '../domain/safety_review_models.dart';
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
  late String _weekStart = widget.initialWeekStart ?? mondayOf(DateTime.now());
  String? _siteId;
  Future<ScheduleWeekView>? _view;
  Future<ScheduleCatalogue>? _catalogue;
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
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(e.message)));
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
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(AppSpacing.lg),
          child: Text(
            'Work schedules are planned by Site Managers and followed by '
            'site crews. They are not part of the system administration '
            'role.',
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
          if (isSiteManager) _loadCatalogue(org);
        }
        return ListView(
          padding: const EdgeInsets.all(AppSpacing.md),
          children: [
            FeatureHeader(
              title: 'Work Schedule',
              subtitle: crewOnly
                  ? 'The work you are assigned to'
                  : isOfficer
                  ? 'Every site, read-only — and make-safe reviews'
                  : 'Plan each site\'s week from its published baseline',
              icon: Icons.calendar_month,
              color: AppColors.projects,
            ),
            const SizedBox(height: AppSpacing.md),
            ChoiceList<String>(
              label: 'Site',
              items: [
                for (final s in list) ChoiceItem(value: s.id, title: s.name),
              ],
              selected: _siteId,
              onChanged: (v) => setState(() {
                _siteId = v;
                _load(org);
                if (isSiteManager) _loadCatalogue(org);
              }),
            ),
            const SizedBox(height: AppSpacing.sm),
            if (isSiteManager && _catalogue != null)
              FutureBuilder<ScheduleCatalogue>(
                future: _catalogue,
                builder: (context, catalogueSnapshot) {
                  if (catalogueSnapshot.hasError) {
                    return AsyncErrorView(
                      error: catalogueSnapshot.error,
                      compact: true,
                    );
                  }
                  final catalogue = catalogueSnapshot.data;
                  if (catalogue == null) {
                    return const LinearProgressIndicator();
                  }
                  return _catalogueSection(catalogue);
                },
              ),
            Row(
              children: [
                IconButton(
                  tooltip: 'Previous week',
                  icon: const Icon(Icons.chevron_left),
                  onPressed: () => _shiftWeek(org, -1),
                ),
                Expanded(
                  child: Text(
                    'Week of $_weekStart',
                    style: AppTextStyles.titleLarge,
                    textAlign: TextAlign.center,
                  ),
                ),
                IconButton(
                  tooltip: 'Next week',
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
                          ? error.message
                          : 'The schedule could not be loaded.',
                    );
                  }
                  final view = viewSnapshot.data;
                  if (view == null) return const LinearProgressIndicator();
                  return _week(context, org, view);
                },
              ),
            if (isOfficer) ...[
              const SizedBox(height: AppSpacing.lg),
              const Text(
                'Weekly safety review',
                style: AppTextStyles.titleLarge,
              ),
              const SizedBox(height: AppSpacing.sm),
              SafetyReviewQueue(
                key: ValueKey('queue-$_queueGeneration'),
                organizationId: org,
                service: _reviews,
              ),
              const SizedBox(height: AppSpacing.lg),
              const Text(
                'Urgent make-safe records',
                style: AppTextStyles.titleLarge,
              ),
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
                    return const Text(
                      'No make-safe records.',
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
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Site time zone: ${view.timeZone} · today ${view.today}',
          style: AppTextStyles.bodyMedium,
        ),
        if (stale || rebaseTrouble) ...[
          const SizedBox(height: AppSpacing.sm),
          AccentCard(
            color: AppColors.stop,
            icon: Icons.sync_problem,
            title: stale
                ? 'This week was planned against a superseded baseline'
                : 'The schedule switch-over has not completed',
            body:
                'It cannot be issued or changed until the switch-over to '
                'baseline v${view.currentBaselineVersion ?? '-'} completes.'
                '${view.rebaseError == null ? '' : ' Last error: ${view.rebaseError}'}',
            actions: [
              if (manage)
                TextButton(
                  onPressed: _busy
                      ? null
                      : () => _run(
                          org,
                          'Switch-over completed.',
                          () => _service.retrySwitchOver(org, view.siteId),
                        ),
                  child: const Text('Retry switch-over'),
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
                          'Week opened.',
                          () => _service.openWeek(
                            org,
                            view.siteId,
                            view.weekStart,
                          ),
                        ),
                  icon: const Icon(Icons.add),
                  label: const Text('Open this week'),
                )
              : const Text(
                  'Nothing is scheduled for this week.',
                  style: AppTextStyles.bodyMedium,
                ),
        if (view.hasWeek) ...[
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Chip(
                label: Text(
                  view.isIssued ? 'Issued' : 'Draft — not yet issued',
                ),
              ),
              if (view.weekBaselineVersion != null)
                Chip(label: Text('Baseline v${view.weekBaselineVersion}')),
              if (manage && !stale) ...[
                ElevatedButton.icon(
                  onPressed: _busy ? null : () => _schedule(context, org, view),
                  icon: const Icon(Icons.post_add),
                  label: const Text('Schedule an activity'),
                ),
                if (!view.isIssued)
                  ElevatedButton.icon(
                    onPressed: _busy
                        ? null
                        : () => _run(
                            org,
                            'Week issued.',
                            () => _service.issueWeek(org, view.scheduleId!),
                          ),
                    icon: const Icon(Icons.send),
                    label: const Text('Issue the week'),
                  ),
              ],
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          if (view.entries.isEmpty)
            const Text(
              'Nothing is scheduled yet.',
              style: AppTextStyles.bodyMedium,
            ),
          for (var i = 0; i < view.entries.length; i++)
            _entryCard(context, org, view, i, manage && !stale),
        ],
      ],
    );
  }

  Widget _catalogueSection(ScheduleCatalogue catalogue) {
    final version = catalogue.baselineVersionNumber;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Activities available to schedule',
          style: AppTextStyles.titleLarge,
        ),
        const SizedBox(height: AppSpacing.sm),
        if (version == null)
          const Text('No published Safety Plan baseline for this site.')
        else ...[
          Text(
            'From published baseline v$version. Select activities for a '
            'week using “Schedule an activity”.',
            style: AppTextStyles.bodyMedium,
          ),
          if (catalogue.activities.isEmpty)
            const Padding(
              padding: EdgeInsets.only(top: AppSpacing.sm),
              child: Text(
                'No active activities are in this baseline. Check that the '
                'Safety Officer-verified activities were published.',
                style: AppTextStyles.bodyMedium,
              ),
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
                activity.name.isEmpty ? 'Untitled activity' : activity.name,
              ),
              subtitle: Text(
                [
                  if (activity.requirements.workPackageName?.isNotEmpty == true)
                    activity.requirements.workPackageName!,
                  if (activity.requirements.trade?.isNotEmpty == true)
                    'Trade: ${activity.requirements.trade}',
                  if (activity.blocked)
                    ...activity.blockMessages
                  else
                    'Available to schedule',
                ].join(' · '),
              ),
              trailing: Chip(
                label: Text(activity.blocked ? 'Blocked' : 'Available'),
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
                  ? 'Urgent make-safe · awaiting Safety Officer review'
                  : 'Urgent make-safe · reviewed (${e.makeSafeReviewOutcome})',
              color: AppColors.stop,
            ),
          AccentBadge(
            label: !e.isScheduled
                ? e.status
                : cleared
                ? 'Cleared for work'
                : 'Not cleared',
            color: cleared ? AppColors.success : AppColors.hazards,
          ),
          if (e.clearance.outstandingBriefings.isNotEmpty)
            AccentBadge(
              label:
                  '${e.clearance.outstandingBriefings.length} briefing(s) '
                  'outstanding',
              color: AppColors.warning,
            ),
          if (e.safetyReview != null && !e.safetyReview!.applies)
            const AccentBadge(
              label: reviewNotApplicableLabel,
              color: AppColors.primaryBright,
            ),
          if (e.safetyReview != null &&
              e.safetyReview!.applies &&
              e.isScheduled) ...[
            AccentBadge(
              label: reviewStatusLabel(e.safetyReview!.status),
              color: e.safetyReview!.status == 'reviewed'
                  ? AppColors.success
                  : AppColors.riskAssessments,
            ),
            if (e.safetyReview!.openBlocking > 0)
              AccentBadge(
                label: '${e.safetyReview!.openBlocking} blocking finding(s)',
                color: AppColors.stop,
              ),
          ],
        ],
        details: [
          AccentDetail(icon: Icons.event, text: e.days.join(', ')),
          AccentDetail(
            icon: Icons.engineering,
            text: 'Foreman: ${view.nameOf(e.foremanUid)}',
          ),
          if (e.crewUids.isNotEmpty)
            AccentDetail(
              icon: Icons.groups,
              text: 'Crew: ${e.crewUids.map(view.nameOf).join(', ')}',
            ),
          if (e.trade != null)
            AccentDetail(icon: Icons.handyman, text: 'Trade: ${e.trade}'),
          if (e.requirements.ppe.isNotEmpty)
            AccentDetail(
              icon: Icons.health_and_safety,
              text: 'PPE: ${e.requirements.ppe.join(', ')}',
            ),
          for (final h in e.requirements.hazards)
            AccentDetail(icon: Icons.warning_amber, text: 'Hazard: $h'),
          for (final c in e.requirements.controls)
            AccentDetail(icon: Icons.shield_outlined, text: 'Control: $c'),
          if (e.clearance.outstandingBriefings.isNotEmpty)
            AccentDetail(
              icon: Icons.school_outlined,
              text:
                  'Briefing still needed: '
                  '${e.clearance.outstandingBriefings.map(view.nameOf).join(', ')}',
            ),
          for (final r in e.clearance.reasons)
            AccentDetail(icon: Icons.block, text: r),
          if (e.makeSafeReason != null)
            AccentDetail(
              icon: Icons.construction,
              text: 'Make-safe reason: ${e.makeSafeReason}',
            ),
          if (e.cancellationReason != null)
            AccentDetail(
              icon: Icons.cancel_outlined,
              text: 'Cancelled: ${e.cancellationReason}',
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
              label: const Text('Safety review'),
            ),
          if (manage && e.isScheduled && !e.isMakeSafe) ...[
            TextButton(
              onPressed: _busy ? null : () => _change(context, org, view, e),
              child: const Text('Change'),
            ),
            if (position > 0)
              IconButton(
                tooltip: 'Move up',
                icon: const Icon(Icons.arrow_upward),
                onPressed: _busy
                    ? null
                    : () => _move(context, org, view, scheduled, position, -1),
              ),
            if (position >= 0 && position < scheduled.length - 1)
              IconButton(
                tooltip: 'Move down',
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
                        title: 'Cancel this work',
                        label: 'Reason',
                      );
                      if (reason == null) return;
                      await _run(
                        org,
                        'Cancelled.',
                        () => _service.cancelActivity(
                          org,
                          view.scheduleId!,
                          e.entryId,
                          reason,
                        ),
                      );
                    },
              child: const Text('Cancel'),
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
                  ? 'Awaiting your review'
                  : 'Reviewed (${r.reviewOutcome})',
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
                        if (result == null) return;
                        await _run(
                          org,
                          'Review recorded.',
                          () => _service.reviewMakeSafe(
                            organizationId: org,
                            scheduleId: r.scheduleId,
                            entryId: r.entryId,
                            concern: result.concern,
                            note: result.note,
                          ),
                        );
                      },
                child: const Text('Review'),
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
    if (form == null) return;
    await _run(
      org,
      form.makeSafe ? 'Make-safe recorded.' : 'Scheduled.',
      () => _service.scheduleActivity(
        organizationId: org,
        scheduleId: view.scheduleId!,
        activityItemId: form.activityItemId!,
        days: form.days,
        foremanUid: form.foremanUid,
        crewUids: form.crewUids,
        makeSafe: form.makeSafe,
        reason: form.reason,
      ),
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
    if (form == null) return;
    await _run(
      org,
      'Changed.',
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
        title: 'Reorder issued work',
        label: 'Reason for the change',
      );
      if (reason == null) return;
    }
    final order = [for (final e in scheduled) e.entryId];
    final moved = order.removeAt(position);
    order.insert(position + delta, moved);
    await _run(
      org,
      'Order changed.',
      () => _service.resequence(org, view.scheduleId!, order, reason: reason),
    );
  }
}
