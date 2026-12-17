import '../../../l10n/l10n.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../../core/services/firestore_service.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/widgets/accent_card.dart';
import '../../../core/widgets/dashboard_grid.dart';
import '../../../core/widgets/dashboard_header.dart';
import '../../../core/widgets/dashboard_section.dart';
import '../../../core/widgets/kpi_card.dart';
import '../../../core/widgets/project_site_picker.dart';
import '../../../routing/app_routes.dart';
import '../../authentication/domain/app_role.dart';
import '../../authentication/domain/membership.dart';
import '../../authentication/domain/officer_title.dart';
import '../../corrective_actions/data/corrective_action_repository.dart';
import '../../corrective_actions/domain/corrective_action.dart';
import '../../corrective_actions/domain/corrective_action_status.dart';
import '../../hazards/data/hazard_repository.dart';
import '../../hazards/domain/hazard.dart';
import '../../incidents/data/incident_repository.dart';
import '../../incidents/domain/incident.dart';
import '../../organizations/data/project_repository.dart';
import '../../organizations/data/site_repository.dart';
import '../../organizations/domain/organization_record_status.dart';
import '../../organizations/domain/site.dart';
import '../../organizations/presentation/site_emergency_contacts.dart';
import '../../pre_start_checks/data/pre_start_check_service.dart';
import '../../pre_start_checks/presentation/crew_pre_start_card.dart';
import '../../safety_alerts/data/safety_alert_repository.dart';
import '../../safety_alerts/domain/safety_alert.dart';
import '../../safety_plans/data/safety_plan_service.dart';
import '../../safety_plans/domain/safety_plan_models.dart';
import '../../safety_reporting/presentation/report_safety_issue_screen.dart';
import '../../stop_work/data/stop_work_repository.dart';
import '../../stop_work/domain/stop_work_event.dart';
import '../../stop_work/presentation/raise_emergency_screen.dart';
import '../../work_schedule/data/safety_review_service.dart';
import '../../work_schedule/domain/safety_review_models.dart';

/// The landing screen for a [AppRole.safetyOfficer].
///
/// UPGRADE PHASE 1 — her work in priority order:
///  1. Safety Plan Reviews — first and most prominent: how many versions
///     wait for her independent review, each opening its extracted
///     information directly. She verifies; she never adopts AI proposals
///     or publishes (Admin adopts, Site Manager publishes).
///  2. Crew Briefings.
///  3. The Reviews inbox (weekly safety reviews).
///  4. "This Week on Site", read-only — she never schedules or publishes.
///  5. The remaining oversight below.
///
/// Every number here is a plain count over records the role may read
/// (`isOrgWideSafetyReader` / member reads in `firestore.rules`), using
/// fields those records already carry — nothing is estimated or invented:
///  - work stopped: a stop of work not yet authorised to resume;
///  - open hazards: status is not closed;
///  - open incidents: not closed;
///  - open corrective actions: not completed;
///  - overdue corrective actions: not completed and `dueDate` has passed;
///  - awaiting verification: `submittedForReview`;
///  - active safety alerts: status active.
/// Each tile opens the matching read-only screen. Today's Pre-Start results
/// for a chosen site come from `getSiteCrewPreStartChecks` (read-only).
///
/// Its only action is Report a Safety Issue. A suspended membership
/// ([MembershipStatus.suspended]) sees only a suspension notice.
class SafetyOfficerDashboardScreen extends StatefulWidget {
  const SafetyOfficerDashboardScreen({
    super.key,
    required this.membershipStatus,
    this.organizationId,
    this.officerTitle,
    this.userName,
    this.uid = '',
    this.hazardRepository,
    this.incidentRepository,
    this.correctiveActionRepository,
    this.safetyAlertRepository,
    this.stopWorkRepository,
    this.siteRepository,
    this.projectRepository,
    this.preStartCheckService,
    this.safetyPlanService,
    this.safetyReviewService,
    this.now,
  });

  final MembershipStatus membershipStatus;

  /// The Safety Officer's own organization (their active membership).
  final String? organizationId;
  final OfficerTitle? officerTitle;
  final String? userName;

  /// The officer's own uid (remembers her project choice); '' in tests.
  final String uid;

  /// Injected in tests; production builds construct real ones.
  final HazardRepository? hazardRepository;
  final IncidentRepository? incidentRepository;
  final CorrectiveActionRepository? correctiveActionRepository;
  final SafetyAlertRepository? safetyAlertRepository;
  final StopWorkRepository? stopWorkRepository;
  final SiteRepository? siteRepository;
  final ProjectRepository? projectRepository;
  final PreStartCheckService? preStartCheckService;
  final SafetyPlanService? safetyPlanService;
  final SafetyReviewService? safetyReviewService;
  final DateTime Function()? now;

  @override
  State<SafetyOfficerDashboardScreen> createState() =>
      _SafetyOfficerDashboardScreenState();
}

class _SafetyOfficerDashboardScreenState
    extends State<SafetyOfficerDashboardScreen> {
  String? _preStartSiteId;

  late final FirestoreService _firestore = FirestoreService();

  late final Stream<List<Hazard>> _hazards =
      (widget.hazardRepository ??
              HazardRepository(
                firestoreService: _firestore,
                organizationId: widget.organizationId!,
              ))
          .watchForOrganization();
  late final Stream<List<Incident>> _incidents =
      (widget.incidentRepository ??
              IncidentRepository(
                firestoreService: _firestore,
                organizationId: widget.organizationId!,
              ))
          .watchForOrganization();
  late final CorrectiveActionRepository _actionRepository =
      widget.correctiveActionRepository ??
      CorrectiveActionRepository(
        firestoreService: _firestore,
        organizationId: widget.organizationId!,
      );

  // One query stream per tile: a Firestore query stream is
  // single-subscription, and the SDK shares the underlying listener.
  late final Stream<List<CorrectiveAction>> _openActions = _actionRepository
      .watchForOrganization();
  late final Stream<List<CorrectiveAction>> _overdueActions = _actionRepository
      .watchForOrganization();
  late final Stream<List<CorrectiveAction>> _awaitingActions = _actionRepository
      .watchForOrganization();
  late final Stream<List<SafetyAlert>> _alerts =
      (widget.safetyAlertRepository ??
              SafetyAlertRepository(
                firestoreService: _firestore,
                organizationId: widget.organizationId!,
              ))
          .watchForOrganization();
  late final Stream<List<StopWorkEvent>> _stops =
      (widget.stopWorkRepository ??
              StopWorkRepository(
                firestoreService: _firestore,
                organizationId: widget.organizationId!,
              ))
          .watchForOrganization();
  late final Stream<List<Site>> _sites =
      (widget.siteRepository ??
              SiteRepository(
                firestoreService: _firestore,
                organizationId: widget.organizationId!,
              ))
          .watchAll();
  late final PreStartCheckService _preStartService =
      widget.preStartCheckService ?? PreStartCheckService();
  late final Future<List<PlanVersionSummary>> _planReviews =
      (widget.safetyPlanService ?? SafetyPlanService()).reviewQueue(
        widget.organizationId!,
      );
  late final Future<List<ReviewQueueItem>> _weeklyReviews =
      (widget.safetyReviewService ?? SafetyReviewService()).queue(
        widget.organizationId!,
      );

  @override
  Widget build(BuildContext context) {
    if (widget.membershipStatus != MembershipStatus.active) {
      return const _SuspendedNotice();
    }
    final organizationId = widget.organizationId;
    final now = (widget.now ?? DateTime.now)();

    final l10n = context.l10n;
    return ListView(
      padding: const EdgeInsets.all(AppSpacing.md),
      children: [
        DashboardHeader(
          title: l10n.navDashboard,
          role: AppRole.safetyOfficer,
          officerTitle: widget.officerTitle,
          userName: widget.userName,
          subtitle: l10n.dashSoSubtitle,
          icon: Icons.health_and_safety,
        ),
        const SizedBox(height: AppSpacing.lg),
        if (organizationId == null)
          Text(l10n.dashSoNoOrganization, style: AppTextStyles.bodyMedium)
        else ...[
          const EmergencyButton(),
          const SizedBox(height: AppSpacing.md),
          _PlanReviewsCard(
            organizationId: organizationId,
            reviews: _planReviews,
          ),
          const SizedBox(height: AppSpacing.md),
          _PriorityTile(
            key: const ValueKey('so-crew-briefings'),
            icon: Icons.play_lesson,
            color: AppColors.videos,
            title: l10n.navCrewBriefings,
            subtitle: l10n.dashSoBriefingsHint,
            route: AppRoutes.briefings,
          ),
          FutureBuilder<List<ReviewQueueItem>>(
            future: _weeklyReviews,
            builder: (context, snapshot) => _PriorityTile(
              key: const ValueKey('so-reviews'),
              icon: Icons.inbox,
              color: AppColors.riskAssessments,
              title: l10n.navReviews,
              subtitle: snapshot.hasError
                  ? l10n.dashSoReviewsHint
                  : snapshot.hasData
                  ? l10n.dashSoReviewsWaiting(snapshot.data!.length)
                  : l10n.dashSoReviewsHint,
              route: AppRoutes.reviews,
            ),
          ),
          _PriorityTile(
            key: const ValueKey('so-this-week'),
            icon: Icons.calendar_month,
            color: AppColors.projects,
            title: l10n.navThisWeekOnSite,
            subtitle: l10n.dashSoThisWeekHint,
            route: AppRoutes.thisWeekOnSite,
          ),
          const SizedBox(height: AppSpacing.sm),
          const ReportSafetyIssueButton(),
          const SizedBox(height: AppSpacing.lg),
          SiteEmergencyContactsSection(
            organizationId: organizationId,
            siteRepository: widget.siteRepository,
          ),
          const SizedBox(height: AppSpacing.lg),
          DashboardSection(
            title: l10n.dashSafetyOverview,
            color: AppColors.dashboard,
            icon: Icons.insights,
            child: DashboardGrid(
              children: [
                _CountKpi<StopWorkEvent>(
                  stream: _stops,
                  count: (all) => all.where((s) => s.isStopped).length,
                  label: l10n.stopWorkKpi,
                  icon: Icons.front_hand,
                  color: AppColors.stop,
                  route: AppRoutes.stopWork,
                ),
                _CountKpi<Hazard>(
                  stream: _hazards,
                  count: (all) => all.where((h) => !h.isClosed).length,
                  label: l10n.dashKpiOpenHazards,
                  icon: Icons.warning_amber,
                  color: AppColors.hazards,
                  route: AppRoutes.hazards,
                ),
                _CountKpi<Incident>(
                  stream: _incidents,
                  count: (all) => all.where((i) => !i.isClosed).length,
                  label: l10n.dashKpiOpenIncidents,
                  icon: Icons.personal_injury,
                  color: AppColors.stop,
                  route: AppRoutes.incidents,
                ),
                _CountKpi<CorrectiveAction>(
                  stream: _openActions,
                  count: (all) => all.where((a) => !a.isCompleted).length,
                  label: l10n.dashKpiOpenCorrectiveActions,
                  icon: Icons.build_circle,
                  color: AppColors.correctiveActions,
                  route: AppRoutes.correctiveActions,
                ),
                _CountKpi<CorrectiveAction>(
                  stream: _overdueActions,
                  count: (all) => all
                      .where((a) => !a.isCompleted && a.dueDate.isBefore(now))
                      .length,
                  label: l10n.dashKpiOverdueActions,
                  icon: Icons.event_busy,
                  color: AppColors.warning,
                  route: AppRoutes.correctiveActions,
                ),
                _CountKpi<CorrectiveAction>(
                  stream: _awaitingActions,
                  count: (all) => all
                      .where(
                        (a) =>
                            a.status ==
                            CorrectiveActionStatus.submittedForReview,
                      )
                      .length,
                  label: l10n.dashKpiAwaitingVerification,
                  icon: Icons.fact_check,
                  color: AppColors.analytics,
                  route: AppRoutes.correctiveActions,
                ),
                _CountKpi<SafetyAlert>(
                  stream: _alerts,
                  count: (all) => all.where((a) => a.isActive).length,
                  label: l10n.dashKpiActiveAlerts,
                  icon: Icons.campaign,
                  color: AppColors.safetyAlerts,
                  route: AppRoutes.safetyAlerts,
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
          DashboardSection(
            title: l10n.dashTodaysPreStart,
            color: AppColors.go,
            icon: Icons.how_to_reg,
            child: StreamBuilder<List<Site>>(
              stream: _sites,
              builder: (context, snapshot) {
                final sites = [
                  for (final site in snapshot.data ?? const <Site>[])
                    if (site.status == OrganizationRecordStatus.active) site,
                ]..sort((a, b) => a.name.compareTo(b.name));
                if (snapshot.hasError) {
                  return Text(
                    l10n.dashCouldNotLoadSites,
                    style: AppTextStyles.bodyMedium,
                  );
                }
                if (!snapshot.hasData) {
                  return const Center(child: CircularProgressIndicator());
                }
                if (sites.isEmpty) {
                  return Text(
                    l10n.dashNoActiveSitesYet,
                    style: AppTextStyles.bodyMedium,
                  );
                }
                final selected = sites.any((s) => s.id == _preStartSiteId)
                    ? _preStartSiteId
                    : null;
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Project-first: the officer picks her project once;
                    // a single-site project needs no site choice at all.
                    ProjectSitePicker(
                      organizationId: organizationId,
                      uid: widget.uid,
                      sites: sites,
                      selectedSiteId: selected,
                      siteLabel: l10n.dashSite,
                      projectRepository:
                          widget.projectRepository ??
                          (Firebase.apps.isEmpty
                              ? null
                              : ProjectRepository(
                                  firestoreService: _firestore,
                                  organizationId: organizationId,
                                )),
                      onSiteChanged: (value) =>
                          setState(() => _preStartSiteId = value),
                    ),
                    if (selected != null) ...[
                      const SizedBox(height: AppSpacing.sm),
                      CrewPreStartCard(
                        key: ValueKey(selected),
                        organizationId: organizationId,
                        siteId: selected,
                        service: _preStartService,
                      ),
                    ],
                  ],
                );
              },
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
          DashboardSection(
            title: l10n.dashProjectsSites,
            color: AppColors.projects,
            icon: Icons.apartment,
            child: Card(
              margin: EdgeInsets.zero,
              child: ListTile(
                leading: const Icon(Icons.apartment, color: AppColors.projects),
                title: Text(l10n.dashBrowseProjects),
                subtitle: Text(l10n.dashBrowseProjectsHint),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => context.go(AppRoutes.projects),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

/// One KPI tile: a live count over [stream], opening [route] when tapped.
/// Shows "–" while loading and "!" if the records could not be read.
class _CountKpi<T> extends StatelessWidget {
  const _CountKpi({
    required this.stream,
    required this.count,
    required this.label,
    required this.icon,
    required this.color,
    required this.route,
  });

  final Stream<List<T>> stream;
  final int Function(List<T> all) count;
  final String label;
  final IconData icon;
  final Color color;
  final String route;

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<T>>(
      stream: stream,
      builder: (context, snapshot) {
        final value = snapshot.hasError
            ? '!'
            : snapshot.hasData
            ? '${count(snapshot.data!)}'
            : '–';
        return KpiCard(
          value: value,
          label: label,
          icon: icon,
          color: color,
          onTap: () => context.go(route),
        );
      },
    );
  }
}

/// UPGRADE PHASE 1: the Safety Officer's first task — the Safety Plan
/// versions waiting for her independent review, each opening its
/// extracted information directly.
class _PlanReviewsCard extends StatelessWidget {
  const _PlanReviewsCard({required this.organizationId, required this.reviews});

  final String organizationId;
  final Future<List<PlanVersionSummary>> reviews;

  void _open(BuildContext context, PlanVersionSummary s) => context.go(
    Uri(
      path: AppRoutes.safetyPlanVersion,
      queryParameters: {
        'org': organizationId,
        'plan': s.planId,
        'version': s.versionId,
      },
    ).toString(),
  );

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return FutureBuilder<List<PlanVersionSummary>>(
      future: reviews,
      builder: (context, snapshot) {
        final waiting = snapshot.data;
        final count = waiting?.length;
        final plans = waiting ?? const <PlanVersionSummary>[];
        final notes = plans.fold(0, (n, s) => n + s.advisoryNotes);
        return AccentCard(
          key: const ValueKey('so-plan-reviews'),
          color: notes > 0 ? AppColors.warning : AppColors.riskAssessments,
          icon: notes > 0 ? Icons.report_problem_outlined : Icons.menu_book,
          title: l10n.navSafetyPlanReviews,
          badges: [
            AccentBadge(
              label: snapshot.hasError
                  ? '!'
                  : count == null
                  ? '–'
                  : l10n.dashSoPlanReviewsWaiting(count),
              color: count != null && count > 0
                  ? AppColors.riskAssessments
                  : AppColors.success,
            ),
          ],
          body: snapshot.hasError
              ? l10n.dashSoPlanReviewsError
              : count == 0
              ? l10n.dashSoPlanReviewsNone
              : notes > 0
              ? '${l10n.onDashNotes(notes)}. ${l10n.onBody}'
              : l10n.dashSoPlanReviewsBody,
          details: [
            // What needs deciding comes before what needs checking.
            for (final text in plans.expand((s) => s.advisoryNoteTexts).take(3))
              AccentDetail(icon: Icons.edit_note, text: text),
            for (final s in plans.take(3))
              AccentDetail(
                icon: Icons.description_outlined,
                text: l10n.dashSoPlanReviewItem(
                  s.unverifiedItems,
                  s.planTitle ?? l10n.hzSafetyPlan,
                  s.versionNumber,
                ),
              ),
          ],
          actions: [
            if (waiting != null && waiting.length == 1)
              FilledButton.icon(
                onPressed: () => _open(context, waiting.single),
                icon: Icon(notes > 0 ? Icons.edit_note : Icons.fact_check),
                label: Text(
                  notes > 0 ? l10n.onDecide : l10n.dashSoPlanReviewOpen,
                ),
              )
            else
              FilledButton.icon(
                onPressed: () => context.go(AppRoutes.safetyPlans),
                icon: const Icon(Icons.fact_check),
                label: Text(l10n.dashSoPlanReviewsOpenAll),
              ),
          ],
        );
      },
    );
  }
}

/// One priority destination on the Safety Officer's dashboard.
class _PriorityTile extends StatelessWidget {
  const _PriorityTile({
    super.key,
    required this.icon,
    required this.color,
    required this.title,
    required this.subtitle,
    required this.route,
  });

  final IconData icon;
  final Color color;
  final String title;
  final String subtitle;
  final String route;

  @override
  Widget build(BuildContext context) => Card(
    margin: const EdgeInsets.only(bottom: AppSpacing.sm),
    child: ListTile(
      minVerticalPadding: AppSpacing.sm,
      leading: Icon(icon, color: color),
      title: Text(title, style: AppTextStyles.titleLarge),
      subtitle: Text(subtitle),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => context.go(route),
    ),
  );
}

class _SuspendedNotice extends StatelessWidget {
  const _SuspendedNotice();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Text(
          context.l10n.dashSoSuspended,
          style: AppTextStyles.bodyMedium,
          textAlign: TextAlign.center,
        ),
      ),
    );
  }
}
