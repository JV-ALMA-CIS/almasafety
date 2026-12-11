import 'package:flutter/material.dart';
import '../../../core/widgets/live_stream_builder.dart';
import '../../organizations/presentation/site_select_list.dart';
import '../../../core/widgets/choice_list.dart';
import 'package:provider/provider.dart';
import '../../../core/errors/app_exception.dart';
import '../../../core/services/firestore_service.dart';
import '../../../core/services/session_controller.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/widgets/organization_scope_selector.dart';
import '../../authentication/domain/app_role.dart';
import '../../authentication/presentation/auth_error_banner.dart';
import '../../organizations/data/organization_repository.dart';
import '../../organizations/data/project_repository.dart';
import '../../organizations/data/site_repository.dart';
import '../../organizations/domain/project.dart';
import '../../organizations/domain/site.dart';
import '../data/analytics_repository.dart';
import '../domain/analytics_dashboard.dart';
import '../domain/attendance_metrics.dart';
import '../domain/concern_metrics.dart';
import '../domain/corrective_action_metrics.dart';
import '../domain/safety_alert_metrics.dart';
import '../../../core/widgets/feature_header.dart';
import '../../../l10n/l10n.dart';
import '../../../l10n/safety_labels.dart';

/// The Analytics dashboard — read-only summary metrics across Safety
/// Meetings, Attendance, Concerns, Corrective Actions, Safety Alerts and
/// Safety Learning.
///
/// **Authorized management users only**, using the exact same role gate
/// [ReportsScreen]/[CorrectiveActionsScreen]/[SafetyAlertsScreen] already
/// use (`AppRole.canReviewPendingAccounts`) — this is not a new RBAC
/// concept, it is the existing reviewer-role boundary applied to a fifth
/// screen. A `foreman`/`worker` sees an access message instead.
///
/// Generated on demand ("Refresh"), matching [ReportsScreen]'s own
/// point-in-time-snapshot rationale — a dashboard summary is an
/// analysis surface, not an operational worklist, and this avoids
/// re-running [AnalyticsRepository]'s per-meeting attendance/concern
/// fan-out on every Firestore write anywhere in the organization.
class AnalyticsScreen extends StatefulWidget {
  const AnalyticsScreen({
    super.key,
    this.repository,
    this.projectRepository,
    this.siteRepository,
    this.organizationRepository,
  });

  /// Injected in tests. Production builds pass nothing and the state
  /// constructs the real dependencies scoped to the signed-in user's
  /// organization.
  final AnalyticsRepository? repository;
  final ProjectRepository? projectRepository;
  final SiteRepository? siteRepository;

  /// Injected in tests. Backs [OrganizationScopeSelector] for a System
  /// Administrator, who has no organization of their own to scope
  /// [repository]/[projectRepository]/[siteRepository] to.
  final OrganizationRepository? organizationRepository;

  @override
  State<AnalyticsScreen> createState() => _AnalyticsScreenState();
}

class _AnalyticsScreenState extends State<AnalyticsScreen> {
  AnalyticsRepository? _repository;
  ProjectRepository? _projectRepository;
  SiteRepository? _siteRepository;

  String? _projectId;
  String? _siteId;
  DateTime? _from;
  DateTime? _to;

  bool _isLoading = false;
  AppException? _error;
  AnalyticsDashboard? _dashboard;
  String? _selectedOrganizationId;

  AnalyticsRepository _repositoryFor(String organizationId) {
    final existing = _repository;
    if (existing != null && existing.organizationId == organizationId) {
      return existing;
    }
    final created =
        widget.repository ??
        AnalyticsRepository(
          firestoreService: FirestoreService(),
          organizationId: organizationId,
        );
    _repository = created;
    return created;
  }

  ProjectRepository _projectRepositoryFor(String organizationId) {
    return _projectRepository ??=
        widget.projectRepository ??
        ProjectRepository(
          firestoreService: FirestoreService(),
          organizationId: organizationId,
        );
  }

  SiteRepository _siteRepositoryFor(String organizationId) {
    return _siteRepository ??=
        widget.siteRepository ??
        SiteRepository(
          firestoreService: FirestoreService(),
          organizationId: organizationId,
        );
  }

  Future<void> _generate(String organizationId) async {
    setState(() {
      _isLoading = true;
      _error = null;
    });
    try {
      final dashboard = await _repositoryFor(
        organizationId,
      ).build(projectId: _projectId, siteId: _siteId, from: _from, to: _to);
      if (!mounted) return;
      setState(() => _dashboard = dashboard);
    } on AppException catch (e) {
      if (!mounted) return;
      setState(() => _error = e);
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _pickDateRange() async {
    final now = DateTime.now();
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(now.year - 2),
      lastDate: now.add(const Duration(days: 1)),
      initialDateRange: _from != null && _to != null
          ? DateTimeRange(start: _from!, end: _to!)
          : null,
    );
    if (picked != null) {
      setState(() {
        _from = picked.start;
        _to = picked.end;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final sessionController = context.watch<SessionController>();
    final l10n = context.l10n;
    final profile = sessionController.profile;
    final isPlatformAdministrator = profile?.isPlatformAdministrator ?? false;
    final membershipRole = sessionController.activeMembership?.role;
    // PHASE 2: an active Safety Officer reads organization-wide reports too
    // (this screen only reads and prints).
    final canManage =
        isPlatformAdministrator ||
        (membershipRole?.canReviewPendingAccounts ?? false) ||
        sessionController.isSafetyOversightReadOnly;
    final organizationId = isPlatformAdministrator
        ? _selectedOrganizationId
        : sessionController.activeOrganizationId;
    // A Foreman's `firestore.rules` read grant on `sites` is scoped to their
    // own `siteIds` only — an unconstrained `watchAll()` listing is refused
    // outright for them (unlike Admin/Site Manager) — see
    // SiteRepository.watchByIds's own doc comment.
    final foremanSiteIds = membershipRole == AppRole.foreman
        ? sessionController.activeMembership?.siteIds
        : null;

    if (!canManage) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Text(
            l10n.anNoAccess,
            style: AppTextStyles.bodyMedium,
            textAlign: TextAlign.center,
          ),
        ),
      );
    }

    if (organizationId == null) {
      return Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: OrganizationScopeSelector(
          selectedOrganizationId: _selectedOrganizationId,
          onChanged: (value) => setState(() => _selectedOrganizationId = value),
          repository: widget.organizationRepository,
        ),
      );
    }

    return LiveStreamBuilder<List<Project>>(
      streamKey: _projectRepositoryFor(organizationId),
      stream: () => _projectRepositoryFor(organizationId).watchAll(),
      builder: (context, projectSnapshot) {
        final projects = projectSnapshot.data ?? const <Project>[];

        final siteStream = foremanSiteIds != null
            ? _siteRepositoryFor(organizationId).watchByIds(foremanSiteIds)
            : _siteRepositoryFor(organizationId).watchAll();

        return LiveStreamBuilder<List<Site>>(
          streamKey: (organizationId, foremanSiteIds?.join(',')),
          stream: () => siteStream,
          builder: (context, siteSnapshot) {
            final sites = siteSnapshot.data ?? const <Site>[];
            final visibleSites = _projectId == null
                ? sites
                : sites.where((s) => s.projectId == _projectId).toList();

            return ListView(
              padding: const EdgeInsets.all(AppSpacing.md),
              physics: const AlwaysScrollableScrollPhysics(),
              children: [
                FeatureHeader(
                  title: l10n.navAnalytics,
                  subtitle: l10n.anSubtitle,
                  icon: Icons.insights,
                  color: AppColors.analytics,
                ),
                const SizedBox(height: AppSpacing.md),
                if (isPlatformAdministrator)
                  OrganizationScopeSelector(
                    selectedOrganizationId: _selectedOrganizationId,
                    onChanged: (value) =>
                        setState(() => _selectedOrganizationId = value),
                    repository: widget.organizationRepository,
                  ),
                if (_error != null) ...[
                  AuthErrorBanner(message: localizedReportError(l10n, _error!)),
                  const SizedBox(height: AppSpacing.md),
                ],
                Text(l10n.dsmProject, style: AppTextStyles.label),
                const SizedBox(height: AppSpacing.xs),
                ChoiceList<String>(
                  items: [
                    for (final project in projects) projectChoice(project),
                  ],
                  selected: _projectId,
                  noneLabel: l10n.dsmAllProjects,
                  searchHint: l10n.dsmSearchProjects,
                  onChanged: (value) => setState(() {
                    _projectId = value;
                    _siteId = null;
                  }),
                ),
                const SizedBox(height: AppSpacing.sm),
                Text(l10n.commonSite, style: AppTextStyles.label),
                const SizedBox(height: AppSpacing.xs),
                ChoiceList<String>(
                  items: [for (final site in visibleSites) siteChoice(site)],
                  selected: _siteId,
                  noneLabel: l10n.smAllSites,
                  searchHint: l10n.siteSelectSearch,
                  onChanged: (value) => setState(() => _siteId = value),
                ),
                const SizedBox(height: AppSpacing.sm),
                Text(l10n.anDateRange, style: AppTextStyles.label),
                const SizedBox(height: AppSpacing.xs),
                ConstrainedBox(
                  constraints: const BoxConstraints(
                    minHeight: AppSpacing.minTouchTarget,
                  ),
                  child: OutlinedButton.icon(
                    onPressed: _pickDateRange,
                    icon: const Icon(Icons.date_range_outlined),
                    label: Text(
                      _from == null || _to == null
                          ? l10n.anAllDates
                          : '${_formatDate(_from)} – ${_formatDate(_to)}',
                    ),
                  ),
                ),
                if (_from != null)
                  TextButton(
                    onPressed: () => setState(() {
                      _from = null;
                      _to = null;
                    }),
                    child: Text(l10n.anClearDates),
                  ),
                const SizedBox(height: AppSpacing.md),
                ConstrainedBox(
                  constraints: const BoxConstraints(
                    minHeight: AppSpacing.minTouchTarget,
                  ),
                  child: ElevatedButton.icon(
                    onPressed: _isLoading
                        ? null
                        : () => _generate(organizationId),
                    icon: const Icon(Icons.dashboard_outlined),
                    label: Text(
                      _isLoading ? l10n.commonLoading : l10n.commonRefresh,
                    ),
                  ),
                ),
                const SizedBox(height: AppSpacing.lg),
                if (_isLoading)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: AppSpacing.xl),
                    child: Center(child: CircularProgressIndicator()),
                  )
                else if (_dashboard == null)
                  const _EmptyDashboard()
                else
                  _DashboardView(dashboard: _dashboard!),
              ],
            );
          },
        );
      },
    );
  }
}

class _EmptyDashboard extends StatelessWidget {
  const _EmptyDashboard();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.xl),
      child: Column(
        children: [
          const Icon(
            Icons.bar_chart_outlined,
            size: 48,
            color: AppColors.textSecondary,
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(
            context.l10n.anEmpty,
            style: AppTextStyles.bodyMedium,
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }
}

class _DashboardView extends StatelessWidget {
  const _DashboardView({required this.dashboard});

  final AnalyticsDashboard dashboard;

  @override
  Widget build(BuildContext context) {
    final hasAnyData =
        dashboard.meetings.totalCount > 0 ||
        dashboard.safetyAlerts.totalCount > 0 ||
        dashboard.correctiveActions.totalCount > 0;
    final l10n = context.l10n;

    if (!hasAnyData) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.xl),
        child: Text(
          l10n.anNoData,
          style: AppTextStyles.bodyMedium,
          textAlign: TextAlign.center,
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _SectionTitle('Safety Meetings', l10n.anSafetyMeetings),
        _MetricRow(
          cards: [
            _MetricCard(
              tone: 'Completed',
              label: l10n.anCompleted,
              value: '${dashboard.meetings.completedCount}',
            ),
            _MetricCard(
              tone: 'In Progress',
              label: l10n.anInProgress,
              value: '${dashboard.meetings.inProgressCount}',
            ),
          ],
        ),
        if (dashboard.meetings.bySite.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.sm),
          _BarBreakdown(
            title: l10n.anMeetingsBySite,
            values: dashboard.meetings.bySite,
            color: AppColors.meetings,
          ),
        ],
        if (dashboard.meetings.byDate.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.sm),
          _BarBreakdown(
            title: l10n.anMeetingsByDate,
            values: dashboard.meetings.byDate,
            color: AppColors.meetings,
          ),
        ],
        const SizedBox(height: AppSpacing.lg),
        _SectionTitle('Attendance', l10n.anAttendance),
        _AttendanceSection(metrics: dashboard.attendance),
        const SizedBox(height: AppSpacing.lg),
        _SectionTitle('Concerns', l10n.fdConcerns),
        _ConcernSection(metrics: dashboard.concerns),
        const SizedBox(height: AppSpacing.lg),
        _SectionTitle('Corrective Actions', l10n.navCorrectiveActions),
        _CorrectiveActionSection(metrics: dashboard.correctiveActions),
        const SizedBox(height: AppSpacing.lg),
        _SectionTitle('Safety Alerts', l10n.navSafetyAlerts),
        _SafetyAlertSection(metrics: dashboard.safetyAlerts),
      ],
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.style, this.title);

  /// The English section name, which picks the section's color and icon.
  final String style;

  /// The section name in the user's language.
  final String title;

  static const _styles = <String, (Color, IconData)>{
    'Safety Meetings': (AppColors.meetings, Icons.groups),
    'Attendance': (AppColors.people, Icons.how_to_reg),
    'Concerns': (AppColors.hazards, Icons.report_problem),
    'Corrective Actions': (AppColors.correctiveActions, Icons.build_circle),
    'Safety Alerts': (AppColors.safetyAlerts, Icons.campaign),
    'Safety Learning': (AppColors.learning, Icons.school),
  };

  @override
  Widget build(BuildContext context) {
    final (color, icon) =
        _styles[style] ?? (AppColors.analytics, Icons.insights);
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
      child: FeatureSectionTitle(title: title, icon: icon, color: color),
    );
  }
}

class _MetricRow extends StatelessWidget {
  const _MetricRow({required this.cards});

  final List<_MetricCard> cards;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: AppSpacing.sm,
      runSpacing: AppSpacing.sm,
      children: [for (final card in cards) SizedBox(width: 150, child: card)],
    );
  }
}

class _MetricCard extends StatelessWidget {
  const _MetricCard({
    required this.tone,
    required this.label,
    required this.value,
    this.color,
  });

  /// The English metric name, which picks the card's color.
  final String tone;

  /// The metric name in the user's language.
  final String label;
  final String value;
  final Color? color;

  /// A color for the metric's meaning when none is given: done is green,
  /// open/outstanding orange, overdue/absent red, rates purple.
  static Color _colorFor(String label) {
    final lower = label.toLowerCase();
    if (lower.contains('overdue') || lower == 'absent' || lower == 'active') {
      return AppColors.danger;
    }
    if (lower.contains('completed') ||
        lower == 'present' ||
        lower == 'resolved') {
      return AppColors.success;
    }
    if (lower == 'open' || lower == 'outstanding') return AppColors.hazards;
    if (lower.contains('progress')) return AppColors.analytics;
    if (lower == 'acknowledged') return AppColors.warning;
    if (lower.contains('%') || lower.contains('rate')) {
      return AppColors.learning;
    }
    return AppColors.meetings;
  }

  @override
  Widget build(BuildContext context) {
    final accent = color ?? _colorFor(tone);
    return Card(
      margin: EdgeInsets.zero,
      color: Color.alphaBlend(
        accent.withValues(alpha: 0.09),
        Theme.of(context).colorScheme.surface,
      ),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: accent.withValues(alpha: 0.45)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 28,
              height: 4,
              decoration: BoxDecoration(
                color: accent,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            Text(
              value,
              style: AppTextStyles.headlineMedium.copyWith(
                color: AppColors.readable(accent, Theme.of(context).brightness),
              ),
            ),
            const SizedBox(height: AppSpacing.xs),
            Text(label, style: AppTextStyles.bodyMedium),
          ],
        ),
      ),
    );
  }
}

/// A simple horizontal-bar breakdown — proportional bars sized against the
/// largest value, with a numeric label. Deliberately not a charting
/// library: this stage's scope is "simple summary information," not a
/// general analytics/visualization surface.
class _BarBreakdown extends StatelessWidget {
  const _BarBreakdown({
    required this.title,
    required this.values,
    this.color = AppColors.analytics,
  });

  final String title;
  final Map<String, int> values;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final maxValue = values.values.isEmpty
        ? 0
        : values.values.reduce((a, b) => a > b ? a : b);
    final entries = values.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));

    return Card(
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: color.withValues(alpha: 0.4)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.bar_chart, size: 18, color: color),
                const SizedBox(width: AppSpacing.xs),
                // Flexible: wraps on a narrow phone with large text.
                Flexible(child: Text(title, style: AppTextStyles.label)),
              ],
            ),
            const SizedBox(height: AppSpacing.sm),
            for (final entry in entries)
              Padding(
                padding: const EdgeInsets.only(bottom: AppSpacing.xs),
                child: Row(
                  children: [
                    SizedBox(
                      width: 96,
                      child: Text(
                        entry.key,
                        style: AppTextStyles.bodyMedium,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppSpacing.xs,
                        ),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(4),
                          child: LinearProgressIndicator(
                            value: maxValue == 0 ? 0 : entry.value / maxValue,
                            minHeight: 10,
                            // Previously hardcoded to AppColors.background
                            // (light-mode near-white) regardless of theme —
                            // in dark mode this rendered a bright track
                            // against a near-black page. surfaceContainerHighest
                            // is Material 3's own theme-aware "recessed
                            // track" color, correct in both themes.
                            backgroundColor: Theme.of(
                              context,
                            ).colorScheme.surfaceContainerHighest,
                            valueColor: AlwaysStoppedAnimation(color),
                          ),
                        ),
                      ),
                    ),
                    SizedBox(
                      width: 24,
                      child: Text(
                        '${entry.value}',
                        style: AppTextStyles.bodyMedium,
                        textAlign: TextAlign.right,
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _AttendanceSection extends StatelessWidget {
  const _AttendanceSection({required this.metrics});

  final AttendanceMetrics metrics;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return _MetricRow(
      cards: [
        _MetricCard(
          tone: 'Present',
          label: l10n.anPresent,
          value: '${metrics.presentCount}',
        ),
        _MetricCard(
          tone: 'Absent',
          label: l10n.anAbsent,
          value: '${metrics.absentCount}',
        ),
        _MetricCard(
          tone: 'Attendance %',
          label: l10n.anAttendancePercent,
          value: '${metrics.attendancePercentage.toStringAsFixed(0)}%',
        ),
      ],
    );
  }
}

class _ConcernSection extends StatelessWidget {
  const _ConcernSection({required this.metrics});

  final ConcernMetrics metrics;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _MetricRow(
          cards: [
            _MetricCard(
              tone: 'Total',
              label: l10n.anTotal,
              value: '${metrics.totalCount}',
            ),
            _MetricCard(
              tone: 'Open',
              label: l10n.anOpen,
              value: '${metrics.openCount}',
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.sm),
        _BarBreakdown(
          title: l10n.anConcernsByCategory,
          color: AppColors.hazards,
          values: {
            for (final entry in metrics.byCategory.entries)
              localizedConcernCategory(l10n, entry.key): entry.value,
          },
        ),
      ],
    );
  }
}

class _CorrectiveActionSection extends StatelessWidget {
  const _CorrectiveActionSection({required this.metrics});

  final CorrectiveActionMetrics metrics;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return _MetricRow(
      cards: [
        _MetricCard(
          tone: 'Total',
          label: l10n.anTotal,
          value: '${metrics.totalCount}',
        ),
        _MetricCard(
          tone: 'Open',
          label: l10n.anOpen,
          value: '${metrics.openCount}',
        ),
        _MetricCard(
          tone: 'In Progress',
          label: l10n.anInProgress,
          value: '${metrics.inProgressCount}',
        ),
        _MetricCard(
          tone: 'Completed',
          label: l10n.anCompleted,
          value: '${metrics.completedCount}',
        ),
        _MetricCard(
          tone: 'Overdue',
          label: l10n.anOverdue,
          value: '${metrics.overdueCount}',
          color: metrics.overdueCount > 0 ? AppColors.danger : null,
        ),
        _MetricCard(
          tone: 'Completion Rate',
          label: l10n.anCompletionRate,
          value: '${metrics.completionRate.toStringAsFixed(0)}%',
        ),
      ],
    );
  }
}

class _SafetyAlertSection extends StatelessWidget {
  const _SafetyAlertSection({required this.metrics});

  final SafetyAlertMetrics metrics;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _MetricRow(
          cards: [
            _MetricCard(
              tone: 'Active',
              label: l10n.anActive,
              value: '${metrics.activeCount}',
            ),
            _MetricCard(
              tone: 'Acknowledged',
              label: l10n.anAcknowledged,
              value: '${metrics.acknowledgedCount}',
            ),
            _MetricCard(
              tone: 'Resolved',
              label: l10n.anResolved,
              value: '${metrics.resolvedCount}',
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.sm),
        _BarBreakdown(
          title: l10n.anAlertsBySeverity,
          color: AppColors.safetyAlerts,
          values: {
            for (final entry in metrics.bySeverity.entries)
              localizedAlertSeverity(l10n, entry.key): entry.value,
          },
        ),
        const SizedBox(height: AppSpacing.sm),
        _BarBreakdown(
          title: l10n.anAlertsByCategory,
          color: AppColors.safetyAlerts,
          values: {
            for (final entry in metrics.byCategory.entries)
              localizedAlertCategory(l10n, entry.key): entry.value,
          },
        ),
      ],
    );
  }
}

String _formatDate(DateTime? date) {
  if (date == null) return '—';
  final month = date.month.toString().padLeft(2, '0');
  final day = date.day.toString().padLeft(2, '0');
  return '${date.year}-$month-$day';
}
