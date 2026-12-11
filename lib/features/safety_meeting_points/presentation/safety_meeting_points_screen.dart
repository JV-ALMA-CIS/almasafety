import '../../../l10n/safety_labels.dart';
import '../../../l10n/l10n.dart';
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
import '../../activities/data/activity_repository.dart';
import '../../activities/domain/activity.dart';
import '../../authentication/presentation/auth_error_banner.dart';
import '../../organizations/data/organization_repository.dart';
import '../../organizations/data/project_repository.dart';
import '../../organizations/domain/organization.dart';
import '../../organizations/domain/organization_record_status.dart';
import '../../organizations/domain/project.dart';
import '../data/safety_meeting_point_admin_service.dart';
import '../data/safety_meeting_point_repository.dart';
import '../domain/safety_meeting_point.dart';
import '../../../core/widgets/accent_card.dart';
import '../../../core/widgets/feature_header.dart';
import '../../../core/widgets/status_badge.dart';
import '../../pre_start_checks/presentation/pre_start_visuals.dart';
import '../../../core/widgets/color_choice_chips.dart';
import '../../../core/widgets/mobile_title.dart';
import '../../../core/widgets/async_error_view.dart';

/// The Safety Meeting Point library: lists an organization's meeting points
/// and lets an authorized manager create, edit, activate or deactivate one.
///
/// `canManage` gate — [AppRole.admin] (any organization) OR
/// [AppRole.siteManager] of the matching organization, the SAME shape as
/// [ProjectsScreen]/[SitesScreen] — see
/// `requireOrganizationScopedManager` in `safety_meeting_point_callable.ts`.
/// This is field-level, per-organization content a Site Manager prepares
/// for the Foremen they approve and manage at their own sites
/// (PROJECT_CONTEXT.md §12/§16) — deliberately NOT the same admin-only
/// shape as [SafetyLearningLibraryScreen]'s company-wide library, which an
/// office-based Admin who has never visited the site has no way to author.
/// There is no delete, matching every other record type here — an inactive
/// meeting point is retained so historical references keep referring to
/// something real.
///
/// Resolves its organization from the signed-in user's own active
/// organization when not supplied explicitly — see [organizationId].
class SafetyMeetingPointsScreen extends StatefulWidget {
  const SafetyMeetingPointsScreen({
    super.key,
    this.organizationId,
    this.repository,
    this.adminService,
    this.activityRepository,
    this.projectRepository,
    this.organizationRepository,
  });

  /// The organization whose meeting points to show. When null, falls back to
  /// the signed-in user's own `organizationId`.
  final String? organizationId;

  /// Injected in tests. Production builds pass nothing and the state
  /// constructs the real dependencies scoped to the resolved organization.
  final SafetyMeetingPointRepository? repository;
  final SafetyMeetingPointAdminService? adminService;

  /// Injected in tests. Backs the silent sole-organization resolution used
  /// when an Admin reaches this screen with no [organizationId] supplied —
  /// see [_SafetyMeetingPointsScreenState.build]'s own comment.
  final OrganizationRepository? organizationRepository;

  /// Injected in tests. Backs the "Applicable activities" picker in the
  /// create/edit dialog and the card's id-to-name resolution — see
  /// [_activityRepositoryFor].
  final ActivityRepository? activityRepository;

  /// Injected in tests. Groups the "Applicable activities" picker by
  /// project, so a Site Manager running several projects at once can tell
  /// apart two activities that happen to share a name (e.g. "Excavation" at
  /// both Rosslyn Ridge and Italian Ambassador's Residence) instead of
  /// picking blind from one flat organization-wide list — see
  /// [_activityRepositoryFor].
  final ProjectRepository? projectRepository;

  @override
  State<SafetyMeetingPointsScreen> createState() =>
      _SafetyMeetingPointsScreenState();
}

class _SafetyMeetingPointsScreenState extends State<SafetyMeetingPointsScreen> {
  late final SafetyMeetingPointAdminService _adminService =
      widget.adminService ?? SafetyMeetingPointAdminService();
  late final OrganizationRepository _organizationRepository =
      widget.organizationRepository ??
      OrganizationRepository(firestoreService: FirestoreService());
  late final Future<List<Organization>> _organizationsFuture =
      _organizationRepository.getAll();

  SafetyMeetingPointRepository? _repository;
  ActivityRepository? _activityRepository;
  ProjectRepository? _projectRepository;
  String? _errorMessage;
  bool _isSaving = false;

  /// Builds (once per organization) the repository this screen streams from.
  SafetyMeetingPointRepository _repositoryFor(String organizationId) {
    final existing = _repository;
    if (existing != null && existing.organizationId == organizationId) {
      return existing;
    }
    final created =
        widget.repository ??
        SafetyMeetingPointRepository(
          firestoreService: FirestoreService(),
          organizationId: organizationId,
        );
    _repository = created;
    return created;
  }

  /// Builds (once per organization) the repository backing the "Applicable
  /// activities" picker below and the card's id-to-name resolution — the
  /// same organization-scoped `ActivityRepository.watchAll()` used
  /// elsewhere (e.g. `AdminDailySafetyMeetingsScreen`), not a second
  /// activity-listing path.
  ActivityRepository _activityRepositoryFor(String organizationId) {
    final existing = _activityRepository;
    if (existing != null && existing.organizationId == organizationId) {
      return existing;
    }
    final created =
        widget.activityRepository ??
        ActivityRepository(
          firestoreService: FirestoreService(),
          organizationId: organizationId,
        );
    _activityRepository = created;
    return created;
  }

  /// Builds (once) the repository backing the "Applicable activities"
  /// picker's project grouping — see [projectRepository]'s doc comment.
  /// Unlike the other `_xFor` builders here, [ProjectRepository] carries no
  /// `organizationId` getter to compare against, so this only ever builds
  /// once per screen instance — matching the fact that this screen's own
  /// `organizationId` never changes after the first build.
  ProjectRepository _projectRepositoryFor(String organizationId) {
    return _projectRepository ??=
        widget.projectRepository ??
        ProjectRepository(
          firestoreService: FirestoreService(),
          organizationId: organizationId,
        );
  }

  Future<void> _openCreateDialog(
    String organizationId,
    List<Activity> activities,
    List<Project> projects,
  ) async {
    final result = await Navigator.of(context, rootNavigator: true)
        .push<_SafetyMeetingPointFormResult>(
          MaterialPageRoute(
            fullscreenDialog: true,
            builder: (_) => _SafetyMeetingPointFormDialog(
              activities: activities,
              projects: projects,
            ),
          ),
        );
    if (result == null || !mounted) return;
    await _save(
      () => _adminService.createSafetyMeetingPoint(
        organizationId: organizationId,
        title: result.title,
        category: result.category,
        description: result.description,
        applicableActivities: result.applicableActivities,
        applicableRisks: result.applicableRisks,
        status: result.status,
      ),
    );
  }

  Future<void> _openEditDialog(
    String organizationId,
    SafetyMeetingPoint point,
    List<Activity> activities,
    List<Project> projects,
  ) async {
    final result = await Navigator.of(context, rootNavigator: true)
        .push<_SafetyMeetingPointFormResult>(
          MaterialPageRoute(
            fullscreenDialog: true,
            builder: (_) => _SafetyMeetingPointFormDialog(
              existing: point,
              activities: activities,
              projects: projects,
            ),
          ),
        );
    if (result == null || !mounted) return;
    await _save(
      () => _adminService.updateSafetyMeetingPoint(
        organizationId,
        point.id,
        title: result.title,
        category: result.category,
        description: result.description,
        applicableActivities: result.applicableActivities,
        applicableRisks: result.applicableRisks,
        status: result.status,
      ),
    );
  }

  Future<void> _toggleStatus(
    String organizationId,
    SafetyMeetingPoint point,
  ) => _save(
    () => point.isActive
        ? _adminService.deactivateSafetyMeetingPoint(organizationId, point.id)
        : _adminService.activateSafetyMeetingPoint(organizationId, point.id),
  );

  Future<void> _save(Future<void> Function() action) async {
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

  @override
  Widget build(BuildContext context) {
    final sessionController = context.watch<SessionController>();
    final profile = sessionController.profile;
    final organizationId =
        widget.organizationId ?? sessionController.activeOrganizationId;
    final isPlatformAdministrator = profile?.isPlatformAdministrator ?? false;
    // Admin (any organization) or a Site Manager of THIS organization —
    // field-level content a Site Manager prepares for their own Foremen,
    // see this class's own doc comment for why this is not the same
    // admin-only shape as the Safety Learning library. Checked against
    // membershipFor(organizationId) SPECIFICALLY, not activeMembership: a
    // Site Manager reaches this screen by navigating to one particular
    // organization's card (independent of which organization happens to
    // be "active" in the switcher), so a Site Manager of several
    // organizations must not be refused just because the one they tapped
    // into isn't the currently-active one.
    final canManage =
        isPlatformAdministrator ||
        (organizationId != null &&
            sessionController
                    .membershipFor(organizationId)
                    ?.role
                    .canManageOrgContent ==
                true);

    if (!canManage) {
      return Center(
        child: Padding(
          padding: EdgeInsets.all(AppSpacing.lg),
          child: Text(
            context.l10n.ptNoPermission,
            style: AppTextStyles.bodyMedium,
            textAlign: TextAlign.center,
          ),
        ),
      );
    }

    // An Admin reached here directly from the sidebar (no organizationId
    // and no membership, org-less by construction) — JV Safety is
    // single-company, so the sole organization is resolved silently here
    // the same way AdminDashboardScreen/DailySafetyMeetingsRouterScreen do,
    // instead of showing "no permission" for a role that plainly has it.
    // Uses OrganizationRepository.getAll (a one-time fetch), not watchAll
    // (a live stream) — the stream's `.snapshots()` listener can emit an
    // empty LOCAL CACHE result before the server's real (non-empty) answer
    // arrives on a cold client, which this screen would have misread as
    // "JV ALMA CIS has not been set up yet" for a brief, confusing flash.
    if (organizationId == null) {
      return FutureBuilder<List<Organization>>(
        future: _organizationsFuture,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return AsyncErrorView(error: snapshot.error);
          }
          final organizations = snapshot.data;
          if (organizations == null) {
            return const Center(child: CircularProgressIndicator());
          }
          if (organizations.length != 1) {
            return Center(
              child: Padding(
                padding: EdgeInsets.all(AppSpacing.lg),
                child: Text(
                  context.l10n.ptOrgNotSetUp,
                  style: AppTextStyles.bodyMedium,
                  textAlign: TextAlign.center,
                ),
              ),
            );
          }
          return _buildBody(organizations.single.id);
        },
      );
    }

    return _buildBody(organizationId);
  }

  Widget _buildBody(String organizationId) {
    return LiveStreamBuilder<List<Activity>>(
      streamKey: _activityRepositoryFor(organizationId),
      stream: () => _activityRepositoryFor(organizationId).watchAll(),
      builder: (context, activitySnapshot) {
        final activities = activitySnapshot.data ?? const <Activity>[];

        return LiveStreamBuilder<List<Project>>(
          streamKey: _projectRepositoryFor(organizationId),
          stream: () => _projectRepositoryFor(organizationId).watchAll(),
          builder: (context, projectSnapshot) {
            final projects = projectSnapshot.data ?? const <Project>[];

            return LiveStreamBuilder<List<SafetyMeetingPoint>>(
              streamKey: _repositoryFor(organizationId),
              stream: () => _repositoryFor(organizationId).watchAll(),
              builder: (context, snapshot) {
                final items = snapshot.data ?? const <SafetyMeetingPoint>[];
                final isLoading =
                    snapshot.connectionState == ConnectionState.waiting;
                final streamError = snapshot.hasError
                    ? context.l10n.ptLoadFailed
                    : null;

                return ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.all(AppSpacing.md),
                  children: [
                    FeatureHeader(
                      title: context.l10n.navSafetyMeetingPoints,
                      subtitle: context.l10n.ptSubtitle,
                      icon: Icons.checklist,
                      color: AppColors.meetings,
                      footer: Tooltip(
                        message: context.l10n.ptAddTooltip,
                        child: ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: Colors.white,
                            foregroundColor: AppColors.meetings,
                            minimumSize: const Size(
                              0,
                              AppSpacing.minTouchTarget,
                            ),
                          ),
                          onPressed: _isSaving
                              ? null
                              : () => _openCreateDialog(
                                  organizationId,
                                  activities,
                                  projects,
                                ),
                          icon: const Icon(Icons.add),
                          label: Text(context.l10n.ptNew),
                        ),
                      ),
                    ),

                    if ((_errorMessage ?? streamError) != null) ...[
                      const SizedBox(height: AppSpacing.md),
                      AuthErrorBanner(message: _errorMessage ?? streamError!),
                    ],
                    const SizedBox(height: AppSpacing.md),
                    if (isLoading && items.isEmpty)
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: AppSpacing.xl),
                        child: Center(child: CircularProgressIndicator()),
                      ),
                    if (!isLoading && items.isEmpty && streamError == null)
                      Padding(
                        padding: EdgeInsets.symmetric(vertical: AppSpacing.xl),
                        child: Text(
                          context.l10n.ptNone,
                          style: AppTextStyles.bodyMedium,
                          textAlign: TextAlign.center,
                        ),
                      ),
                    for (final item in items) ...[
                      _SafetyMeetingPointCard(
                        point: item,
                        isBusy: _isSaving,
                        activities: activities,
                        onEdit: () => _openEditDialog(
                          organizationId,
                          item,
                          activities,
                          projects,
                        ),
                        onToggleStatus: () =>
                            _toggleStatus(organizationId, item),
                      ),
                      const SizedBox(height: AppSpacing.md),
                    ],
                  ],
                );
              },
            );
          },
        );
      },
    );
  }
}

class _SafetyMeetingPointCard extends StatelessWidget {
  const _SafetyMeetingPointCard({
    required this.point,
    required this.isBusy,
    required this.activities,
    required this.onEdit,
    required this.onToggleStatus,
  });

  final SafetyMeetingPoint point;
  final bool isBusy;

  /// The organization's activities, used to resolve
  /// [SafetyMeetingPoint.applicableActivities] (a list of real activity
  /// document ids — see [_SafetyMeetingPointFormDialog]'s doc comment) to
  /// human-readable names for display, rather than showing raw ids.
  final List<Activity> activities;
  final VoidCallback onEdit;
  final VoidCallback onToggleStatus;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(
          color: (AppColors.forLabel(point.category)).withValues(alpha: 0.5),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                AccentIconBadge(
                  color: AppColors.forLabel(point.category),
                  emoji: hazardEmojiFor('${point.title} ${point.category}'),
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Text(point.title, style: AppTextStyles.titleLarge),
                ),
                _StatusChip(status: point.status),
              ],
            ),
            const SizedBox(height: AppSpacing.xs),
            _DetailRow(icon: Icons.category_outlined, value: point.category),
            if (point.description != null)
              _DetailRow(
                icon: Icons.description_outlined,
                value: point.description!,
              ),
            if (point.applicableActivities.isNotEmpty)
              _DetailRow(
                icon: Icons.engineering_outlined,
                value: context.l10n.ptActivities(
                  point.applicableActivities
                      .map((id) {
                        final match = activities.where((a) => a.id == id);
                        return match.isEmpty ? id : match.first.name;
                      })
                      .join(', '),
                ),
              ),
            if (point.applicableRisks.isNotEmpty)
              _DetailRow(
                icon: Icons.warning_amber_outlined,
                value: context.l10n.ptRisks(point.applicableRisks.join(', ')),
              ),
            const SizedBox(height: AppSpacing.md),
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.sm,
              children: [
                ConstrainedBox(
                  constraints: const BoxConstraints(
                    minHeight: AppSpacing.minTouchTarget,
                    minWidth: 140,
                  ),
                  child: OutlinedButton.icon(
                    onPressed: isBusy ? null : onEdit,
                    icon: const Icon(Icons.edit_outlined),
                    label: Text(context.l10n.ptEdit),
                  ),
                ),
                ConstrainedBox(
                  constraints: const BoxConstraints(
                    minHeight: AppSpacing.minTouchTarget,
                    minWidth: 140,
                  ),
                  child: OutlinedButton.icon(
                    onPressed: isBusy ? null : onToggleStatus,
                    icon: Icon(
                      point.isActive
                          ? Icons.toggle_off_outlined
                          : Icons.toggle_on_outlined,
                    ),
                    label: Text(
                      point.isActive
                          ? context.l10n.ptDeactivate
                          : context.l10n.ptActivate,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _SafetyMeetingPointFormResult {
  const _SafetyMeetingPointFormResult({
    required this.title,
    required this.category,
    required this.status,
    required this.applicableActivities,
    required this.applicableRisks,
    this.description,
  });

  final String title;
  final String category;
  final String? description;
  final List<String> applicableActivities;
  final List<String> applicableRisks;
  final OrganizationRecordStatus status;
}

class _SafetyMeetingPointFormDialog extends StatefulWidget {
  const _SafetyMeetingPointFormDialog({
    required this.activities,
    required this.projects,
    this.existing,
  });

  final SafetyMeetingPoint? existing;

  /// The organization's activities, offered as a multi-select for
  /// "Applicable activities" — see [SafetyMeetingPointRepository.watchActive]
  /// and `DailySafetyMeetingScreen`'s recommendation logic, both of which
  /// compare [SafetyMeetingPoint.applicableActivities] against real
  /// [Activity.id] values, not names. A free-text field here previously let
  /// an administrator type an activity's `name` (its own helper text said
  /// "ids or names"), which the matching logic — id-only — would then never
  /// match, silently breaking recommendations for that point. This picker
  /// makes it impossible to store anything but a real activity id, the same
  /// "display name, store the Firestore document id" principle already
  /// applied to Organization selection during account approval.
  final List<Activity> activities;

  /// The organization's projects, used only to GROUP [activities] by
  /// project in the checklist below (a heading per project, its activities
  /// listed underneath) — an organization running several projects at once
  /// can have two activities that share a name (e.g. "Excavation" at both
  /// Rosslyn Ridge and Italian Ambassador's Residence, two different
  /// documents with different ids), and a flat unlabelled list gave no way
  /// to tell them apart. Stored, never written back — [_SafetyMeetingPointFormResult]
  /// still only carries activity ids.
  final List<Project> projects;

  @override
  State<_SafetyMeetingPointFormDialog> createState() =>
      _SafetyMeetingPointFormDialogState();
}

class _SafetyMeetingPointFormDialogState
    extends State<_SafetyMeetingPointFormDialog> {
  final _formKey = GlobalKey<FormState>();
  late final _titleController = TextEditingController(
    text: widget.existing?.title,
  );
  late final _categoryController = TextEditingController(
    text: widget.existing?.category,
  );
  late final _descriptionController = TextEditingController(
    text: widget.existing?.description,
  );
  late final Set<String> _selectedActivityIds = {
    ...?widget.existing?.applicableActivities,
  };

  /// `applicableRisks` remains free text: unlike `applicableActivities`, no
  /// real "risk" document/collection exists anywhere in this codebase for
  /// it to reference, and no matching logic anywhere reads it — see
  /// [SafetyMeetingPoint]'s own doc comment. Introducing a picker for it
  /// would mean inventing a new schema this task's scope excludes.
  late final _risksController = TextEditingController(
    text: widget.existing?.applicableRisks.join(', '),
  );
  late OrganizationRecordStatus _status =
      widget.existing?.status ?? OrganizationRecordStatus.active;

  @override
  void dispose() {
    _titleController.dispose();
    _categoryController.dispose();
    _descriptionController.dispose();
    _risksController.dispose();
    super.dispose();
  }

  List<String> _parseCsv(String value) =>
      value.split(',').map((s) => s.trim()).where((s) => s.isNotEmpty).toList();

  /// Builds the "Applicable activities" checklist GROUPED by project — a
  /// heading per project (its activities listed underneath, sorted by
  /// name), plus a trailing "Other" group for any activity whose
  /// `projectId` matches no known [Project] (a project deleted/renamed out
  /// from under an existing activity — kept visible rather than silently
  /// dropped from the picker). See [_SafetyMeetingPointFormDialog.projects]'
  /// doc comment for why this grouping exists at all.
  List<Widget> _groupedActivityTiles() {
    final projectsById = {for (final p in widget.projects) p.id: p};
    final byProject = <String?, List<Activity>>{};
    for (final activity in widget.activities) {
      final projectId = projectsById.containsKey(activity.projectId)
          ? activity.projectId
          : null;
      (byProject[projectId] ??= []).add(activity);
    }

    final projectIds = byProject.keys.whereType<String>().toList()
      ..sort((a, b) => projectsById[a]!.name.compareTo(projectsById[b]!.name));

    final tiles = <Widget>[];
    for (final projectId in projectIds) {
      tiles.add(_ActivityGroupHeading(title: projectsById[projectId]!.name));
      tiles.addAll(_activityTilesFor(byProject[projectId]!));
    }
    final ungrouped = byProject[null];
    if (ungrouped != null && ungrouped.isNotEmpty) {
      tiles.add(_ActivityGroupHeading(title: context.l10n.ptOtherGroup));
      tiles.addAll(_activityTilesFor(ungrouped));
    }
    return tiles;
  }

  List<Widget> _activityTilesFor(List<Activity> activities) {
    final sorted = [...activities]..sort((a, b) => a.name.compareTo(b.name));
    return [
      for (final (index, activity) in sorted.indexed)
        Padding(
          padding: const EdgeInsets.only(bottom: AppSpacing.xs + 2),
          child: ChoiceTile(
            multi: true,
            title: activity.name,
            icon: Icons.construction,
            color: choicePaletteColor(index),
            selected: _selectedActivityIds.contains(activity.id),
            onTap: () => setState(() {
              if (!_selectedActivityIds.remove(activity.id)) {
                _selectedActivityIds.add(activity.id);
              }
            }),
          ),
        ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final isEditing = widget.existing != null;
    final actions = <Widget>[
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: Text(context.l10n.commonCancel),
      ),
      ElevatedButton(
        onPressed: () {
          if (!(_formKey.currentState?.validate() ?? false)) return;
          final description = _descriptionController.text.trim();
          Navigator.of(context).pop(
            _SafetyMeetingPointFormResult(
              title: _titleController.text.trim(),
              category: _categoryController.text.trim(),
              description: description.isEmpty ? null : description,
              applicableActivities: _selectedActivityIds.toList(),
              applicableRisks: _parseCsv(_risksController.text),
              status: _status,
            ),
          );
        },
        child: Text(
          isEditing ? context.l10n.actionSave : context.l10n.ptCreate,
        ),
      ),
    ];
    return Scaffold(
      appBar: AppBar(title: MobileTitle(context.l10n.ptPageTitle)),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: SizedBox(
            width: double.maxFinite,
            child: SingleChildScrollView(
              child: Form(
                key: _formKey,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    FeatureHeader(
                      eyebrow: isEditing
                          ? context.l10n.ptEditEyebrow
                          : context.l10n.ptNewEyebrow,
                      title: _titleController.text.trim().isEmpty
                          ? context.l10n.ptDefaultTitle
                          : _titleController.text.trim(),
                      icon: Icons.checklist,
                      color: AppColors.forLabel(
                        _categoryController.text.trim().isEmpty
                            ? 'meeting'
                            : _categoryController.text.trim(),
                      ),
                      chips: [
                        FeatureChip(
                          icon: Icons.handyman,
                          label: _selectedActivityIds.isEmpty
                              ? context.l10n.ptEveryActivity
                              : context.l10n.ptActivityCount(
                                  _selectedActivityIds.length,
                                ),
                        ),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.md),
                    FormSection(
                      title: context.l10n.ptAbout,
                      icon: Icons.edit_note,
                      color: AppColors.meetings,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          TextFormField(
                            controller: _titleController,
                            decoration: InputDecoration(
                              labelText: context.l10n.ptTitleLabel,
                            ),
                            onChanged: (_) => setState(() {}),
                            autofillHints: const [],
                            validator: (value) =>
                                (value == null || value.trim().isEmpty)
                                ? context.l10n.ptTitleRequired
                                : null,
                          ),
                          const SizedBox(height: AppSpacing.sm),
                          TextFormField(
                            controller: _categoryController,
                            decoration: InputDecoration(
                              labelText: context.l10n.ptCategory,
                            ),
                            onChanged: (_) => setState(() {}),
                            autofillHints: const [],
                            validator: (value) =>
                                (value == null || value.trim().isEmpty)
                                ? context.l10n.ptCategoryRequired
                                : null,
                          ),
                          const SizedBox(height: AppSpacing.sm),
                          TextFormField(
                            controller: _descriptionController,
                            decoration: InputDecoration(
                              labelText: context.l10n.ptDescription,
                            ),
                            maxLines: 2,
                            autofillHints: const [],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: AppSpacing.md),
                    const SizedBox(height: AppSpacing.sm),
                    FormSection(
                      title: context.l10n.ptApplicable,
                      icon: Icons.handyman,
                      color: AppColors.projects,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            context.l10n.ptLeaveUnchecked,
                            style: AppTextStyles.bodyMedium,
                          ),
                          const SizedBox(height: AppSpacing.xs),
                          if (widget.activities.isEmpty)
                            Text(
                              context.l10n.ptNoActivities,
                              style: AppTextStyles.bodyMedium,
                            )
                          else
                            ..._groupedActivityTiles(),
                        ],
                      ),
                    ),
                    const SizedBox(height: AppSpacing.md),
                    const SizedBox(height: AppSpacing.sm),
                    TextFormField(
                      controller: _risksController,
                      decoration: InputDecoration(
                        labelText: context.l10n.ptRisksLabel,
                        helperText: context.l10n.ptRisksHelp,
                      ),
                      autofillHints: const [],
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    ChoiceList<OrganizationRecordStatus>(
                      label: context.l10n.ptStatus,
                      selected: _status,
                      onChanged: (value) {
                        if (value != null) setState(() => _status = value);
                      },
                      items: [
                        ChoiceItem(
                          value: OrganizationRecordStatus.active,
                          title: context.l10n.ptActive,
                          color: AppColors.success,
                          icon: Icons.check_circle,
                        ),
                        ChoiceItem(
                          value: OrganizationRecordStatus.inactive,
                          title: context.l10n.ptInactive,
                          color: AppColors.textSecondary,
                          icon: Icons.pause_circle,
                        ),
                      ],
                      allowDeselect: false,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: Row(
            children: [
              for (final (index, action) in actions.indexed) ...[
                if (index > 0) const SizedBox(width: AppSpacing.sm),
                Expanded(child: action),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// A small project-name heading inside the "Applicable activities"
/// checklist — see [_SafetyMeetingPointFormDialogState._groupedActivityTiles].
class _ActivityGroupHeading extends StatelessWidget {
  const _ActivityGroupHeading({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.sm, bottom: 2),
      child: Text(
        title,
        style: AppTextStyles.label.copyWith(color: AppColors.textSecondary),
      ),
    );
  }
}

class _StatusChip extends StatelessWidget {
  const _StatusChip({required this.status});

  final OrganizationRecordStatus status;

  @override
  Widget build(BuildContext context) {
    final color = switch (status) {
      OrganizationRecordStatus.active => AppColors.success,
      OrganizationRecordStatus.inactive => AppColors.textSecondary,
    };
    return StatusBadge(
      label: switch (status) {
        OrganizationRecordStatus.active => context.l10n.ptActive,
        OrganizationRecordStatus.inactive => context.l10n.ptInactive,
      },
      color: color,
    );
  }
}

class _DetailRow extends StatelessWidget {
  const _DetailRow({required this.icon, required this.value});

  final IconData icon;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.xs),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 16, color: AppColors.primaryBright),
          const SizedBox(width: AppSpacing.sm),
          Expanded(child: Text(value, style: AppTextStyles.bodyMedium)),
        ],
      ),
    );
  }
}
