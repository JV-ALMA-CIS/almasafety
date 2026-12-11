import '../../../l10n/l10n.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../../core/services/firestore_service.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/widgets/choice_list.dart';
import '../../../core/widgets/dashboard_grid.dart';
import '../../../core/widgets/dashboard_header.dart';
import '../../../core/widgets/dashboard_section.dart';
import '../../../core/widgets/kpi_card.dart';
import '../../../routing/app_routes.dart';
import '../../authentication/domain/app_role.dart';
import '../../authentication/domain/membership.dart';
import '../../corrective_actions/data/corrective_action_repository.dart';
import '../../corrective_actions/domain/corrective_action.dart';
import '../../corrective_actions/domain/corrective_action_status.dart';
import '../../hazards/data/hazard_repository.dart';
import '../../hazards/domain/hazard.dart';
import '../../incidents/data/incident_repository.dart';
import '../../incidents/domain/incident.dart';
import '../../organizations/data/site_repository.dart';
import '../../organizations/domain/organization_record_status.dart';
import '../../organizations/domain/site.dart';
import '../../organizations/presentation/site_emergency_contacts.dart';
import '../../pre_start_checks/data/pre_start_check_service.dart';
import '../../pre_start_checks/presentation/crew_pre_start_card.dart';
import '../../safety_alerts/data/safety_alert_repository.dart';
import '../../safety_alerts/domain/safety_alert.dart';

/// The landing screen for a [AppRole.safetyOfficer] — PHASE 2: a modest,
/// READ-ONLY organization-wide overview (not the final oversight
/// dashboard, which is a later phase).
///
/// Every number here is a plain count over records the role may read
/// (`isOrgWideSafetyReader` / member reads in `firestore.rules`), using
/// fields those records already carry — nothing is estimated or invented:
///  - open hazards: status is not closed;
///  - open incidents: not closed;
///  - open corrective actions: not completed;
///  - overdue corrective actions: not completed and `dueDate` has passed;
///  - awaiting verification: `submittedForReview`;
///  - active safety alerts: status active.
/// Each tile opens the matching read-only screen. Today's Pre-Start results
/// for a chosen site come from `getSiteCrewPreStartChecks` (read-only).
///
/// It offers no actions. A suspended membership
/// ([MembershipStatus.suspended]) sees only a suspension notice.
class SafetyOfficerDashboardScreen extends StatefulWidget {
  const SafetyOfficerDashboardScreen({
    super.key,
    required this.membershipStatus,
    this.organizationId,
    this.userName,
    this.hazardRepository,
    this.incidentRepository,
    this.correctiveActionRepository,
    this.safetyAlertRepository,
    this.siteRepository,
    this.preStartCheckService,
    this.now,
  });

  final MembershipStatus membershipStatus;

  /// The Safety Officer's own organization (their active membership).
  final String? organizationId;
  final String? userName;

  /// Injected in tests; production builds construct real ones.
  final HazardRepository? hazardRepository;
  final IncidentRepository? incidentRepository;
  final CorrectiveActionRepository? correctiveActionRepository;
  final SafetyAlertRepository? safetyAlertRepository;
  final SiteRepository? siteRepository;
  final PreStartCheckService? preStartCheckService;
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
  late final Stream<List<Site>> _sites =
      (widget.siteRepository ??
              SiteRepository(
                firestoreService: _firestore,
                organizationId: widget.organizationId!,
              ))
          .watchAll();
  late final PreStartCheckService _preStartService =
      widget.preStartCheckService ?? PreStartCheckService();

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
          userName: widget.userName,
          subtitle: l10n.dashSoSubtitle,
          icon: Icons.health_and_safety,
        ),
        const SizedBox(height: AppSpacing.lg),
        if (organizationId == null)
          Text(l10n.dashSoNoOrganization, style: AppTextStyles.bodyMedium)
        else ...[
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
                    ChoiceList<String>(
                      label: l10n.dashSite,
                      items: [
                        for (final site in sites)
                          ChoiceItem(
                            value: site.id,
                            title: site.name,
                            icon: Icons.location_city,
                          ),
                      ],
                      selected: selected,
                      onChanged: (value) =>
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
