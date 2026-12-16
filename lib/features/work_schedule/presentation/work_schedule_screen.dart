import '../../../l10n/safety_labels.dart';
import '../../../l10n/l10n.dart';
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
import '../../../core/widgets/choice_list.dart';
import '../../../core/widgets/feature_header.dart';
import '../../../core/widgets/project_site_picker.dart';
import '../../authentication/domain/app_role.dart';
import '../../authentication/domain/membership.dart';
import '../../organizations/data/project_repository.dart';
import '../../organizations/data/site_repository.dart';
import '../../organizations/domain/site.dart';
import '../../safety_plans/presentation/safety_plan_dialogs.dart';
import '../data/safety_review_service.dart';
import '../data/schedule_service.dart';
import '../domain/schedule_models.dart';
import 'safety_review_screen.dart';
import 'site_crews_screen.dart';
import 'work_days.dart';

/// The Monday of the week containing [date] — used only to NAVIGATE
/// between weeks. Every date rule is checked by the server in the site's
/// own time zone.
String mondayOf(DateTime date) {
  final day = DateTime.utc(date.year, date.month, date.day);
  final monday = day.subtract(Duration(days: day.weekday - 1));
  return monday.toIso8601String().substring(0, 10);
}

/// Opens on the CURRENT week. The Site Manager's most common job —
/// "schedule this for Friday" on a Tuesday — must land on this week's
/// calendar, whose remaining days are the selectable ones; next week
/// is one tap on the navigator's next-week chevron. (Opening on next
/// week by default hid this Friday behind a week change and offered
/// next Friday's date instead.)
String initialScheduleWeekOf(DateTime date) => mondayOf(date);

/// The current week's Monday.
String currentWeekOf(DateTime date) => mondayOf(date);

/// R3 — the READ-ONLY week of work.
///
/// UPGRADE PHASE 1: the Site Manager plans in the Weekly Planner
/// (`weekly_planner_screen.dart`); this screen only shows a week:
///  - Safety Officer: "This Week on Site" — every site's schedule,
///    read-only, with the weekly safety review of each entry. She never
///    schedules or publishes; the separate make-safe review is retired
///    (G4), and the review queue lives in her Reviews inbox.
///  - Foreman / Worker: the work they are assigned to, read-only.
///  - The system-only Admin has no access (the route refuses it).
///
/// Every status, block, clearance and outstanding briefing shown comes
/// from `getScheduleWeekView`.
class WorkScheduleScreen extends StatefulWidget {
  const WorkScheduleScreen({
    super.key,
    this.service,
    this.siteRepository,
    this.projectRepository,
    this.initialWeekStart,
    this.safetyReviewService,
  });

  final ScheduleService? service;

  /// Project-first picker source; injected in tests.
  final ProjectRepository? projectRepository;

  /// P1 weekly safety review client (injected in tests).
  final SafetyReviewService? safetyReviewService;
  final SiteRepository? siteRepository;

  /// Injected in tests; otherwise this week for the Safety Officer and
  /// next week for crews (as before).
  final String? initialWeekStart;

  @override
  State<WorkScheduleScreen> createState() => _WorkScheduleScreenState();
}

class _WorkScheduleScreenState extends State<WorkScheduleScreen> {
  late final ScheduleService _service = widget.service ?? ScheduleService();
  late final SafetyReviewService _reviews =
      widget.safetyReviewService ?? SafetyReviewService();
  String? _weekStart;
  String? _siteId;
  Future<ScheduleWeekView>? _view;

  void _load(String org) {
    final site = _siteId;
    final week = _weekStart;
    _view = site == null || week == null
        ? null
        : _service.weekView(org, site, week);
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
    final crewOnly =
        membership.role == AppRole.foreman || membership.role == AppRole.worker;
    _weekStart ??=
        widget.initialWeekStart ??
        (isOfficer
            ? currentWeekOf(DateTime.now())
            : initialScheduleWeekOf(DateTime.now()));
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
        final l10n = context.l10n;
        return ListView(
          padding: const EdgeInsets.all(AppSpacing.md),
          children: [
            FeatureHeader(
              title: isOfficer ? l10n.twTitle : l10n.wsTitle,
              subtitle: isOfficer ? l10n.twSubtitle : l10n.wsSubCrew,
              icon: Icons.calendar_month,
              color: AppColors.projects,
            ),
            const SizedBox(height: AppSpacing.md),
            ProjectSitePicker(
              organizationId: org,
              uid: session.profile?.uid ?? '',
              sites: list,
              selectedSiteId: _siteId,
              projectRepository:
                  widget.projectRepository ??
                  (Firebase.apps.isEmpty
                      ? null
                      : ProjectRepository(
                          firestoreService: FirestoreService(),
                          organizationId: org,
                        )),
              onSiteChanged: (v) => setState(() {
                _siteId = v;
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
                      l10n.wsWeekOf(_weekStart!),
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
            if (membership.role == AppRole.foreman && _siteId != null)
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: FilledButton.tonalIcon(
                  key: const ValueKey('my-crew'),
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => ForemanCrewScreen(
                        organizationId: org,
                        siteId: _siteId!,
                        foremanUid: session.profile?.uid ?? '',
                        service: _service,
                        own: true,
                      ),
                    ),
                  ),
                  icon: const Icon(Icons.groups_outlined),
                  label: Text(l10n.pwMyCrew),
                ),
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
                  return _week(context, org, view, isOfficer);
                },
              ),
          ],
        );
      },
    );
  }

  Widget _week(
    BuildContext context,
    String org,
    ScheduleWeekView view,
    bool isOfficer,
  ) {
    final stale = view.hasWeek && !view.onCurrentBaseline;
    final rebaseTrouble =
        view.rebaseStatus == 'failed' || view.rebaseStatus == 'pending';
    final l10n = context.l10n;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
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
          ),
        ],
        const SizedBox(height: AppSpacing.sm),
        if (!view.hasWeek)
          Text(l10n.wsNothingThisWeek, style: AppTextStyles.bodyMedium),
        if (view.hasWeek) ...[
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: [
              Chip(
                label: Text(view.isIssued ? l10n.wsIssued : l10n.wsDraftWeek),
              ),
              if (view.weekBaselineVersion != null)
                Chip(
                  label: Text(l10n.wsBaselineV('${view.weekBaselineVersion}')),
                ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          if (view.entries.isEmpty)
            Text(l10n.wsNothingYet, style: AppTextStyles.bodyMedium),
          for (final e in view.entries)
            _entryCard(context, org, view, e, isOfficer),
        ],
      ],
    );
  }

  Widget _entryCard(
    BuildContext context,
    String org,
    ScheduleWeekView view,
    ScheduleEntry e,
    bool isOfficer,
  ) {
    final cleared = e.clearance.executable;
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
          if (e.urgent)
            AccentBadge(label: l10n.pwUrgent, color: AppColors.stop),
          if (e.isMakeSafe)
            AccentBadge(
              // UPGRADE PHASE 1 (G4): no review is pending any more; a
              // review recorded before stays visible as history.
              label: e.makeSafeReviewOutcome == null
                  ? l10n.wpMakeSafe
                  : l10n.wsMakeSafeReviewed(e.makeSafeReviewOutcome!),
              color: AppColors.stop,
            ),
          if (e.isManual)
            AccentBadge(label: l10n.pwNotInPlan, color: AppColors.warning),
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
          AccentDetail(icon: Icons.event, text: daysLabel(context, e.days)),
          if (e.subActivities.isNotEmpty)
            AccentDetail(
              icon: Icons.checklist,
              text: l10n.pwSubActivities(e.subActivities.join(', ')),
            ),
          if (e.isManual)
            AccentDetail(
              icon: Icons.shield_outlined,
              text: e.manualControls == null
                  ? l10n.pwControlsNeeded
                  : l10n.pwControls(e.manualControls!),
            ),
          AccentDetail(
            icon: Icons.engineering,
            text: e.foremanUid.isEmpty
                ? l10n.wsForemanAssign
                : l10n.wsForeman(view.nameOf(e.foremanUid)),
          ),
          if (e.crewUids.isNotEmpty)
            AccentDetail(
              icon: Icons.groups,
              // Names for a small crew; a long list would hide the rest.
              text: e.crewUids.length > 6
                  ? l10n.wpCrewCount(e.crewUids.length)
                  : l10n.wsCrew(e.crewUids.map(view.nameOf).join(', ')),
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
          if (isOfficer && e.isManual && e.isScheduled)
            FilledButton.icon(
              onPressed: () => _setControls(org, view, e),
              icon: const Icon(Icons.shield_outlined),
              label: Text(
                e.manualControls == null
                    ? l10n.pwSetControls
                    : l10n.pwChangeControls,
              ),
            ),
          // The entry's own Foreman confirms who is actually on his
          // crew for this work (the Site Manager picks only the
          // Foreman while planning; the Foreman finalises the crew).
          if (e.isScheduled &&
              !e.isMakeSafe &&
              e.foremanUid.isNotEmpty &&
              e.foremanUid == context.read<SessionController>().profile?.uid)
            TextButton.icon(
              onPressed: () => _confirmCrew(context, org, view, e),
              icon: const Icon(Icons.group_add_outlined),
              label: Text(l10n.wpConfirmCrew),
            ),
          // P1: the weekly safety review — the Safety Officer reviews.
          // Never crews (the server omits the summary for them).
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
        ],
      ),
    );
  }

  /// Safety Officer: what makes work outside the Safety Plan safe. It is
  /// not cleared until this is recorded.
  Future<void> _setControls(
    String org,
    ScheduleWeekView view,
    ScheduleEntry e,
  ) async {
    final l10n = context.l10n;
    final controls = await promptForText(
      context,
      title: e.activityName,
      label: l10n.pwControlsLabel,
    );
    if (controls == null || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      await _service.setManualControls(
        organizationId: org,
        scheduleId: view.scheduleId!,
        entryId: e.entryId,
        controls: controls,
      );
      messenger.showSnackBar(SnackBar(content: Text(l10n.pwControlsSaved)));
      if (mounted) setState(() => _load(org));
    } on AppException catch (error) {
      messenger.showSnackBar(
        SnackBar(content: Text(localizedError(l10n, error))),
      );
    }
  }

  /// Foreman: confirm/adjust THIS entry's crew from the site's
  /// workers. The Site Manager assigned the Foreman; the Foreman
  /// knows who is actually here today.
  Future<void> _confirmCrew(
    BuildContext context,
    String org,
    ScheduleWeekView view,
    ScheduleEntry e,
  ) async {
    final l10n = context.l10n;
    final SiteCrews crews;
    try {
      crews = await _service.siteCrews(org, view.siteId);
    } on AppException catch (error) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(localizedError(l10n, error))));
      return;
    }
    if (!mounted || !context.mounted) return;
    var selected = {...e.crewUids};
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: Text('${l10n.wpConfirmCrew} — ${e.activityName}'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                MultiChoiceList<String>(
                  label: l10n.sdCrew,
                  items: [
                    for (final p in crews.workers)
                      ChoiceItem(value: p.uid, title: p.name),
                  ],
                  selected: selected,
                  onChanged: (v) => setDialogState(() => selected = v),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: Text(l10n.commonCancel),
            ),
            ElevatedButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: Text(l10n.wpConfirmCrew),
            ),
          ],
        ),
      ),
    );
    if (ok != true || !mounted) return;
    try {
      await _service.confirmCrew(
        organizationId: org,
        scheduleId: view.scheduleId!,
        entryId: e.entryId,
        crewUids: selected.toList(),
      );
      if (!mounted) return;
      setState(() => _load(org));
    } on AppException catch (error) {
      if (!mounted || !context.mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(localizedError(l10n, error))));
    }
  }
}
