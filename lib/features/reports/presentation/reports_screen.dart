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
import '../../corrective_actions/domain/corrective_action_status.dart';
import '../../organizations/data/organization_repository.dart';
import '../../organizations/data/project_repository.dart';
import '../../organizations/data/site_repository.dart';
import '../../organizations/domain/project.dart';
import '../../organizations/domain/site.dart';
import '../data/reports_repository.dart';
import '../domain/corrective_action_report_row.dart';
import '../domain/daily_safety_meeting_report_row.dart';
import '../domain/report_category.dart';
import '../domain/safety_alert_report_row.dart';
import '../../../core/widgets/feature_header.dart';
import '../../../l10n/l10n.dart';
import '../../../l10n/safety_labels.dart';

/// The Reports screen — read-only operational summaries across the four
/// report categories this foundation supports.
///
/// **Authorized management users only**, using the exact same role gate
/// [CorrectiveActionsScreen]/[SafetyAlertsScreen] already use
/// (`AppRole.canReviewPendingAccounts` — `admin`/`siteManager`), reused
/// rather than re-derived: this is not a new
/// RBAC concept, it is the existing reviewer-role boundary applied to a
/// fourth screen. A `foreman`/`worker` sees an access message instead.
///
/// Every report is generated on demand ("Generate Report") rather than
/// streamed live — this is a summary/analysis surface, not an operational
/// worklist, so a point-in-time snapshot matches user expectations better
/// than a continuously-resorting live view, and avoids re-running the
/// per-meeting attendance/concern fan-out in [ReportsRepository] on every
/// Firestore write anywhere in the organization.
class ReportsScreen extends StatefulWidget {
  const ReportsScreen({
    super.key,
    this.repository,
    this.projectRepository,
    this.siteRepository,
    this.organizationRepository,
  });

  /// Injected in tests. Production builds pass nothing and the state
  /// constructs the real dependencies scoped to the signed-in user's
  /// organization.
  final ReportsRepository? repository;
  final ProjectRepository? projectRepository;
  final SiteRepository? siteRepository;

  /// Injected in tests. Backs [OrganizationScopeSelector] for a System
  /// Administrator, who has no organization of their own to scope
  /// [repository]/[projectRepository]/[siteRepository] to.
  final OrganizationRepository? organizationRepository;

  @override
  State<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends State<ReportsScreen> {
  ReportsRepository? _repository;
  ProjectRepository? _projectRepository;
  SiteRepository? _siteRepository;

  ReportCategory _category = ReportCategory.dailySafetyMeetings;
  String? _projectId;
  String? _siteId;
  DateTime? _from;
  DateTime? _to;

  bool _isLoading = false;
  AppException? _error;
  bool _hasGenerated = false;
  String? _selectedOrganizationId;
  List<DailySafetyMeetingReportRow> _meetingRows = const [];
  List<SafetyAlertReportRow> _alertRows = const [];
  List<CorrectiveActionReportRow> _actionRows = const [];

  ReportsRepository _repositoryFor(String organizationId) {
    final existing = _repository;
    if (existing != null && existing.organizationId == organizationId) {
      return existing;
    }
    final created =
        widget.repository ??
        ReportsRepository(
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
      final repository = _repositoryFor(organizationId);
      switch (_category) {
        case ReportCategory.dailySafetyMeetings:
          _meetingRows = await repository.buildDailySafetyMeetingReport(
            projectId: _projectId,
            siteId: _siteId,
            from: _from,
            to: _to,
          );
        case ReportCategory.safetyAlerts:
          _alertRows = await repository.buildSafetyAlertsReport(
            siteId: _siteId,
            from: _from,
            to: _to,
          );
        case ReportCategory.correctiveActions:
          _actionRows = await repository.buildCorrectiveActionsReport(
            siteId: _siteId,
            from: _from,
            to: _to,
          );
      }
      if (!mounted) return;
      setState(() => _hasGenerated = true);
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
            l10n.repNoAccess,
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
                  title: l10n.navReports,
                  subtitle: l10n.repSubtitle(
                    localizedReportCategory(l10n, _category),
                  ),
                  icon: Icons.summarize,
                  color: _categoryColor(_category),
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
                ChoiceList<ReportCategory>(
                  label: l10n.repReport,
                  selected: _category,
                  onChanged: (category) {
                    if (category != null) {
                      setState(() {
                        _category = category;
                        _hasGenerated = false;
                      });
                    }
                  },
                  items: [
                    for (final category in ReportCategory.values)
                      ChoiceItem(
                        value: category,
                        title: localizedReportCategory(l10n, category),
                        color: _categoryColor(category),
                        icon: _categoryIcon(category),
                      ),
                  ],
                  allowDeselect: false,
                ),
                if (_category == ReportCategory.dailySafetyMeetings) ...[
                  const SizedBox(height: AppSpacing.sm),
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
                ],
                ...[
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
                ],
                const SizedBox(height: AppSpacing.md),
                ConstrainedBox(
                  constraints: const BoxConstraints(
                    minHeight: AppSpacing.minTouchTarget,
                  ),
                  child: ElevatedButton.icon(
                    onPressed: _isLoading
                        ? null
                        : () => _generate(organizationId),
                    icon: const Icon(Icons.summarize_outlined),
                    label: Text(
                      _isLoading ? l10n.repGenerating : l10n.repGenerate,
                    ),
                  ),
                ),
                const SizedBox(height: AppSpacing.lg),
                if (_isLoading)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: AppSpacing.xl),
                    child: Center(child: CircularProgressIndicator()),
                  )
                else if (_hasGenerated)
                  _ReportResults(
                    category: _category,
                    meetingRows: _meetingRows,
                    alertRows: _alertRows,
                    actionRows: _actionRows,
                  ),
              ],
            );
          },
        );
      },
    );
  }
}

class _ReportResults extends StatelessWidget {
  const _ReportResults({
    required this.category,
    required this.meetingRows,
    required this.alertRows,
    required this.actionRows,
  });

  final ReportCategory category;
  final List<DailySafetyMeetingReportRow> meetingRows;
  final List<SafetyAlertReportRow> alertRows;
  final List<CorrectiveActionReportRow> actionRows;

  @override
  Widget build(BuildContext context) {
    switch (category) {
      case ReportCategory.dailySafetyMeetings:
        return _DailySafetyMeetingReportView(rows: meetingRows);
      case ReportCategory.safetyAlerts:
        return _SafetyAlertsReportView(rows: alertRows);
      case ReportCategory.correctiveActions:
        return _CorrectiveActionsReportView(rows: actionRows);
    }
  }
}

class _EmptyReport extends StatelessWidget {
  const _EmptyReport();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.xl),
      child: Column(
        children: [
          const Icon(
            Icons.insert_drive_file_outlined,
            size: 48,
            color: AppColors.textSecondary,
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(
            context.l10n.repEmpty,
            style: AppTextStyles.bodyMedium,
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }
}

/// Each report's accent color and icon — matching its feature elsewhere.
Color _categoryColor(ReportCategory category) => switch (category) {
  ReportCategory.dailySafetyMeetings => AppColors.meetings,
  ReportCategory.safetyAlerts => AppColors.safetyAlerts,
  ReportCategory.correctiveActions => AppColors.correctiveActions,
};

IconData _categoryIcon(ReportCategory category) => switch (category) {
  ReportCategory.dailySafetyMeetings => Icons.groups,
  ReportCategory.safetyAlerts => Icons.campaign,
  ReportCategory.correctiveActions => Icons.build_circle,
};

/// The shape for one result row in a report, edged in its report's color.
RoundedRectangleBorder _rowShape(Color color) => RoundedRectangleBorder(
  borderRadius: BorderRadius.circular(12),
  side: BorderSide(color: color.withValues(alpha: 0.45)),
);

class _SummaryCard extends StatelessWidget {
  const _SummaryCard({
    required this.tone,
    required this.label,
    required this.value,
  });

  /// The English summary name, which picks the card's color.
  final String tone;

  /// The summary name in the user's language.
  final String label;
  final String value;

  static Color _colorFor(String label) {
    final lower = label.toLowerCase();
    if (lower.contains('overdue') || lower == 'active') {
      return AppColors.danger;
    }
    if (lower.contains('completed') || lower == 'resolved') {
      return AppColors.success;
    }
    if (lower.contains('concern')) return AppColors.hazards;
    if (lower.contains('%') || lower.contains('rate')) {
      return AppColors.learning;
    }
    return AppColors.meetings;
  }

  @override
  Widget build(BuildContext context) {
    final accent = _colorFor(tone);
    return Card(
      margin: EdgeInsets.zero,
      color: Color.alphaBlend(
        accent.withValues(alpha: 0.09),
        Theme.of(context).colorScheme.surface,
      ),
      shape: _rowShape(accent),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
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

class _DailySafetyMeetingReportView extends StatelessWidget {
  const _DailySafetyMeetingReportView({required this.rows});

  final List<DailySafetyMeetingReportRow> rows;

  @override
  Widget build(BuildContext context) {
    if (rows.isEmpty) return const _EmptyReport();

    final totalConcerns = rows.fold<int>(0, (sum, r) => sum + r.concernCount);
    final totalActions = rows.fold<int>(
      0,
      (sum, r) => sum + r.correctiveActionCount,
    );
    final l10n = context.l10n;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: _SummaryCard(
                tone: 'Meetings',
                label: l10n.navMeetings,
                value: '${rows.length}',
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: _SummaryCard(
                tone: 'Concerns',
                label: l10n.fdConcerns,
                value: '$totalConcerns',
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: _SummaryCard(
                tone: 'Corrective Actions',
                label: l10n.navCorrectiveActions,
                value: '$totalActions',
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.md),
        for (final row in rows) ...[
          Card(
            margin: EdgeInsets.zero,
            shape: _rowShape(AppColors.meetings),
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.md),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${row.projectName} · ${row.siteName}',
                    style: AppTextStyles.titleLarge,
                  ),
                  Text(
                    '${row.date} · ${localizedDailyMeetingStatus(l10n, row.status)}',
                    style: AppTextStyles.bodyMedium,
                  ),
                  Text(
                    l10n.repForeman(row.foremanId),
                    style: AppTextStyles.bodyMedium,
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  Text(
                    l10n.repActivitiesPoints(
                      row.activityCount,
                      row.meetingPointCount,
                    ),
                    style: AppTextStyles.bodyMedium,
                  ),
                  Text(
                    l10n.repAttendance(row.presentCount, row.absentCount),
                    style: AppTextStyles.bodyMedium,
                  ),
                  Text(
                    l10n.repConcernsActions(
                      row.concernCount,
                      row.correctiveActionCount,
                    ),
                    style: AppTextStyles.bodyMedium,
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
        ],
      ],
    );
  }
}

class _SafetyAlertsReportView extends StatelessWidget {
  const _SafetyAlertsReportView({required this.rows});

  final List<SafetyAlertReportRow> rows;

  @override
  Widget build(BuildContext context) {
    if (rows.isEmpty) return const _EmptyReport();

    final activeCount = rows.where((r) => r.status.id == 'active').length;
    final resolvedCount = rows.where((r) => r.status.id == 'resolved').length;
    final l10n = context.l10n;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: _SummaryCard(
                tone: 'Total',
                label: l10n.anTotal,
                value: '${rows.length}',
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: _SummaryCard(
                tone: 'Active',
                label: l10n.anActive,
                value: '$activeCount',
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: _SummaryCard(
                tone: 'Resolved',
                label: l10n.anResolved,
                value: '$resolvedCount',
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.md),
        for (final row in rows) ...[
          Card(
            margin: EdgeInsets.zero,
            shape: _rowShape(AppColors.safetyAlerts),
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.md),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(row.siteName, style: AppTextStyles.titleLarge),
                  Text(
                    '${localizedAlertSeverity(l10n, row.severity)} · '
                    '${localizedAlertCategory(l10n, row.category)} · '
                    '${localizedAlertStatus(l10n, row.status)}',
                    style: AppTextStyles.bodyMedium,
                  ),
                  Text(
                    [
                      l10n.repCreated(_formatDate(row.createdAt)),
                      if (row.resolvedAt != null)
                        l10n.repResolvedOn(_formatDate(row.resolvedAt)),
                    ].join(' · '),
                    style: AppTextStyles.bodyMedium,
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
        ],
      ],
    );
  }
}

class _CorrectiveActionsReportView extends StatelessWidget {
  const _CorrectiveActionsReportView({required this.rows});

  final List<CorrectiveActionReportRow> rows;

  @override
  Widget build(BuildContext context) {
    if (rows.isEmpty) return const _EmptyReport();

    final now = DateTime.now();
    final overdueCount = rows.where((r) => r.isOverdueAsOf(now)).length;
    final completedCount = rows
        .where((r) => r.status == CorrectiveActionStatus.completed)
        .length;
    final l10n = context.l10n;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: _SummaryCard(
                tone: 'Total',
                label: l10n.anTotal,
                value: '${rows.length}',
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: _SummaryCard(
                tone: 'Overdue',
                label: l10n.anOverdue,
                value: '$overdueCount',
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: _SummaryCard(
                tone: 'Completed',
                label: l10n.anCompleted,
                value: '$completedCount',
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.md),
        for (final row in rows) ...[
          Card(
            margin: EdgeInsets.zero,
            shape: _rowShape(AppColors.correctiveActions),
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.md),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(row.title, style: AppTextStyles.titleLarge),
                      ),
                      if (row.isOverdueAsOf(now))
                        _Badge(label: l10n.anOverdue, color: AppColors.danger),
                    ],
                  ),
                  Text(row.siteName, style: AppTextStyles.bodyMedium),
                  Text(
                    l10n.repAssigned(row.assignedToName),
                    style: AppTextStyles.bodyMedium,
                  ),
                  Text(
                    '${l10n.repDue(_formatDate(row.dueDate))} · '
                    '${localizedCorrectiveActionStatus(l10n, row.status)}',
                    style: AppTextStyles.bodyMedium,
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
        ],
      ],
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.sm,
        vertical: AppSpacing.xs,
      ),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: AppTextStyles.label.copyWith(color: AppColors.onColor(color)),
      ),
    );
  }
}

String _formatDate(DateTime? date) {
  if (date == null) return '—';
  final month = date.month.toString().padLeft(2, '0');
  final day = date.day.toString().padLeft(2, '0');
  return '${date.year}-$month-$day';
}
