import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/services/firestore_service.dart';
import '../../../core/services/session_controller.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/widgets/choice_list.dart';
import '../../../core/widgets/feature_header.dart';
import '../../../core/widgets/organization_scope_selector.dart';
import '../../../l10n/l10n.dart';
import '../../authentication/domain/app_role.dart';
import '../../authentication/domain/membership.dart';
import '../../organizations/data/organization_repository.dart';
import '../../organizations/data/project_repository.dart';
import '../../organizations/domain/project.dart';
import '../data/induction_service.dart';
import 'induction_content_panel.dart';
import 'induction_register_panel.dart';
import 'my_induction_panel.dart';

/// UPGRADE PHASE 3b — Project Induction, one page for all five roles:
///  - Admin: the content workflow (draft, AI language check, adopt);
///  - Safety Officer: content (Kiswahili edits, AI check, independent
///    verification) and the register (sessions);
///  - Site Manager: the register (sessions, sign-off) and content
///    (publish);
///  - Foreman and Worker: their own induction and acknowledgement.
/// The page shows each role only its own actions; the callables enforce
/// every permission, scope and workflow rule.
class InductionScreen extends StatefulWidget {
  const InductionScreen({
    super.key,
    this.service,
    this.projectRepository,
    this.organizationRepository,
  });

  final InductionService? service;
  final ProjectRepository? projectRepository;
  final OrganizationRepository? organizationRepository;

  @override
  State<InductionScreen> createState() => _InductionScreenState();
}

class _InductionScreenState extends State<InductionScreen> {
  late final InductionService _service = widget.service ?? InductionService();
  String? _pickedOrg;
  String? _projectId;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final session = context.watch<SessionController>();
    final isAdmin = session.profile?.isPlatformAdministrator == true;
    final membership = session.activeMembership;
    final role = isAdmin ? AppRole.admin : membership?.role;
    final uid = session.profile?.uid ?? '';
    final organizationId = session.activeOrganizationId ?? _pickedOrg;
    final active = isAdmin || membership?.status == MembershipStatus.active;
    final isCrew = role == AppRole.foreman || role == AppRole.worker;

    return ListView(
      padding: const EdgeInsets.all(AppSpacing.md),
      children: [
        FeatureHeader(
          title: l10n.navProjectInduction,
          subtitle: switch (role) {
            AppRole.admin => l10n.indSubtitleAdmin,
            AppRole.safetyOfficer => l10n.indSubtitleOfficer,
            AppRole.siteManager => l10n.indSubtitleManager,
            _ => l10n.indSubtitleCrew,
          },
          icon: Icons.school,
          color: AppColors.learning,
        ),
        const SizedBox(height: AppSpacing.md),
        if (isAdmin && session.activeOrganizationId == null)
          OrganizationScopeSelector(
            selectedOrganizationId: _pickedOrg,
            repository: widget.organizationRepository,
            onChanged: (v) => setState(() {
              _pickedOrg = v;
              _projectId = null;
            }),
          ),
        if (role != null && active && organizationId != null)
          isCrew
              ? _ProjectNames(
                  repository: _projects(organizationId),
                  builder: (names) => MyInductionPanel(
                    organizationId: organizationId,
                    service: _service,
                    projectNames: names,
                    isForeman: role == AppRole.foreman,
                    currentUid: uid,
                  ),
                )
              : _managed(organizationId, role, uid),
      ],
    );
  }

  ProjectRepository _projects(String organizationId) =>
      widget.projectRepository ??
      ProjectRepository(
        firestoreService: FirestoreService(),
        organizationId: organizationId,
      );

  Widget _managed(String organizationId, AppRole role, String uid) {
    final l10n = context.l10n;
    return StreamBuilder<List<Project>>(
      stream: _projects(organizationId).watchAll(),
      builder: (context, snapshot) {
        final projects = [...?snapshot.data]
          ..sort((a, b) => a.name.compareTo(b.name));
        if (snapshot.connectionState == ConnectionState.waiting &&
            projects.isEmpty) {
          return const Center(child: CircularProgressIndicator());
        }
        if (projects.isEmpty) {
          return Text(l10n.indNoProjects, style: AppTextStyles.bodyMedium);
        }
        final projectId = projects.any((p) => p.id == _projectId)
            ? _projectId!
            : projects.first.id;
        final register = InductionRegisterPanel(
          key: ValueKey('register-$organizationId-$projectId'),
          organizationId: organizationId,
          projectId: projectId,
          role: role,
          service: _service,
        );
        final content = InductionContentPanel(
          key: ValueKey('content-$organizationId-$projectId'),
          organizationId: organizationId,
          projectId: projectId,
          role: role,
          uid: uid,
          service: _service,
        );
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ChoiceList<String>(
              key: const ValueKey('induction-project'),
              label: l10n.indProject,
              items: [
                for (final p in projects)
                  ChoiceItem(value: p.id, title: p.name),
              ],
              selected: projectId,
              allowDeselect: false,
              onChanged: (v) => setState(() => _projectId = v ?? projectId),
            ),
            const SizedBox(height: AppSpacing.md),
            // The Site Manager's daily work is the register; the Admin and
            // Safety Officer start from the content.
            if (role == AppRole.siteManager) ...[
              _heading(l10n.indTabRegister),
              register,
              const SizedBox(height: AppSpacing.lg),
              _heading(l10n.indTabContent),
              content,
            ] else ...[
              _heading(l10n.indTabContent),
              content,
              if (role == AppRole.safetyOfficer) ...[
                const SizedBox(height: AppSpacing.lg),
                _heading(l10n.indTabRegister),
                register,
              ],
            ],
          ],
        );
      },
    );
  }

  Widget _heading(String text) => Padding(
    padding: const EdgeInsets.only(bottom: AppSpacing.sm),
    child: Text(text, style: AppTextStyles.titleLarge),
  );
}

/// Project names for a Foreman's or Worker's own cards.
class _ProjectNames extends StatelessWidget {
  const _ProjectNames({required this.repository, required this.builder});

  final ProjectRepository repository;
  final Widget Function(Map<String, String> names) builder;

  @override
  Widget build(BuildContext context) => StreamBuilder<List<Project>>(
    stream: repository.watchAll(),
    builder: (context, snapshot) => builder({
      for (final p in snapshot.data ?? const <Project>[]) p.id: p.name,
    }),
  );
}
