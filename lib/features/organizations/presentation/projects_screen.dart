import '../../../l10n/safety_labels.dart';
import '../../../l10n/l10n.dart';
import 'package:flutter/material.dart';
import '../../../core/widgets/live_stream_builder.dart';
import '../../../core/widgets/choice_list.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import '../../../core/errors/app_exception.dart';
import '../../../core/services/firestore_service.dart';
import '../../../core/services/session_controller.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../routing/app_routes.dart';
import '../../authentication/domain/app_role.dart';
import '../../authentication/presentation/auth_error_banner.dart';
import '../data/organization_admin_service.dart';
import '../data/project_repository.dart';
import '../domain/organization.dart';
import '../domain/organization_record_status.dart';
import '../domain/project.dart';
import '../../../core/widgets/accent_card.dart';
import '../../../core/widgets/feature_header.dart';
import '../../../core/widgets/color_choice_chips.dart';
import '../../../core/widgets/mobile_title.dart';
import '../../authentication/domain/membership.dart';

/// Lists the projects belonging to one organization. A System Administrator
/// (any organization) or an [AppRole.siteManager] of THIS organization may
/// create or edit projects — `createProject`/`updateProject` both use
/// `requireOrganizationScopedManager` server-side
/// (`organization_callable.ts`), the same authorization
/// `createSite`/`updateSite` and `createSafetyMeetingPoint` already use, so
/// Create/Edit are gated on [canManage] here exactly like those screens,
/// NOT on [isPlatformAdministrator] alone.
///
/// Follows [OrganizationsScreen]'s pattern exactly — see that screen's doc
/// comment for the three-places-authorization-is-checked rationale, which
/// applies identically here.
class ProjectsScreen extends StatefulWidget {
  const ProjectsScreen({
    required this.organization,
    super.key,
    this.repository,
    this.adminService,
  });

  /// The organization these projects belong to. Passed in from
  /// [OrganizationsScreen] rather than looked up again — the organization
  /// list already has it.
  final Organization organization;

  /// Injected in tests. Production builds pass nothing and the state
  /// constructs the real dependencies scoped to [organization].
  final ProjectRepository? repository;
  final OrganizationAdminService? adminService;

  @override
  State<ProjectsScreen> createState() => _ProjectsScreenState();
}

class _ProjectsScreenState extends State<ProjectsScreen> {
  late final ProjectRepository _repository =
      widget.repository ??
      ProjectRepository(
        firestoreService: FirestoreService(),
        organizationId: widget.organization.id,
      );
  late final OrganizationAdminService _adminService =
      widget.adminService ?? OrganizationAdminService();

  String? _errorMessage;
  bool _isSaving = false;

  Future<void> _openCreateDialog() async {
    final result = await Navigator.of(context, rootNavigator: true)
        .push<_ProjectFormResult>(
          MaterialPageRoute(
            fullscreenDialog: true,
            builder: (_) => const _ProjectFormDialog(),
          ),
        );
    if (result == null || !mounted) return;

    setState(() {
      _isSaving = true;
      _errorMessage = null;
    });
    try {
      final id = await _adminService.createProject(
        organizationId: widget.organization.id,
        name: result.name,
        code: result.code,
        description: result.description,
        status: result.status,
        startDate: result.startDate,
        endDate: result.endDate,
      );
      if (!mounted) return;
      // Straight into the new project's Sites — same reasoning as
      // OrganizationsScreen routing into Projects after creating an
      // organization: a brand-new project has no sites yet, and that is
      // the very next thing a Site Manager needs to add.
      context.go(
        AppRoutes.manageSites,
        extra: (
          organization: widget.organization,
          project: Project(
            id: id,
            organizationId: widget.organization.id,
            name: result.name,
            code: result.code,
            description: result.description,
            status: result.status,
            startDate: result.startDate,
            endDate: result.endDate,
          ),
        ),
      );
    } on AppException catch (e) {
      if (!mounted) return;
      setState(() => _errorMessage = localizedError(context.l10n, e));
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  Future<void> _openEditDialog(Project project) async {
    final result = await Navigator.of(context, rootNavigator: true)
        .push<_ProjectFormResult>(
          MaterialPageRoute(
            fullscreenDialog: true,
            builder: (_) => _ProjectFormDialog(existing: project),
          ),
        );
    if (result == null || !mounted) return;
    await _save(
      () => _adminService.updateProject(
        widget.organization.id,
        project.id,
        name: result.name,
        code: result.code,
        description: result.description,
        status: result.status,
        startDate: result.startDate,
        endDate: result.endDate,
      ),
    );
  }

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
    final isPlatformAdministrator = profile?.isPlatformAdministrator ?? false;
    // Checked against membershipFor(widget.organization.id) SPECIFICALLY,
    // not activeMembership: this screen is reached by navigating to one
    // particular organization's card (independent of which organization
    // happens to be "active" in the switcher), so a Site Manager of
    // several organizations must not be refused just because the one they
    // tapped into isn't the currently-active one.
    final canManage =
        isPlatformAdministrator ||
        sessionController
                .membershipFor(widget.organization.id)
                ?.role
                .canManageOrgContent ==
            true;
    // PHASE 2: an active Safety Officer of THIS organization views it
    // read-only — every create/edit control below is already gated on
    // canManage, which stays false for her.
    final oversightMembership = sessionController.membershipFor(
      widget.organization.id,
    );
    final readOnly =
        !canManage &&
        oversightMembership?.role == AppRole.safetyOfficer &&
        oversightMembership?.status == MembershipStatus.active;

    if (!canManage && !readOnly) {
      return Center(
        child: Padding(
          padding: EdgeInsets.all(AppSpacing.lg),
          child: Text(
            context.l10n.prjNoPermission,
            style: AppTextStyles.bodyMedium,
            textAlign: TextAlign.center,
          ),
        ),
      );
    }

    return LiveStreamBuilder<List<Project>>(
      streamKey: _repository,
      stream: () => _repository.watchAll(),
      builder: (context, snapshot) {
        final projects = snapshot.data ?? const [];
        final isLoading = snapshot.connectionState == ConnectionState.waiting;
        final streamError = snapshot.hasError
            ? context.l10n.prjLoadFailed
            : null;

        return ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(AppSpacing.md),
          children: [
            FeatureHeader(
              title: context.l10n.navProjects,
              subtitle: widget.organization.name,
              icon: Icons.apartment,
              color: AppColors.projects,
              chips: [
                FeatureChip(
                  icon: Icons.check_circle,
                  label: context.l10n.orgActiveCount(
                    projects
                        .where(
                          (p) => p.status == OrganizationRecordStatus.active,
                        )
                        .length,
                  ),
                ),
                FeatureChip(
                  icon: Icons.inventory_2,
                  label: context.l10n.orgTotalCount(projects.length),
                ),
              ],
              footer: canManage
                  ? ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.white,
                        foregroundColor: AppColors.projects,
                        minimumSize: const Size(0, AppSpacing.minTouchTarget),
                      ),
                      onPressed: _isSaving ? null : _openCreateDialog,
                      icon: const Icon(Icons.add),
                      label: Text(context.l10n.prjAdd),
                    )
                  : null,
            ),
            if ((_errorMessage ?? streamError) != null) ...[
              const SizedBox(height: AppSpacing.md),
              AuthErrorBanner(message: _errorMessage ?? streamError!),
            ],
            const SizedBox(height: AppSpacing.md),
            if (isLoading && projects.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: AppSpacing.xl),
                child: Center(child: CircularProgressIndicator()),
              ),
            if (!isLoading && projects.isEmpty && streamError == null)
              EmptyState(
                icon: Icons.apartment_outlined,
                title: context.l10n.prjEmpty,
                message: canManage ? context.l10n.prjEmptyHint : null,
                action: canManage
                    ? ElevatedButton.icon(
                        onPressed: _isSaving ? null : _openCreateDialog,
                        icon: const Icon(Icons.add),
                        label: Text(context.l10n.prjAdd),
                      )
                    : null,
              ),
            for (final project in projects) ...[
              _ProjectCard(
                project: project,
                onEdit: canManage ? () => _openEditDialog(project) : null,
                onViewSites: () => context.go(
                  AppRoutes.manageSites,
                  extra: (organization: widget.organization, project: project),
                ),
              ),
              const SizedBox(height: AppSpacing.md),
            ],
          ],
        );
      },
    );
  }
}

class _ProjectCard extends StatelessWidget {
  const _ProjectCard({
    required this.project,
    required this.onEdit,
    required this.onViewSites,
  });

  final Project project;

  /// Null hides the Edit action — matches [OrganizationsScreen]'s own
  /// `_OrganizationCard.onEdit`.
  final VoidCallback? onEdit;
  final VoidCallback onViewSites;

  @override
  Widget build(BuildContext context) {
    final active = project.status == OrganizationRecordStatus.active;
    return AccentCard(
      color: active ? AppColors.projects : AppColors.textSecondary,
      icon: Icons.apartment,
      title: project.name,
      dimmed: !active,
      badges: [
        AccentBadge(
          label: localizedOrganizationRecordStatus(
            context.l10n,
            project.status,
          ),
          color: active ? AppColors.success : AppColors.textSecondary,
        ),
      ],
      details: [
        AccentDetail(icon: Icons.qr_code, text: project.code),
        if (project.description != null)
          AccentDetail(icon: Icons.description, text: project.description!),
      ],
      actions: [
        if (onEdit != null)
          AccentButton(
            label: context.l10n.orgEdit,
            icon: Icons.edit,
            color: AppColors.projects,
            outlined: true,
            onPressed: onEdit,
          ),
        AccentButton(
          label: context.l10n.prjSites,
          icon: Icons.location_city,
          color: AppColors.analytics,
          onPressed: onViewSites,
        ),
      ],
    );
  }
}

class _ProjectFormResult {
  const _ProjectFormResult({
    required this.name,
    required this.code,
    required this.status,
    this.description,
    this.startDate,
    this.endDate,
  });

  final String name;
  final String code;
  final String? description;
  final OrganizationRecordStatus status;
  final DateTime? startDate;
  final DateTime? endDate;
}

class _ProjectFormDialog extends StatefulWidget {
  const _ProjectFormDialog({this.existing});

  final Project? existing;

  @override
  State<_ProjectFormDialog> createState() => _ProjectFormDialogState();
}

class _ProjectFormDialogState extends State<_ProjectFormDialog> {
  final _formKey = GlobalKey<FormState>();
  late final _nameController = TextEditingController(
    text: widget.existing?.name,
  );
  late final _codeController = TextEditingController(
    text: widget.existing?.code,
  );
  late final _descriptionController = TextEditingController(
    text: widget.existing?.description,
  );
  late OrganizationRecordStatus _status =
      widget.existing?.status ?? OrganizationRecordStatus.active;

  @override
  void dispose() {
    _nameController.dispose();
    _codeController.dispose();
    _descriptionController.dispose();
    super.dispose();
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
            _ProjectFormResult(
              name: _nameController.text.trim(),
              code: _codeController.text.trim(),
              description: description.isEmpty ? null : description,
              status: _status,
              startDate: widget.existing?.startDate,
              endDate: widget.existing?.endDate,
            ),
          );
        },
        child: Text(isEditing ? context.l10n.orgSave : context.l10n.orgCreate),
      ),
    ];
    return Scaffold(
      appBar: AppBar(title: MobileTitle(context.l10n.prjProject)),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: SingleChildScrollView(
            child: Form(
              key: _formKey,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  FeatureHeader(
                    eyebrow: isEditing
                        ? context.l10n.orgEdit
                        : context.l10n.orgNew,
                    title: _nameController.text.trim().isEmpty
                        ? context.l10n.prjProject
                        : _nameController.text.trim(),
                    icon: Icons.apartment,
                    color: AppColors.projects,
                    chips: [
                      FeatureChip(
                        icon: Icons.qr_code,
                        label: _codeController.text.trim().isEmpty
                            ? context.l10n.prjNoCode
                            : _codeController.text.trim(),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.md),
                  FormSection(
                    title: context.l10n.prjAbout,
                    icon: Icons.edit_note,
                    color: AppColors.projects,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        TextFormField(
                          controller: _nameController,
                          onChanged: (_) => setState(() {}),
                          decoration: InputDecoration(
                            labelText: context.l10n.orgName,
                          ),
                          autofillHints: const [],
                          validator: (value) =>
                              (value == null || value.trim().isEmpty)
                              ? context.l10n.orgNameRequired
                              : null,
                        ),
                        const SizedBox(height: AppSpacing.sm),
                        TextFormField(
                          controller: _codeController,
                          decoration: InputDecoration(
                            labelText: context.l10n.orgCode,
                          ),
                          autofillHints: const [],
                          validator: (value) =>
                              (value == null || value.trim().isEmpty)
                              ? context.l10n.orgCodeRequired
                              : null,
                        ),
                        const SizedBox(height: AppSpacing.sm),
                        TextFormField(
                          controller: _descriptionController,
                          decoration: InputDecoration(
                            labelText: context.l10n.orgDescription,
                          ),
                          maxLines: 2,
                          autofillHints: const [],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: AppSpacing.md),
                  const SizedBox(height: AppSpacing.sm),
                  ChoiceList<OrganizationRecordStatus>(
                    label: context.l10n.orgStatus,
                    selected: _status,
                    onChanged: (value) {
                      if (value != null) setState(() => _status = value);
                    },
                    items: [
                      ChoiceItem(
                        value: OrganizationRecordStatus.active,
                        title: context.l10n.orgRecordActive,
                        color: AppColors.success,
                        icon: Icons.check_circle,
                      ),
                      ChoiceItem(
                        value: OrganizationRecordStatus.inactive,
                        title: context.l10n.orgRecordInactive,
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
