import '../../../l10n/safety_labels.dart';
import '../../../l10n/l10n.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import '../../../core/widgets/live_stream_builder.dart';
import '../../../core/widgets/choice_list.dart';
import 'package:provider/provider.dart';
import '../../../core/errors/app_exception.dart';
import '../../../core/services/firestore_service.dart';
import '../../../core/services/session_controller.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/widgets/accent_card.dart';
import '../../../core/widgets/color_choice_chips.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../core/widgets/feature_header.dart';
import '../../../core/widgets/organization_scope_selector.dart';
import '../../authentication/presentation/auth_error_banner.dart';
import '../../organizations/data/organization_repository.dart';
import '../../organizations/data/project_repository.dart';
import '../../organizations/data/site_repository.dart';
import '../../organizations/domain/project.dart';
import '../../organizations/domain/site.dart';
import '../../organizations/presentation/site_select_list.dart';
import '../data/safety_alert_repository.dart';
import '../data/safety_alert_service.dart';
import '../domain/safety_alert.dart';
import '../domain/safety_alert_category.dart';
import '../domain/safety_alert_severity.dart';
import '../domain/safety_alert_status.dart';
import '../../authentication/domain/app_role.dart';
import '../../daily_safety_meetings/data/daily_safety_meeting_repository.dart';
import '../../../core/widgets/mobile_title.dart';
import '../../../core/widgets/safety_visual_cards.dart';

/// The Safety Alerts screen.
///
/// **Two audiences, one screen.** An authorized reviewer
/// (`admin`/`siteManager` — the same role set
/// `AppRole.canReviewPendingAccounts` already grants review authority to
/// elsewhere in this app, reused here exactly like
/// [CorrectiveActionsScreen]'s own authority check) sees every
/// alert across the organization with severity/status filters and
/// acknowledge/resolve controls. A `worker`/`foreman` — anyone without that
/// role — sees a simpler, read-only list narrowed to their own assigned
/// site(s), matching the task's "Workers/foremen can view alerts applicable
/// to their organization/site" requirement. Neither audience can create,
/// acknowledge or resolve an alert from a client that isn't an authorized
/// reviewer; `safety_alert_callable.ts` re-checks the same role server-side
/// regardless of what this screen shows.
class SafetyAlertsScreen extends StatefulWidget {
  const SafetyAlertsScreen({
    super.key,
    this.repository,
    this.service,
    this.siteRepository,
    this.organizationRepository,
    this.todaysMeetingSiteLookup,
  });

  /// Injected in tests. Production builds pass nothing and the state
  /// constructs the real dependencies scoped to the signed-in user's
  /// organization.
  final SafetyAlertRepository? repository;
  final SafetyAlertService? service;
  final SiteRepository? siteRepository;

  /// Injected in tests. Backs [OrganizationScopeSelector] for a System
  /// Administrator, who has no organization of their own to scope
  /// [repository]/[siteRepository] to.
  final OrganizationRepository? organizationRepository;

  /// Injected in tests. Finds the site of the Foreman's own meeting today,
  /// used to pre-select "where you are" on a new alert when they have more
  /// than one site. Defaults to reading their meeting history.
  final Future<String?> Function(String organizationId, String foremanUid)?
  todaysMeetingSiteLookup;

  @override
  State<SafetyAlertsScreen> createState() => _SafetyAlertsScreenState();
}

class _SafetyAlertsScreenState extends State<SafetyAlertsScreen> {
  late final SafetyAlertService _service =
      widget.service ?? SafetyAlertService();

  SafetyAlertRepository? _repository;
  SiteRepository? _siteRepository;

  String? _errorMessage;
  bool _isSaving = false;
  SafetyAlertStatus? _statusFilter;
  SafetyAlertSeverity? _severityFilter;
  String? _selectedOrganizationId;

  SafetyAlertRepository _repositoryFor(String organizationId) {
    final existing = _repository;
    if (existing != null && existing.organizationId == organizationId) {
      return existing;
    }
    final created =
        widget.repository ??
        SafetyAlertRepository(
          firestoreService: FirestoreService(),
          organizationId: organizationId,
        );
    _repository = created;
    return created;
  }

  SiteRepository _siteRepositoryFor(String organizationId) {
    final existing = _siteRepository;
    if (existing != null && existing.organizationId == organizationId) {
      return existing;
    }
    final created =
        widget.siteRepository ??
        SiteRepository(
          firestoreService: FirestoreService(),
          organizationId: organizationId,
        );
    _siteRepository = created;
    return created;
  }

  Future<void> _acknowledge(String organizationId, SafetyAlert alert) => _run(
    () => _service.acknowledgeSafetyAlert(
      organizationId: organizationId,
      alertId: alert.id,
    ),
  );

  Future<void> _resolve(String organizationId, SafetyAlert alert) => _run(
    () => _service.resolveSafetyAlert(
      organizationId: organizationId,
      alertId: alert.id,
    ),
  );

  Future<void> _run(Future<void> Function() action) async {
    setState(() {
      _isSaving = true;
      _errorMessage = null;
    });
    try {
      await action();
    } on AppException catch (e) {
      if (!mounted) return;
      setState(() => _errorMessage = localizedError(context.l10n, e));
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  /// The site of [foremanUid]'s own meeting today, if they have started
  /// one — the best available signal of where they are right now.
  Future<String?> _todaysMeetingSite(
    String organizationId,
    String foremanUid,
  ) async {
    final lookup = widget.todaysMeetingSiteLookup;
    if (lookup != null) return lookup(organizationId, foremanUid);
    try {
      final meetings =
          await DailySafetyMeetingRepository(
                firestoreService: FirestoreService(),
                organizationId: organizationId,
              )
              .watchHistoryForForeman(foremanUid)
              .first
              .timeout(const Duration(seconds: 5));
      // Meetings are dated by the server's UTC day.
      final today = DateTime.now().toUtc().toIso8601String().substring(0, 10);
      for (final meeting in meetings) {
        if (meeting.date == today) return meeting.siteId;
      }
    } catch (_) {
      // No hint — the Foreman simply picks the site.
    }
    return null;
  }

  Future<void> _openCreateDialog(
    String organizationId,
    List<Site> sites, {
    String? foremanUid,
  }) async {
    if (sites.isEmpty) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(context.l10n.alNoSite)));
      return;
    }
    String? initialSiteId;
    if (sites.length == 1) {
      initialSiteId = sites.single.id;
    } else if (foremanUid != null) {
      initialSiteId = await _todaysMeetingSite(organizationId, foremanUid);
      if (!sites.any((site) => site.id == initialSiteId)) {
        initialSiteId = null;
      }
    }
    if (!mounted) return;
    // Project-first: name the projects these sites belong to so the
    // dialog can filter by project before site (a reviewer serving
    // several projects must not mix them up). Best-effort only.
    var projects = const <Project>[];
    if (Firebase.apps.isNotEmpty) {
      try {
        projects = await ProjectRepository(
          firestoreService: FirestoreService(),
          organizationId: organizationId,
        ).watchAll().first;
      } on Object {
        projects = const <Project>[];
      }
    }
    if (!mounted) return;
    final result = await Navigator.of(context, rootNavigator: true)
        .push<_SafetyAlertFormResult>(
          MaterialPageRoute(
            fullscreenDialog: true,
            builder: (_) => _SafetyAlertFormDialog(
              sites: sites,
              projects: projects,
              initialSiteId: initialSiteId,
            ),
          ),
        );
    if (result == null) return;
    await _run(
      () => _service.createSafetyAlert(
        organizationId: organizationId,
        projectId: result.site.projectId,
        siteId: result.site.id,
        title: result.title,
        description: result.description,
        severity: result.severity.id,
        category: result.category.id,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final sessionController = context.watch<SessionController>();
    final profile = sessionController.profile;
    final membership = sessionController.activeMembership;
    final isPlatformAdministrator = profile?.isPlatformAdministrator ?? false;
    final canManage =
        isPlatformAdministrator ||
        (membership?.role.canReviewPendingAccounts ?? false);
    final siteIds = membership?.siteIds ?? const <String>[];
    // Admin and Site Manager work across the whole organization; a Foreman
    // raises and manages alerts only at their own site(s) — the server
    // enforces the same rule (`requireForemanSiteScope`).
    // PHASE 2: a Safety Officer also sees every site's alerts — read only:
    // canManage stays false for her, so no New Alert / Acknowledge /
    // Resolve.
    final isOrganizationWide =
        isPlatformAdministrator ||
        membership?.role == AppRole.siteManager ||
        sessionController.isSafetyOversightReadOnly;
    final isForeman =
        !isPlatformAdministrator && membership?.role == AppRole.foreman;
    final organizationId = isPlatformAdministrator
        ? _selectedOrganizationId
        : sessionController.activeOrganizationId;

    if (organizationId == null) {
      if (isPlatformAdministrator) {
        return Padding(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: OrganizationScopeSelector(
            selectedOrganizationId: _selectedOrganizationId,
            onChanged: (value) =>
                setState(() => _selectedOrganizationId = value),
            repository: widget.organizationRepository,
          ),
        );
      }
      return Center(
        child: Padding(
          padding: EdgeInsets.all(AppSpacing.lg),
          child: Text(
            context.l10n.alNoOrganization,
            style: AppTextStyles.bodyMedium,
            textAlign: TextAlign.center,
          ),
        ),
      );
    }

    return LiveStreamBuilder<List<SafetyAlert>>(
      streamKey: (
        _repositoryFor(organizationId),
        isOrganizationWide,
        siteIds.join(','),
      ),
      // PHASE 3: a Worker/Foreman reads alerts only for their own sites.
      stream: () => _repositoryFor(
        organizationId,
      ).watchForOrganization(siteIds: isOrganizationWide ? null : siteIds),
      builder: (context, alertSnapshot) {
        final allAlerts = alertSnapshot.data ?? const <SafetyAlert>[];
        final isLoading =
            alertSnapshot.connectionState == ConnectionState.waiting;

        // A worker/foreman sees only alerts for their own assigned
        // site(s) — PHASE 3: enforced by `firestore.rules` too, and the
        // query above asks only for those sites.
        final visibleAlerts = isOrganizationWide
            ? allAlerts
            : allAlerts.where((a) => siteIds.contains(a.siteId)).toList();

        final filteredAlerts = visibleAlerts.where((alert) {
          if (_statusFilter != null && alert.status != _statusFilter) {
            return false;
          }
          if (_severityFilter != null && alert.severity != _severityFilter) {
            return false;
          }
          return true;
        }).toList();

        // A worker/foreman's `firestore.rules` read grant on `sites` is
        // scoped to their own `siteIds` only — an unconstrained `watchAll()`
        // listing is refused outright for them (see
        // SiteRepository.watchByIds's own doc comment), so a non-reviewer
        // must query by id directly.
        final siteStream = isOrganizationWide
            ? _siteRepositoryFor(organizationId).watchAll()
            : _siteRepositoryFor(organizationId).watchByIds(siteIds);

        return LiveStreamBuilder<List<Site>>(
          streamKey: (organizationId, isOrganizationWide, siteIds.join(',')),
          stream: () => siteStream,
          builder: (context, siteSnapshot) {
            final sites = siteSnapshot.data ?? const <Site>[];
            final sitesById = {for (final site in sites) site.id: site};
            final l10n = context.l10n;

            return Scaffold(
              floatingActionButton: canManage
                  ? FloatingActionButton.extended(
                      onPressed: () => _openCreateDialog(
                        organizationId,
                        sites,
                        foremanUid: isForeman ? profile?.uid : null,
                      ),
                      icon: const Icon(Icons.add_alert_outlined),
                      label: Text(l10n.alNew),
                    )
                  : null,
              body: ListView(
                padding: const EdgeInsets.all(AppSpacing.md),
                physics: const AlwaysScrollableScrollPhysics(),
                children: [
                  FeatureHeader(
                    title: l10n.alTitle,
                    subtitle: isOrganizationWide
                        ? l10n.alCountAll(visibleAlerts.length)
                        : l10n.alCountMine(visibleAlerts.length),
                    icon: Icons.campaign,
                    color: AppColors.safetyAlerts,
                    chips: [
                      for (final status in SafetyAlertStatus.values)
                        FeatureChip(
                          icon: _statusIcon(status),
                          label: l10n.alStatusCount(
                            visibleAlerts
                                .where((a) => a.status == status)
                                .length,
                            localizedAlertStatus(l10n, status).toLowerCase(),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.md),
                  if (isPlatformAdministrator)
                    OrganizationScopeSelector(
                      selectedOrganizationId: _selectedOrganizationId,
                      onChanged: (value) =>
                          setState(() => _selectedOrganizationId = value),
                      repository: widget.organizationRepository,
                    ),
                  if (_errorMessage != null) ...[
                    AuthErrorBanner(message: _errorMessage!),
                    const SizedBox(height: AppSpacing.md),
                  ],
                  _AlertFilters(
                    statusFilter: _statusFilter,
                    severityFilter: _severityFilter,
                    onStatusChanged: (status) =>
                        setState(() => _statusFilter = status),
                    onSeverityChanged: (severity) =>
                        setState(() => _severityFilter = severity),
                  ),
                  const SizedBox(height: AppSpacing.md),
                  if (isLoading && visibleAlerts.isEmpty)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: AppSpacing.xl),
                      child: Center(child: CircularProgressIndicator()),
                    ),
                  if (!isLoading && filteredAlerts.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        vertical: AppSpacing.xl,
                      ),
                      child: EmptyState(
                        icon: Icons.campaign_outlined,
                        title: l10n.alNone,
                      ),
                    ),
                  for (final alert in filteredAlerts) ...[
                    _SafetyAlertCard(
                      alert: alert,
                      siteName: sitesById[alert.siteId]?.name ?? alert.siteId,
                      canManage: canManage,
                      isSaving: _isSaving,
                      onAcknowledge: () => _acknowledge(organizationId, alert),
                      onResolve: () => _resolve(organizationId, alert),
                    ),
                    const SizedBox(height: AppSpacing.sm),
                  ],
                ],
              ),
            );
          },
        );
      },
    );
  }
}

/// Each alert severity's color — low blue, medium amber, high orange,
/// critical red.
Color _severityColor(SafetyAlertSeverity severity) => switch (severity) {
  SafetyAlertSeverity.low => AppColors.meetings,
  SafetyAlertSeverity.medium => AppColors.warning,
  SafetyAlertSeverity.high => AppColors.hazards,
  SafetyAlertSeverity.critical => AppColors.stop,
};

IconData _severityIcon(SafetyAlertSeverity severity) => switch (severity) {
  SafetyAlertSeverity.low => Icons.info,
  SafetyAlertSeverity.medium => Icons.warning_amber,
  SafetyAlertSeverity.high => Icons.warning,
  SafetyAlertSeverity.critical => Icons.dangerous,
};

Color _statusColor(SafetyAlertStatus status) => switch (status) {
  SafetyAlertStatus.active => AppColors.stop,
  SafetyAlertStatus.acknowledged => AppColors.warning,
  SafetyAlertStatus.resolved => AppColors.success,
};

IconData _statusIcon(SafetyAlertStatus status) => switch (status) {
  SafetyAlertStatus.active => Icons.notifications_active,
  SafetyAlertStatus.acknowledged => Icons.visibility,
  SafetyAlertStatus.resolved => Icons.check_circle,
};

IconData _categoryIcon(SafetyAlertCategory category) => switch (category) {
  SafetyAlertCategory.safety => Icons.health_and_safety,
  SafetyAlertCategory.equipment => Icons.construction,
  SafetyAlertCategory.environment => Icons.eco,
  SafetyAlertCategory.weather => Icons.thunderstorm,
  SafetyAlertCategory.site => Icons.location_city,
  SafetyAlertCategory.other => Icons.campaign,
};

class _AlertFilters extends StatelessWidget {
  const _AlertFilters({
    required this.statusFilter,
    required this.severityFilter,
    required this.onStatusChanged,
    required this.onSeverityChanged,
  });

  final SafetyAlertStatus? statusFilter;
  final SafetyAlertSeverity? severityFilter;
  final void Function(SafetyAlertStatus?) onStatusChanged;
  final void Function(SafetyAlertSeverity?) onSeverityChanged;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ColorChoiceChips<SafetyAlertStatus?>(
          label: l10n.alStatus,
          selected: statusFilter,
          onSelected: onStatusChanged,
          choices: [
            ColorChoice(
              value: null,
              label: l10n.alAll,
              color: AppColors.textSecondary,
              icon: Icons.all_inclusive,
            ),
            for (final status in SafetyAlertStatus.values)
              ColorChoice(
                value: status,
                label: localizedAlertStatus(l10n, status),
                color: _statusColor(status),
                icon: _statusIcon(status),
              ),
          ],
        ),
        const SizedBox(height: AppSpacing.md),
        ColorChoiceChips<SafetyAlertSeverity?>(
          label: l10n.alSeverity,
          selected: severityFilter,
          onSelected: onSeverityChanged,
          choices: [
            ColorChoice(
              value: null,
              label: l10n.alAll,
              color: AppColors.textSecondary,
              icon: Icons.all_inclusive,
            ),
            for (final severity in SafetyAlertSeverity.values)
              ColorChoice(
                value: severity,
                label: localizedAlertSeverity(l10n, severity),
                color: _severityColor(severity),
                icon: _severityIcon(severity),
              ),
          ],
        ),
      ],
    );
  }
}

class _SafetyAlertCard extends StatelessWidget {
  const _SafetyAlertCard({
    required this.alert,
    required this.siteName,
    required this.canManage,
    required this.isSaving,
    required this.onAcknowledge,
    required this.onResolve,
  });

  final SafetyAlert alert;
  final String siteName;
  final bool canManage;
  final bool isSaving;
  final VoidCallback onAcknowledge;
  final VoidCallback onResolve;

  @override
  Widget build(BuildContext context) {
    final color = _severityColor(alert.severity);
    final l10n = context.l10n;
    final isCritical = alert.severity == SafetyAlertSeverity.critical;
    final needsActionNow =
        isCritical || alert.severity == SafetyAlertSeverity.high;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (isCritical && !alert.isResolved) ...[
          StopWarningBanner(
            text: localizedAlertSeverity(l10n, alert.severity).toUpperCase(),
            subtext: localizedAlertSeverityHint(l10n, alert.severity),
          ),
          const SizedBox(height: AppSpacing.sm),
        ],
        AccentCard(
          color: color,
          icon: _categoryIcon(alert.category),
          title: alert.title,
          dimmed: alert.isResolved,
          badges: [
            AccentBadge(
              label: localizedAlertSeverity(l10n, alert.severity),
              color: color,
            ),
            AccentBadge(
              label: localizedAlertStatus(l10n, alert.status),
              color: _statusColor(alert.status),
            ),
          ],
          body: alert.description,
          details: [
            AccentDetail(icon: Icons.place, text: siteName),
            AccentDetail(
              icon: _categoryIcon(alert.category),
              text: localizedAlertCategory(l10n, alert.category),
            ),
            AccentDetail(
              icon: Icons.schedule,
              text: l10n.alReported(_formatDate(l10n, alert.createdAt)),
            ),
            if (needsActionNow && !alert.isResolved)
              AccentDetail(
                icon: Icons.priority_high,
                text: localizedAlertSeverityHint(l10n, alert.severity),
              ),
          ],
          actions: [
            if (canManage && alert.isActive)
              AccentButton(
                label: l10n.alAcknowledge,
                icon: Icons.visibility,
                color: AppColors.warning,
                outlined: true,
                onPressed: isSaving ? null : onAcknowledge,
              ),
            if (canManage && !alert.isResolved)
              AccentButton(
                label: l10n.alResolve,
                icon: Icons.check_circle,
                color: AppColors.success,
                onPressed: isSaving ? null : onResolve,
              ),
          ],
        ),
      ],
    );
  }
}

String _formatDate(AppLocalizations l10n, DateTime? date) {
  if (date == null) return l10n.alRecently;
  final month = date.month.toString().padLeft(2, '0');
  final day = date.day.toString().padLeft(2, '0');
  return '${date.year}-$month-$day';
}

class _SafetyAlertFormResult {
  const _SafetyAlertFormResult({
    required this.site,
    required this.title,
    required this.description,
    required this.severity,
    required this.category,
  });

  final Site site;
  final String title;
  final String description;
  final SafetyAlertSeverity severity;
  final SafetyAlertCategory category;
}

/// A dialog for creating a safety alert: site, title, description, severity
/// and category. Only shown to an authorized reviewer (see
/// [_SafetyAlertsScreenState._openCreateDialog]) — the server re-checks the
/// same role regardless.
class _SafetyAlertFormDialog extends StatefulWidget {
  const _SafetyAlertFormDialog({
    required this.sites,
    this.projects = const <Project>[],
    this.initialSiteId,
  });

  final List<Site> sites;

  /// The projects [sites] belong to (for the project filter); empty in
  /// tests/unavailable, where no filter is shown.
  final List<Project> projects;

  /// Pre-selected site, or null to make the Foreman choose.
  final String? initialSiteId;

  @override
  State<_SafetyAlertFormDialog> createState() => _SafetyAlertFormDialogState();
}

class _SafetyAlertFormDialogState extends State<_SafetyAlertFormDialog> {
  final _titleController = TextEditingController();
  final _descriptionController = TextEditingController();
  late Site? _site = widget.sites.length == 1
      ? widget.sites.single
      : widget.sites.where((s) => s.id == widget.initialSiteId).firstOrNull;
  SafetyAlertSeverity _severity = SafetyAlertSeverity.medium;
  SafetyAlertCategory _category = SafetyAlertCategory.safety;

  /// Projects that actually have sites in [widget.sites], by name.
  List<Project> get _projectsWithSites {
    final ids = widget.sites.map((s) => s.projectId).toSet();
    return widget.projects.where((p) => ids.contains(p.id)).toList()
      ..sort((a, b) => a.name.compareTo(b.name));
  }

  /// The project filter: the pre-selected site's project, the only
  /// project when there is one, otherwise unset (all sites shown).
  late String? _filterProjectId =
      _site?.projectId ??
      (_projectsWithSites.length == 1 ? _projectsWithSites.single.id : null);

  List<Site> get _visibleSites {
    final projectId = _filterProjectId;
    return projectId == null
        ? widget.sites
        : widget.sites.where((s) => s.projectId == projectId).toList();
  }

  @override
  void dispose() {
    _titleController.dispose();
    _descriptionController.dispose();
    super.dispose();
  }

  void _submit() {
    final title = _titleController.text.trim();
    final description = _descriptionController.text.trim();
    final site = _site;
    if (title.isEmpty || description.isEmpty || site == null) return;
    Navigator.of(context).pop(
      _SafetyAlertFormResult(
        site: site,
        title: title,
        description: description,
        severity: _severity,
        category: _category,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final color = _severityColor(_severity);
    final l10n = context.l10n;
    return Scaffold(
      appBar: AppBar(title: MobileTitle(l10n.alFormTitle)),
      body: ListView(
        padding: const EdgeInsets.all(AppSpacing.md),
        children: [
          FeatureHeader(
            title: _titleController.text.trim().isEmpty
                ? l10n.alFormNew
                : _titleController.text.trim(),
            subtitle: _site == null
                ? l10n.alChooseSite
                : l10n.alEveryoneAt(_site!.name),
            icon: _categoryIcon(_category),
            color: color,
            chips: [
              FeatureChip(
                icon: _severityIcon(_severity),
                label: localizedAlertSeverity(l10n, _severity),
              ),
              FeatureChip(
                icon: _categoryIcon(_category),
                label: localizedAlertCategory(l10n, _category),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          FormSection(
            title: l10n.alWhere,
            icon: Icons.place,
            color: AppColors.projects,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_projectsWithSites.length > 1) ...[
                  // Project-first: choose the project, then its site —
                  // never mix sites from different projects.
                  ChoiceList<String>(
                    label: l10n.navProjects,
                    items: [
                      for (final project in _projectsWithSites)
                        ChoiceItem(value: project.id, title: project.name),
                    ],
                    selected: _filterProjectId,
                    onChanged: (value) => setState(() {
                      _filterProjectId = value;
                      if (_site != null && _site!.projectId != value) {
                        _site = null;
                      }
                    }),
                  ),
                  const SizedBox(height: AppSpacing.md),
                ],
                SiteSelectList(
                  sites: _visibleSites,
                  selectedSiteId: _site?.id,
                  onChanged: (id) => setState(() {
                    _site = id == null
                        ? null
                        : widget.sites.firstWhere((site) => site.id == id);
                  }),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          FormSection(
            title: l10n.alWhat,
            icon: Icons.edit_note,
            color: AppColors.meetings,
            child: Column(
              children: [
                TextField(
                  controller: _titleController,
                  decoration: InputDecoration(
                    labelText: l10n.alTitleField,
                    hintText: l10n.alTitleHint,
                  ),
                  autofocus: true,
                  onChanged: (_) => setState(() {}),
                ),
                const SizedBox(height: AppSpacing.sm),
                TextField(
                  controller: _descriptionController,
                  decoration: InputDecoration(
                    labelText: l10n.alDescription,
                    hintText: l10n.alDescriptionHint,
                  ),
                  minLines: 2,
                  maxLines: 4,
                  onChanged: (_) => setState(() {}),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          FormSection(
            title: l10n.alHowSerious,
            icon: Icons.priority_high,
            color: color,
            child: Column(
              children: [
                for (final severity in SafetyAlertSeverity.values)
                  _SeverityOption(
                    severity: severity,
                    selected: _severity == severity,
                    onTap: () => setState(() => _severity = severity),
                  ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          FormSection(
            title: l10n.alType,
            icon: Icons.category,
            color: AppColors.analytics,
            child: ChoiceList<SafetyAlertCategory>(
              selected: _category,
              onChanged: (category) {
                if (category != null) setState(() => _category = category);
              },
              items: [
                for (final category in SafetyAlertCategory.values)
                  ChoiceItem(
                    value: category,
                    title: localizedAlertCategory(l10n, category),
                    color: AppColors.analytics,
                    icon: _categoryIcon(category),
                  ),
              ],
              allowDeselect: false,
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: color,
              foregroundColor: AppColors.onColor(color),
            ),
            onPressed:
                _site == null ||
                    _titleController.text.trim().isEmpty ||
                    _descriptionController.text.trim().isEmpty
                ? null
                : _submit,
            icon: const Icon(Icons.campaign),
            label: Text(l10n.alSend),
          ),
          const SizedBox(height: AppSpacing.sm),
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(l10n.commonCancel),
          ),
        ],
      ),
    );
  }
}

/// One large, colored severity choice with a plain-language hint.
class _SeverityOption extends StatelessWidget {
  const _SeverityOption({
    required this.severity,
    required this.selected,
    required this.onTap,
  });

  final SafetyAlertSeverity severity;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = _severityColor(severity);
    final foreground = selected ? AppColors.onColor(color) : null;
    final l10n = context.l10n;
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
      child: Material(
        color: selected ? color : color.withValues(alpha: 0.08),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: color, width: selected ? 2 : 1),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.sm + 2),
            child: Row(
              children: [
                Icon(_severityIcon(severity), color: foreground ?? color),
                const SizedBox(width: AppSpacing.sm),
                // Label left, hint right — or the hint on its own line
                // when both don't fit.
                Expanded(
                  child: Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    spacing: AppSpacing.sm,
                    children: [
                      Text(
                        localizedAlertSeverity(l10n, severity),
                        style: AppTextStyles.bodyLarge.copyWith(
                          color: foreground,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        localizedAlertSeverityHint(l10n, severity),
                        style: AppTextStyles.bodyMedium.copyWith(
                          color: foreground,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
