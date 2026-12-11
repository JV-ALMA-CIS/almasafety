import '../../../l10n/l10n.dart';
import '../../../l10n/safety_labels.dart';
import 'package:flutter/material.dart';
import '../../corrective_actions/presentation/report_progress.dart';
import '../../corrective_actions/presentation/review_corrective_action_screen.dart';
import '../../../core/widgets/live_stream_builder.dart';
import 'package:provider/provider.dart';
import '../../../core/errors/app_exception.dart';
import '../../../core/services/firestore_service.dart';
import '../../../core/services/session_controller.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/widgets/organization_scope_selector.dart';
import '../../../core/widgets/status_badge.dart';
import '../../authentication/data/account_approval_service.dart';
import '../../authentication/data/people_directory.dart';
import '../../authentication/domain/app_role.dart';
import '../../authentication/presentation/auth_error_banner.dart';
import '../../corrective_actions/data/corrective_action_repository.dart';
import '../../corrective_actions/domain/corrective_action.dart';
import '../../organizations/data/organization_repository.dart';
import '../../organizations/data/site_repository.dart';
import '../../organizations/domain/site.dart';
import '../data/hazard_repository.dart';
import '../data/hazard_service.dart';
import '../domain/hazard.dart';
import '../domain/hazard_kind.dart';
import '../domain/hazard_status.dart';
import '../../../core/widgets/accent_card.dart';
import '../../../core/widgets/color_choice_chips.dart';
import '../../../core/widgets/feature_header.dart';
import 'hazard_style.dart';
import '../../corrective_actions/presentation/corrective_action_form_screen.dart';
import '../../authentication/domain/organization_user.dart';
import '../../../core/widgets/mobile_title.dart';

/// The Hazard Management screen for an authorized reviewer — `admin`/
/// `siteManager`/`foreman`, the same role set [AppRole.canReviewPendingAccounts]
/// already grants review authority to elsewhere in this app, matching
/// [CorrectiveActionsScreen]'s own authority check and the exact role set
/// `hazard_callable.ts`'s `requireOrganizationScopedReviewer` accepts for
/// `acknowledgeHazard`/`linkHazardCorrectiveAction`/`closeHazard`.
///
/// Distinct from [MyHazardsScreen] (a worker's own read-only "what have I
/// reported" list): this screen shows every hazard across the organization,
/// filterable by status, with the reviewer actions `MyHazardsScreen`
/// deliberately omits — acknowledge, create/link a corrective action, or
/// close directly. Every mutation goes through [HazardService], which calls
/// the existing callables; this screen never writes to Firestore directly.
///
/// An `admin` has no organization of their own, so this screen shows
/// [OrganizationScopeSelector] for that role instead of blocking it, exactly
/// like [CorrectiveActionsScreen].
class HazardsManagementScreen extends StatefulWidget {
  const HazardsManagementScreen({
    super.key,
    this.repository,
    this.service,
    this.siteRepository,
    this.organizationRepository,
    this.correctiveActionRepository,
    this.approvalService,
  });

  /// Injected in tests. Production builds pass nothing and the state
  /// constructs the real dependencies scoped to the signed-in user's
  /// organization.
  final HazardRepository? repository;
  final HazardService? service;
  final SiteRepository? siteRepository;
  final CorrectiveActionRepository? correctiveActionRepository;
  final AccountApprovalService? approvalService;

  /// Injected in tests. Backs [OrganizationScopeSelector] for a System
  /// Administrator, who has no organization of their own to scope
  /// [repository]/[siteRepository] to.
  final OrganizationRepository? organizationRepository;

  @override
  State<HazardsManagementScreen> createState() =>
      _HazardsManagementScreenState();
}

/// The status filter options shown to a reviewer — `All` plus each
/// [HazardStatus], in lifecycle order.
enum _HazardFilter {
  all,
  reported,
  acknowledged,
  correctiveActionCreated,
  closed;

  String label(AppLocalizations l10n) => switch (this) {
    _HazardFilter.all => l10n.hzFilterAll,
    _HazardFilter.reported => l10n.hazardStatusReported,
    _HazardFilter.acknowledged => l10n.hazardStatusAcknowledged,
    _HazardFilter.correctiveActionCreated => l10n.hzFilterCorrectiveAction,
    _HazardFilter.closed => l10n.hazardStatusClosed,
  };

  /// The status this filter selects, or null for "All".
  HazardStatus? get status => switch (this) {
    _HazardFilter.all => null,
    _HazardFilter.reported => HazardStatus.reported,
    _HazardFilter.acknowledged => HazardStatus.acknowledged,
    _HazardFilter.correctiveActionCreated =>
      HazardStatus.correctiveActionCreated,
    _HazardFilter.closed => HazardStatus.closed,
  };

  bool matches(Hazard hazard) => switch (this) {
    _HazardFilter.all => true,
    _HazardFilter.reported => hazard.status == HazardStatus.reported,
    _HazardFilter.acknowledged => hazard.status == HazardStatus.acknowledged,
    _HazardFilter.correctiveActionCreated =>
      hazard.status == HazardStatus.correctiveActionCreated,
    _HazardFilter.closed => hazard.status == HazardStatus.closed,
  };
}

class _HazardsManagementScreenState extends State<HazardsManagementScreen> {
  late final HazardService _service = widget.service ?? HazardService();

  HazardRepository? _repository;
  SiteRepository? _siteRepository;
  CorrectiveActionRepository? _correctiveActionRepository;

  String? _errorMessage;
  bool _isSaving = false;
  String? _selectedOrganizationId;

  /// Defaults to the operationally useful "needs attention" view — every
  /// hazard not yet closed — rather than dumping the full closed history on
  /// a reviewer the moment they open the screen. `All` remains one tap away.
  _HazardFilter _filter = _HazardFilter.reported;

  HazardRepository _repositoryFor(String organizationId) {
    final existing = _repository;
    if (existing != null && existing.organizationId == organizationId) {
      return existing;
    }
    final created =
        widget.repository ??
        HazardRepository(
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

  CorrectiveActionRepository _correctiveActionRepositoryFor(
    String organizationId,
  ) {
    final existing = _correctiveActionRepository;
    if (existing != null && existing.organizationId == organizationId) {
      return existing;
    }
    final created =
        widget.correctiveActionRepository ??
        CorrectiveActionRepository(
          firestoreService: FirestoreService(),
          organizationId: organizationId,
        );
    _correctiveActionRepository = created;
    return created;
  }

  Future<void> _acknowledge(String organizationId, Hazard hazard) => _run(
    () => _service.acknowledgeHazard(
      organizationId: organizationId,
      hazardId: hazard.id,
    ),
  );

  Future<void> _close(String organizationId, Hazard hazard) => _run(
    () => _service.closeHazard(
      organizationId: organizationId,
      hazardId: hazard.id,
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

  Future<void> _confirmClose(String organizationId, Hazard hazard) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(context.l10n.hzCloseConfirmTitle),
        content: Text(context.l10n.hzCloseConfirmBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(context.l10n.commonCancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(context.l10n.hzClose),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await _close(organizationId, hazard);
  }

  Future<void> _openCreateCorrectiveActionDialog(
    String organizationId,
    Hazard hazard,
  ) async {
    final approvalService = widget.approvalService ?? AccountApprovalService();
    List<String> assigneeUids;
    List<OrganizationUser> users;
    try {
      users = await approvalService.listUsers(organizationId: organizationId);
      assigneeUids =
          users
              .where(
                (u) =>
                    u.isAssignableForCorrectiveAction &&
                    u.uid != hazard.reportedByUid &&
                    u.siteIds.contains(hazard.siteId),
              )
              .map((u) => u.uid)
              .toList()
            ..sort();
    } on AppException catch (e) {
      if (!mounted) return;
      setState(() => _errorMessage = localizedError(context.l10n, e));
      return;
    }
    if (!mounted) return;

    final result = await Navigator.of(context, rootNavigator: true)
        .push<CorrectiveActionFormResult>(
          MaterialPageRoute(
            fullscreenDialog: true,
            builder: (_) => CorrectiveActionFormScreen(
              eyebrow: context.l10n.hzFromReported,
              candidateAssignees: assigneeUids,
              people: users,
            ),
          ),
        );
    if (result == null) return;

    await _run(
      () => _service.linkCorrectiveAction(
        organizationId: organizationId,
        hazardId: hazard.id,
        title: result.title,
        description: result.description,
        assignedTo: result.assignedTo,
        dueDate: result.dueDate,
        evidenceRequired: result.evidenceRequired,
        evidenceKinds: result.evidenceKinds,
        evidenceInstructions: result.evidenceInstructions,
      ),
    );
  }

  late final PeopleDirectory _people = PeopleDirectory(
    service: widget.approvalService,
  );

  Future<void> _openDetail(
    String organizationId,
    Hazard hazard,
    String siteName, {
    bool readOnly = false,
  }) async {
    final names = await _people.namesFor(organizationId);
    if (!mounted) return;
    await Navigator.of(context, rootNavigator: true).push(
      MaterialPageRoute<void>(
        builder: (_) => _HazardDetailScreen(
          organizationId: organizationId,
          hazard: hazard,
          siteName: siteName,
          names: names,
          service: _service,
          correctiveActionRepository: _correctiveActionRepositoryFor(
            organizationId,
          ),
          readOnly: readOnly,
          onAcknowledge: () => _acknowledge(organizationId, hazard),
          onClose: () => _confirmClose(organizationId, hazard),
          onCreateCorrectiveAction: () =>
              _openCreateCorrectiveActionDialog(organizationId, hazard),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final sessionController = context.watch<SessionController>();
    final profile = sessionController.profile;
    final isPlatformAdministrator = profile?.isPlatformAdministrator ?? false;
    final membershipRole = sessionController.activeMembership?.role;
    // PHASE 2: a Safety Officer sees every hazard read-only — the list and
    // details, never Acknowledge / Create Corrective Action / Close.
    final readOnly = sessionController.isSafetyOversightReadOnly;
    final canManage =
        isPlatformAdministrator ||
        (membershipRole?.canReviewPendingAccounts ?? false) ||
        readOnly;
    final organizationId = isPlatformAdministrator
        ? _selectedOrganizationId
        : sessionController.activeOrganizationId;
    // A Foreman's `firestore.rules` read grant on `sites` is scoped to their
    // own `siteIds` only — an unconstrained `watchAll()` listing is refused
    // outright for them (unlike Admin/Site Manager, who see every site) —
    // see SiteRepository.watchByIds's own doc comment.
    final foremanSiteIds = membershipRole == AppRole.foreman
        ? sessionController.activeMembership?.siteIds
        : null;

    if (!canManage) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Text(
            l10n.hzMgmtUnavailable,
            style: AppTextStyles.bodyMedium,
            textAlign: TextAlign.center,
          ),
        ),
      );
    }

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
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Text(
            l10n.hzMgmtUnavailable,
            style: AppTextStyles.bodyMedium,
            textAlign: TextAlign.center,
          ),
        ),
      );
    }

    return LiveStreamBuilder<List<Hazard>>(
      streamKey: (_repositoryFor(organizationId), foremanSiteIds?.join(',')),
      stream: () => _repositoryFor(
        organizationId,
      ).watchForOrganization(siteIds: foremanSiteIds),
      builder: (context, hazardSnapshot) {
        final allHazards = hazardSnapshot.data ?? const <Hazard>[];
        final isLoading =
            hazardSnapshot.connectionState == ConnectionState.waiting;
        final hasError = hazardSnapshot.hasError;
        final hazards = allHazards.where(_filter.matches).toList();

        final siteStream = foremanSiteIds != null
            ? _siteRepositoryFor(organizationId).watchByIds(foremanSiteIds)
            : _siteRepositoryFor(organizationId).watchAll();

        return LiveStreamBuilder<List<Site>>(
          streamKey: (organizationId, foremanSiteIds?.join(',')),
          stream: () => siteStream,
          builder: (context, siteSnapshot) {
            final sitesById = {
              for (final site in siteSnapshot.data ?? const <Site>[])
                site.id: site,
            };

            return ListView(
              padding: const EdgeInsets.all(AppSpacing.md),
              physics: const AlwaysScrollableScrollPhysics(),
              children: [
                FeatureHeader(
                  title: l10n.hzMgmtTitle,
                  subtitle: l10n.hzMgmtSubtitle(allHazards.length),
                  icon: Icons.warning_amber,
                  color: AppColors.hazards,
                  chips: [
                    for (final status in HazardStatus.values)
                      FeatureChip(
                        icon: status.icon,
                        label: l10n.hzStatusChip(
                          allHazards.where((h) => h.status == status).length,
                          localizedHazardStatus(l10n, status).toLowerCase(),
                        ),
                      ),
                    FeatureChip(
                      icon: HazardKind.nearMiss.icon,
                      label: l10n.hzNearMissChip(
                        allHazards
                            .where((h) => h.kind == HazardKind.nearMiss)
                            .length,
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
                ColorChoiceChips<_HazardFilter>(
                  selected: _filter,
                  onSelected: (filter) => setState(() => _filter = filter),
                  choices: [
                    for (final filter in _HazardFilter.values)
                      ColorChoice(
                        value: filter,
                        label: filter.label(l10n),
                        color: filter.status?.color ?? AppColors.textSecondary,
                        icon: filter.status?.icon ?? Icons.all_inclusive,
                      ),
                  ],
                ),
                const SizedBox(height: AppSpacing.md),
                if (isLoading && allHazards.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: AppSpacing.xl),
                    child: Center(child: CircularProgressIndicator()),
                  ),
                if (hasError)
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      vertical: AppSpacing.xl,
                    ),
                    child: Text(
                      l10n.hzLoadFailed,
                      style: AppTextStyles.bodyMedium,
                      textAlign: TextAlign.center,
                    ),
                  ),
                if (!isLoading && !hasError && allHazards.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      vertical: AppSpacing.xl,
                    ),
                    child: Text(
                      l10n.hzNoneYet,
                      style: AppTextStyles.bodyMedium,
                      textAlign: TextAlign.center,
                    ),
                  ),
                if (!isLoading &&
                    !hasError &&
                    allHazards.isNotEmpty &&
                    hazards.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      vertical: AppSpacing.xl,
                    ),
                    child: Text(
                      l10n.hzNoMatch,
                      style: AppTextStyles.bodyMedium,
                      textAlign: TextAlign.center,
                    ),
                  ),
                if (hazards.isNotEmpty)
                  LiveStreamBuilder<List<CorrectiveAction>>(
                    streamKey: (organizationId, foremanSiteIds?.join(',')),
                    stream: () => _correctiveActionRepositoryFor(
                      organizationId,
                    ).watchForOrganization(siteIds: foremanSiteIds),
                    builder: (context, actionSnapshot) {
                      final actionsById = {
                        for (final action
                            in actionSnapshot.data ??
                                const <CorrectiveAction>[])
                          action.id: action,
                      };
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (final hazard in hazards) ...[
                            _HazardManagementRow(
                              hazard: hazard,
                              siteName:
                                  sitesById[hazard.siteId]?.name ??
                                  l10n.commonUnknownSite,
                              action: actionsById[hazard.correctiveActionId],
                              isSaving: _isSaving,
                              readOnly: readOnly,
                              onTap: () => _openDetail(
                                organizationId,
                                hazard,
                                sitesById[hazard.siteId]?.name ??
                                    l10n.commonUnknownSite,
                                readOnly: readOnly,
                              ),
                              onAcknowledge: () =>
                                  _acknowledge(organizationId, hazard),
                              onClose: () =>
                                  _confirmClose(organizationId, hazard),
                              onCreateCorrectiveAction: () =>
                                  _openCreateCorrectiveActionDialog(
                                    organizationId,
                                    hazard,
                                  ),
                            ),
                            const SizedBox(height: AppSpacing.sm),
                          ],
                        ],
                      );
                    },
                  ),
              ],
            );
          },
        );
      },
    );
  }
}

class _HazardManagementRow extends StatelessWidget {
  const _HazardManagementRow({
    required this.hazard,
    required this.siteName,
    this.action,
    required this.isSaving,
    required this.onTap,
    required this.onAcknowledge,
    required this.onClose,
    required this.onCreateCorrectiveAction,
    this.readOnly = false,
  });

  final Hazard hazard;
  final String siteName;

  /// PHASE 2 read-only oversight: no row actions at all.
  final bool readOnly;

  /// Its linked corrective action, when it has one — decides the tag.
  final CorrectiveAction? action;
  final bool isSaving;
  final VoidCallback onTap;
  final VoidCallback onAcknowledge;
  final VoidCallback onClose;
  final VoidCallback onCreateCorrectiveAction;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final category = hazard.category;
    final progress = ReportProgress.forHazard(hazard, action);
    final reported = !readOnly && hazard.status == HazardStatus.reported;
    final acknowledged =
        !readOnly && hazard.status == HazardStatus.acknowledged;
    return AccentCard(
      color: category.color,
      icon: category.icon,
      title: localizedHazardCategory(l10n, category),
      onTap: onTap,
      dimmed: hazard.status == HazardStatus.closed,
      trailing: Text(category.emoji, style: const TextStyle(fontSize: 26)),
      badges: [
        if (hazard.kind == HazardKind.nearMiss)
          AccentBadge(
            label: localizedHazardKind(l10n, hazard.kind),
            color: hazard.kind.color,
          ),
        AccentBadge(
          label: localizedReportProgress(l10n, progress),
          color: progress.color,
        ),
      ],
      body: hazard.description,
      details: [
        AccentDetail(
          icon: Icons.place,
          text:
              l10n.hzSiteLine(siteName) +
              (hazard.location != null ? ' · ${hazard.location}' : ''),
        ),
        AccentDetail(
          icon: Icons.schedule,
          text: l10n.hzReportedOn(_formatDate(l10n, hazard.createdAt)),
        ),
        if (hazard.inspectionName != null)
          AccentDetail(
            icon: Icons.fact_check_outlined,
            text: l10n.hzFoundIn(hazard.inspectionName!),
          ),
        if (hazard.safetyPlanContext case final plan?)
          AccentDetail(
            icon: Icons.menu_book,
            text: l10n.hzPlanContext(
              '${plan.versionNumber ?? '?'}',
              '${plan.activityName} · ${plan.ahaTitle} · '
                  '${plan.hazardDescription}',
            ),
          ),
        if (hazard.photoUrl != null)
          AccentDetail(
            icon: Icons.photo_camera,
            text: l10n.commonPhotoAttached,
          ),
      ],
      actions: [
        if (reported)
          AccentButton(
            label: l10n.hzAcknowledge,
            icon: Icons.visibility,
            color: AppColors.meetings,
            onPressed: isSaving ? null : onAcknowledge,
          ),
        if (reported || acknowledged)
          AccentButton(
            label: l10n.hzCreateCa,
            icon: Icons.build_circle,
            color: AppColors.correctiveActions,
            outlined: reported,
            onPressed: isSaving ? null : onCreateCorrectiveAction,
          ),
        if (reported || acknowledged)
          AccentButton(
            label: l10n.hzClose,
            icon: Icons.check_circle,
            color: AppColors.success,
            outlined: true,
            onPressed: isSaving ? null : onClose,
          ),
      ],
    );
  }
}

Color _hazardStatusColor(HazardStatus status) => status.color;

String _formatDate(AppLocalizations l10n, DateTime? date) {
  if (date == null) return l10n.commonUnknown;
  final month = date.month.toString().padLeft(2, '0');
  final day = date.day.toString().padLeft(2, '0');
  return '${date.year}-$month-$day';
}

/// The full-detail view for one hazard, reached by tapping a row in
/// [HazardsManagementScreen]. Shows every field the current [Hazard] model
/// actually has, the linked corrective action (if any, resolved through the
/// existing [CorrectiveActionRepository] rather than a new data model), and
/// the same reviewer actions as the list row — a closed hazard shows none,
/// since there is intentionally no reopen path.
class _HazardDetailScreen extends StatelessWidget {
  const _HazardDetailScreen({
    required this.organizationId,
    required this.hazard,
    required this.siteName,
    required this.names,
    required this.service,
    required this.correctiveActionRepository,
    required this.onAcknowledge,
    required this.onClose,
    required this.onCreateCorrectiveAction,
    this.readOnly = false,
  });

  final String organizationId;
  final Hazard hazard;
  final String siteName;

  /// PHASE 2 read-only oversight: every detail and the linked corrective
  /// action (opened read-only), with no reviewer actions.
  final bool readOnly;

  /// uid → name, so people show by name — see [PeopleDirectory].
  final Map<String, String> names;
  final HazardService service;
  final CorrectiveActionRepository correctiveActionRepository;
  final VoidCallback onAcknowledge;
  final VoidCallback onClose;
  final VoidCallback onCreateCorrectiveAction;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    String when(DateTime? date) => _formatDateTime(l10n, date);
    return Scaffold(
      appBar: AppBar(title: MobileTitle(l10n.hzDetailsTitle)),
      body: ListView(
        padding: const EdgeInsets.all(AppSpacing.md),
        children: [
          FeatureHeader(
            eyebrow: localizedHazardKind(l10n, hazard.kind),
            title: localizedHazardCategory(l10n, hazard.category),
            icon: hazard.category.icon,
            color: hazard.category.color,
            trailing: StatusBadge(
              label: localizedHazardStatus(l10n, hazard.status),
              color: _hazardStatusColor(hazard.status),
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          Card(
            margin: EdgeInsets.zero,
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.md),
              child: Text(hazard.description, style: AppTextStyles.bodyLarge),
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          if (hazard.photoUrl != null) ...[
            ClipRRect(
              borderRadius: BorderRadius.circular(AppSpacing.sm),
              child: Image.network(
                hazard.photoUrl!,
                fit: BoxFit.cover,
                errorBuilder: (context, error, stackTrace) => Padding(
                  padding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
                  child: Text(
                    l10n.hzPhotoLoadFailed,
                    style: AppTextStyles.bodyMedium,
                  ),
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.md),
          ],
          FeatureSectionTitle(
            title: l10n.commonDetails,
            icon: Icons.list_alt,
            color: AppColors.hazards,
          ),
          const SizedBox(height: AppSpacing.sm),
          _DetailRow(
            label: l10n.commonType,
            value: localizedHazardKind(l10n, hazard.kind),
          ),
          _DetailRow(label: l10n.commonSite, value: siteName),
          if (hazard.safetyPlanContext case final plan?)
            _DetailRow(
              label: l10n.hzSafetyPlan,
              value: l10n.hzPlanVersion(
                '${plan.versionNumber ?? l10n.commonUnknown}',
                '${plan.activityName} · ${plan.ahaTitle} · '
                    '${plan.hazardDescription}',
              ),
            ),
          if (hazard.location != null)
            _DetailRow(label: l10n.commonLocation, value: hazard.location!),
          _DetailRow(
            label: l10n.hzReportedBy,
            value: nameOf(hazard.reportedByUid, names),
          ),
          _DetailRow(label: l10n.hzReportedAt, value: when(hazard.createdAt)),
          if (hazard.acknowledgedBy != null)
            _DetailRow(
              label: l10n.hzAcknowledgedBy,
              value: nameOf(hazard.acknowledgedBy, names),
            ),
          if (hazard.acknowledgedAt != null)
            _DetailRow(
              label: l10n.hzAcknowledgedAt,
              value: when(hazard.acknowledgedAt),
            ),
          if (hazard.closedBy != null)
            _DetailRow(
              label: l10n.hzClosedBy,
              value: nameOf(hazard.closedBy, names),
            ),
          if (hazard.closedAt != null)
            _DetailRow(label: l10n.hzClosedAt, value: when(hazard.closedAt)),
          const SizedBox(height: AppSpacing.md),
          if (hazard.correctiveActionId != null) ...[
            FeatureSectionTitle(
              title: l10n.hzLinkedCa,
              icon: Icons.build_circle,
              color: AppColors.correctiveActions,
            ),
            const SizedBox(height: AppSpacing.sm),
            LiveStreamBuilder<CorrectiveAction?>(
              streamKey: (
                correctiveActionRepository,
                hazard.correctiveActionId,
              ),
              stream: () => correctiveActionRepository
                  .getById(hazard.correctiveActionId!)
                  .asStream(),
              builder: (context, snapshot) {
                final action = snapshot.data;
                if (action == null) {
                  return Text(
                    l10n.hzLoadingCa,
                    style: AppTextStyles.bodyMedium,
                  );
                }
                final assignedToName = nameOf(
                  action.assignedTo,
                  names,
                  stored: action.assignedToName,
                );
                return Card(
                  margin: EdgeInsets.zero,
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    // Opens the action: the assignee submits evidence there,
                    // a reviewer approves or sends it back.
                    onTap: () =>
                        Navigator.of(context, rootNavigator: true).push(
                          MaterialPageRoute<void>(
                            builder: (_) => ReviewCorrectiveActionScreen(
                              organizationId: organizationId,
                              action: action,
                              assignedToName: assignedToName,
                              siteName: siteName,
                              currentUid: context
                                  .read<SessionController>()
                                  .profile
                                  ?.uid,
                              canReview: !readOnly,
                              canSubmit: context
                                  .read<SessionController>()
                                  .canSubmitCorrectiveActionWork(
                                    organizationId,
                                  ),
                            ),
                          ),
                        ),
                    child: Padding(
                      padding: const EdgeInsets.all(AppSpacing.md),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(action.title, style: AppTextStyles.titleLarge),
                          const SizedBox(height: AppSpacing.xs),
                          Text(
                            action.description,
                            style: AppTextStyles.bodyMedium,
                          ),
                          const SizedBox(height: AppSpacing.xs),
                          Text(
                            l10n.hzCaStatusLine(
                              localizedCorrectiveActionStatus(
                                l10n,
                                action.status,
                              ),
                              assignedToName,
                            ),
                            style: AppTextStyles.bodyMedium,
                          ),
                          const SizedBox(height: AppSpacing.xs),
                          Text(
                            action.assignedTo ==
                                    context
                                        .read<SessionController>()
                                        .profile
                                        ?.uid
                                ? l10n.hzTapSubmitEvidence
                                : readOnly
                                ? l10n.hzTapView
                                : l10n.hzTapViewReview,
                            style: AppTextStyles.label.copyWith(
                              color: AppColors.correctiveActions,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
            const SizedBox(height: AppSpacing.md),
          ],
          if (!readOnly &&
              (hazard.status == HazardStatus.reported ||
                  hazard.status == HazardStatus.acknowledged)) ...[
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.sm,
              children: [
                if (hazard.status == HazardStatus.reported)
                  ConstrainedBox(
                    constraints: const BoxConstraints(
                      minHeight: AppSpacing.minTouchTarget,
                    ),
                    child: ElevatedButton(
                      onPressed: onAcknowledge,
                      child: Text(l10n.hzAcknowledge),
                    ),
                  ),
                ConstrainedBox(
                  constraints: const BoxConstraints(
                    minHeight: AppSpacing.minTouchTarget,
                  ),
                  child: OutlinedButton(
                    onPressed: onCreateCorrectiveAction,
                    child: Text(l10n.hzCreateCa),
                  ),
                ),
                ConstrainedBox(
                  constraints: const BoxConstraints(
                    minHeight: AppSpacing.minTouchTarget,
                  ),
                  child: OutlinedButton(
                    onPressed: onClose,
                    child: Text(l10n.hzClose),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _DetailRow extends StatelessWidget {
  const _DetailRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.xs),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(width: 120, child: Text(label, style: AppTextStyles.label)),
          Expanded(child: Text(value, style: AppTextStyles.bodyMedium)),
        ],
      ),
    );
  }
}

String _formatDateTime(AppLocalizations l10n, DateTime? date) {
  if (date == null) return l10n.commonUnknown;
  final month = date.month.toString().padLeft(2, '0');
  final day = date.day.toString().padLeft(2, '0');
  final hour = date.hour.toString().padLeft(2, '0');
  final minute = date.minute.toString().padLeft(2, '0');
  return '${date.year}-$month-$day $hour:$minute';
}
