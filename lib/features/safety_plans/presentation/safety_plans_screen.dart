import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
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
import '../../../core/widgets/project_folder_card.dart';
import '../../../routing/app_routes.dart';
import '../../authentication/domain/app_role.dart';
import '../../authentication/domain/membership.dart';
import '../../organizations/data/organization_repository.dart';
import '../../organizations/data/project_repository.dart';
import '../../organizations/data/site_repository.dart';
import '../../organizations/domain/project.dart';
import '../../organizations/domain/site.dart';
import '../data/safety_plan_repository.dart';
import '../data/safety_plan_service.dart';
import '../domain/safety_plan_models.dart';
import 'plan_intake.dart';
import 'plan_documents_panel.dart';
import '../../../core/widgets/async_error_view.dart';

/// Who is looking at the Safety Plan screens. Decided from the session for
/// DISPLAY only — the callables and rules enforce every boundary.
enum SafetyPlanViewer { admin, safetyOfficer, siteManager, none }

/// The viewer kind for the signed-in user.
SafetyPlanViewer safetyPlanViewerOf(SessionController session) {
  if (session.profile?.isPlatformAdministrator ?? false) {
    return SafetyPlanViewer.admin;
  }
  final membership = session.activeMembership;
  if (membership == null || membership.status != MembershipStatus.active) {
    return SafetyPlanViewer.none;
  }
  return switch (membership.role) {
    AppRole.safetyOfficer => SafetyPlanViewer.safetyOfficer,
    AppRole.siteManager => SafetyPlanViewer.siteManager,
    _ => SafetyPlanViewer.none,
  };
}

/// Resolves the organization: the active membership's, or — for the
/// org-less Admin — the single JV ALMA CIS organization.
Future<String?> resolveSafetyPlanOrganization(
  SessionController session,
  OrganizationRepository? repository,
) async {
  final active = session.activeOrganizationId;
  if (active != null) return active;
  final organizations =
      await (repository ??
              OrganizationRepository(firestoreService: FirestoreService()))
          .getAll();
  return organizations.length == 1 ? organizations.single.id : null;
}

/// R2 — the Safety Plans landing page.
///
///  - Admin: creates plan records and sees every plan and the versions in
///    progress (draft, with the Safety Officer, or ready to publish).
///  - Safety Officer: the REVIEW QUEUE of versions awaiting their
///    verification, and every plan.
///  - Site Manager: published baselines only.
class SafetyPlansScreen extends StatefulWidget {
  const SafetyPlansScreen({
    super.key,
    this.service,
    this.repository,
    this.organizationRepository,
    this.projectRepository,
    this.siteRepository,
    this.picker,
  });

  /// The file picker (injected in tests).
  final Future<FilePickerResult?> Function()? picker;

  final SafetyPlanService? service;
  final SafetyPlanRepository? repository;
  final OrganizationRepository? organizationRepository;
  final ProjectRepository? projectRepository;
  final SiteRepository? siteRepository;

  @override
  State<SafetyPlansScreen> createState() => _SafetyPlansScreenState();
}

class _SafetyPlansScreenState extends State<SafetyPlansScreen> {
  late final SafetyPlanService _service = widget.service ?? SafetyPlanService();
  Future<String?>? _organization;
  Future<List<PlanVersionSummary>>? _queue;
  final Map<String, Future<String>> _planContexts = {};
  final Map<String, SafetyPlanRepository> _planRepositories = {};
  final Map<String, ProjectRepository> _projectRepositories = {};
  String? _selectedProjectFolderId;
  String? _selectedProjectFolderOrganizationId;

  static const _unassignedProjectFolderId = '__unassigned__';

  SafetyPlanRepository _plansFor(String organizationId) =>
      _planRepositories.putIfAbsent(
        organizationId,
        () =>
            widget.repository ??
            SafetyPlanRepository(organizationId: organizationId),
      );

  ProjectRepository _projectsFor(String organizationId) =>
      _projectRepositories.putIfAbsent(
        organizationId,
        () =>
            widget.projectRepository ??
            ProjectRepository(
              firestoreService: FirestoreService(),
              organizationId: organizationId,
            ),
      );

  Future<String> _planContext(String organizationId, SafetyPlan plan) {
    final key = '${plan.id}/${plan.projectId}/${plan.siteId ?? ''}';
    return _planContexts.putIfAbsent(key, () async {
      final sites =
          widget.siteRepository ??
          SiteRepository(
            firestoreService: FirestoreService(),
            organizationId: organizationId,
          );
      final project = plan.projectId.isEmpty
          ? null
          : await _projectsFor(organizationId).getById(plan.projectId);
      final site = plan.siteId == null
          ? null
          : await sites.getById(plan.siteId!);
      final projectLabel = plan.projectId.isEmpty
          ? 'Project pending confirmation'
          : project == null
          ? 'Project details unavailable'
          : 'Project: ${project.name}';
      final siteLabel = plan.siteId == null
          ? 'Site not assigned'
          : site == null
          ? 'Site details unavailable'
          : 'Site: ${site.name}';
      return '$projectLabel · $siteLabel';
    });
  }

  Widget _planFolderContents(
    BuildContext context,
    String organizationId,
    SafetyPlan plan,
    SafetyPlanViewer viewer,
  ) {
    final contextFuture = _planContext(organizationId, plan);
    final key = '${plan.id}/${plan.projectId}/${plan.siteId ?? ''}';
    final repository = _plansFor(organizationId);
    return FutureBuilder<String>(
      future: contextFuture,
      builder: (context, snapshot) {
        final contextLabel = snapshot.hasError
            ? snapshot.error is AppException
                  ? (snapshot.error! as AppException).message
                  : 'Project/site details could not be loaded.'
            : snapshot.data ?? 'Loading project and site…';
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(
                    Icons.description_outlined,
                    color: AppColors.riskAssessments,
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(plan.title, style: AppTextStyles.titleLarge),
                        Text(contextLabel, style: AppTextStyles.bodyMedium),
                        if (plan.hasPublishedBaseline)
                          Text(
                            'Current baseline v${plan.currentVersionNumber}',
                            style: AppTextStyles.bodyMedium,
                          ),
                      ],
                    ),
                  ),
                  if (snapshot.hasError)
                    IconButton(
                      tooltip: 'Retry project/site details',
                      onPressed: () =>
                          setState(() => _planContexts.remove(key)),
                      icon: const Icon(Icons.refresh),
                    ),
                  if (viewer == SafetyPlanViewer.admin &&
                      plan.openVersionId == null)
                    TextButton(
                      onPressed: () => context.go(
                        Uri(
                          path: AppRoutes.safetyPlan,
                          queryParameters: {
                            'org': organizationId,
                            'plan': plan.id,
                          },
                        ).toString(),
                      ),
                      child: const Text('Open workspace'),
                    ),
                ],
              ),
              const SizedBox(height: AppSpacing.sm),
              StreamBuilder<List<PlanVersion>>(
                stream: repository.watchVersions(
                  plan.id,
                  publishedOnly: viewer == SafetyPlanViewer.siteManager,
                ),
                builder: (context, versionsSnapshot) {
                  if (versionsSnapshot.hasError) {
                    return AsyncErrorView(
                      error: versionsSnapshot.error,
                      compact: true,
                    );
                  }
                  final versions = versionsSnapshot.data;
                  if (versions == null) {
                    return const LinearProgressIndicator();
                  }
                  final openDraft = versions
                      .where(
                        (version) =>
                            version.id == plan.openVersionId &&
                            version.status == PlanVersionStatus.draft,
                      )
                      .firstOrNull;
                  final documentRevisionCount = versions.fold<int>(
                    0,
                    (count, version) =>
                        count + version.documentRevisionIds.length,
                  );
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (versions.isNotEmpty)
                        Wrap(
                          spacing: AppSpacing.sm,
                          runSpacing: AppSpacing.xs,
                          children: [
                            for (final version in versions)
                              OutlinedButton.icon(
                                key: ValueKey(
                                  'select-plan-revision-${plan.id}-${version.id}',
                                ),
                                onPressed: () => context.go(
                                  Uri(
                                    path: AppRoutes.safetyPlanVersion,
                                    queryParameters: {
                                      'org': organizationId,
                                      'plan': plan.id,
                                      'version': version.id,
                                    },
                                  ).toString(),
                                ),
                                icon: const Icon(Icons.history),
                                label: Text(
                                  'v${version.versionNumber} · '
                                  '${version.status.label}',
                                ),
                              ),
                          ],
                        )
                      else
                        const Text(
                          'No revision has been started.',
                          style: AppTextStyles.bodyMedium,
                        ),
                      if (viewer != SafetyPlanViewer.siteManager) ...[
                        PlanDocumentsPanel(
                          key: ValueKey(
                            'folder-documents-${plan.id}-$documentRevisionCount',
                          ),
                          organizationId: organizationId,
                          planId: plan.id,
                          versions: versions,
                          repository: repository,
                          service: _service,
                          compact: true,
                          onUpload:
                              viewer == SafetyPlanViewer.admin &&
                                  openDraft != null
                              ? () => context.go(
                                  Uri(
                                    path: AppRoutes.safetyPlanVersion,
                                    queryParameters: {
                                      'org': organizationId,
                                      'plan': plan.id,
                                      'version': openDraft.id,
                                    },
                                  ).toString(),
                                )
                              : null,
                          uploadHint:
                              viewer == SafetyPlanViewer.admin &&
                                  openDraft != null
                              ? 'Add the AHA to this existing plan version.'
                              : viewer == SafetyPlanViewer.admin &&
                                    plan.hasPublishedBaseline &&
                                    plan.openVersionId == null
                              ? 'This plan is published. Open its workspace '
                                    'to start an amendment before adding an AHA.'
                              : viewer == SafetyPlanViewer.admin &&
                                    plan.openVersionId != null
                              ? 'This version is with the Safety Officer. '
                                    'Add the AHA if it is returned for changes.'
                              : viewer == SafetyPlanViewer.admin
                              ? 'Open the plan workspace to start its first '
                                    'revision, then add the AHA here.'
                              : null,
                        ),
                      ],
                    ],
                  );
                },
              ),
            ],
          ),
        );
      },
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _organization ??= resolveSafetyPlanOrganization(
      context.read<SessionController>(),
      widget.organizationRepository,
    );
  }

  void _loadQueue(String organizationId) {
    _queue = _service.reviewQueue(organizationId);
  }

  @override
  Widget build(BuildContext context) {
    final viewer = safetyPlanViewerOf(context.watch<SessionController>());
    if (viewer == SafetyPlanViewer.none) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(AppSpacing.lg),
          child: Text(
            'Safety Plans are managed by the Admin and reviewed by the '
            'Safety Officer.',
            style: AppTextStyles.bodyMedium,
            textAlign: TextAlign.center,
          ),
        ),
      );
    }
    return FutureBuilder<String?>(
      future: _organization,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return AsyncErrorView(
            error: snapshot.error,
            onRetry: () => setState(() {
              _organization = resolveSafetyPlanOrganization(
                context.read<SessionController>(),
                widget.organizationRepository,
              );
            }),
          );
        }
        if (snapshot.connectionState != ConnectionState.done) {
          return const Center(child: CircularProgressIndicator());
        }
        final organizationId = snapshot.data;
        if (organizationId == null) {
          return const Center(
            child: Text(
              'JV ALMA CIS has not been set up yet.',
              style: AppTextStyles.bodyMedium,
            ),
          );
        }
        if (viewer != SafetyPlanViewer.siteManager && _queue == null) {
          _loadQueue(organizationId);
        }
        return _buildBody(context, viewer, organizationId);
      },
    );
  }

  Widget _buildBody(
    BuildContext context,
    SafetyPlanViewer viewer,
    String organizationId,
  ) {
    final repository = _plansFor(organizationId);
    void openVersion(PlanVersionSummary s) => context.go(
      Uri(
        path: AppRoutes.safetyPlanVersion,
        queryParameters: {
          'org': organizationId,
          'plan': s.planId,
          'version': s.versionId,
        },
      ).toString(),
    );

    return RefreshIndicator(
      onRefresh: () async => setState(() => _loadQueue(organizationId)),
      child: ListView(
        padding: const EdgeInsets.all(AppSpacing.md),
        children: [
          FeatureHeader(
            title: 'Safety Plans',
            subtitle: switch (viewer) {
              SafetyPlanViewer.admin =>
                'Upload approved plans, transcribe them and publish baselines',
              SafetyPlanViewer.safetyOfficer =>
                'Independent review of every plan version',
              _ => 'Published site baselines',
            },
            icon: Icons.menu_book,
            color: AppColors.riskAssessments,
            footer: viewer == SafetyPlanViewer.admin
                ? Wrap(
                    spacing: AppSpacing.sm,
                    runSpacing: AppSpacing.xs,
                    children: [
                      ElevatedButton.icon(
                        key: const ValueKey('upload-plan-intake'),
                        onPressed: _intakeStep != null
                            ? null
                            : () => _intake(context, organizationId),
                        icon: const Icon(Icons.upload_file),
                        label: const Text('New plan from documents'),
                      ),
                      if (viewer == SafetyPlanViewer.admin) ...[
                        const SizedBox(height: AppSpacing.xs),
                        const Text(
                          'This creates a new plan. To add only an AHA to an existing '
                          'plan, open its project folder and add the AHA to that plan’s '
                          'draft or amendment.',
                          style: AppTextStyles.bodyMedium,
                        ),
                      ],
                      OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: Colors.white,
                        ),
                        onPressed: () => _createPlan(context, organizationId),
                        icon: const Icon(Icons.add),
                        label: const Text('New Safety Plan'),
                      ),
                    ],
                  )
                : null,
          ),
          if (_intakeStep != null) ...[
            const SizedBox(height: AppSpacing.sm),
            Text(_intakeStep!, style: AppTextStyles.bodyMedium),
            LinearProgressIndicator(
              key: const ValueKey('intake-progress'),
              value: _intakeFraction,
            ),
          ],
          if (viewer != SafetyPlanViewer.siteManager) ...[
            const SizedBox(height: AppSpacing.lg),
            Text(
              viewer == SafetyPlanViewer.safetyOfficer
                  ? 'Awaiting your review'
                  : 'In progress',
              style: AppTextStyles.titleLarge,
            ),
            const SizedBox(height: AppSpacing.sm),
            FutureBuilder<List<PlanVersionSummary>>(
              future: _queue,
              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  return AsyncErrorView(
                    error: snapshot.error,
                    compact: true,
                    onRetry: () => setState(() => _loadQueue(organizationId)),
                  );
                }
                final entries = snapshot.data;
                if (entries == null) return const LinearProgressIndicator();
                if (entries.isEmpty) {
                  return Text(
                    viewer == SafetyPlanViewer.safetyOfficer
                        ? 'Nothing is waiting for your review. A plan '
                              'version reaches you when the Admin submits it '
                              '(plans still being prepared are listed below '
                              'as "Version in progress").'
                        : 'No plan version is in progress.',
                    style: AppTextStyles.bodyMedium,
                  );
                }
                return Column(
                  children: [
                    for (final entry in entries)
                      Padding(
                        padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                        child: PlanVersionSummaryCard(
                          summary: entry,
                          onTap: () => openVersion(entry),
                        ),
                      ),
                  ],
                );
              },
            ),
          ],
          const SizedBox(height: AppSpacing.lg),
          Text(
            viewer == SafetyPlanViewer.siteManager
                ? 'Published plans by contract'
                : 'Plans by contract',
            style: AppTextStyles.titleLarge,
          ),
          const SizedBox(height: AppSpacing.sm),
          StreamBuilder<List<SafetyPlan>>(
            stream: repository.watchPlans(),
            builder: (context, snapshot) {
              if (snapshot.hasError) {
                // A new stream is created on rebuild (watchPlans).
                return AsyncErrorView(
                  error: snapshot.error,
                  compact: true,
                  onRetry: () => setState(() {}),
                );
              }
              final plans = snapshot.data;
              if (plans == null) return const LinearProgressIndicator();
              final shown = viewer == SafetyPlanViewer.siteManager
                  ? plans.where((p) => p.hasPublishedBaseline).toList()
                  : plans;
              if (shown.isEmpty && viewer == SafetyPlanViewer.siteManager) {
                return Text(
                  'No baseline has been published yet.',
                  style: AppTextStyles.bodyMedium,
                );
              }
              return _projectFolders(organizationId, shown, viewer);
            },
          ),
        ],
      ),
    );
  }

  Widget _projectFolders(
    String organizationId,
    List<SafetyPlan> plans,
    SafetyPlanViewer viewer,
  ) => StreamBuilder<List<Project>>(
    stream: _projectsFor(organizationId).watchAll(),
    builder: (context, snapshot) {
      if (snapshot.hasError) {
        return AsyncErrorView(error: snapshot.error, compact: true);
      }
      final projects = [...?snapshot.data]
        ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
      final plansByProject = <String, List<SafetyPlan>>{};
      for (final plan in plans) {
        plansByProject.putIfAbsent(plan.projectId, () => []).add(plan);
      }
      for (final group in plansByProject.values) {
        group.sort(
          (a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()),
        );
      }
      final projectIds = projects.map((project) => project.id).toSet();
      final unassigned = plans
          .where((plan) => !projectIds.contains(plan.projectId))
          .toList();
      final folderIds = [
        ...projects.map((project) => project.id),
        if (unassigned.isNotEmpty) _unassignedProjectFolderId,
      ];
      final savedSelection =
          _selectedProjectFolderOrganizationId == organizationId
          ? _selectedProjectFolderId
          : null;
      final selectedFolderId = folderIds.contains(savedSelection)
          ? savedSelection
          : null;
      if (folderIds.isEmpty && plans.isEmpty) {
        return Text(
          viewer == SafetyPlanViewer.admin
              ? 'No Safety Plan yet; create the project first on the Projects '
                    'page, then create its plan.'
              : 'No Safety Plan yet.',
          style: AppTextStyles.bodyMedium,
        );
      }
      final selectedProject = projects
          .where((project) => project.id == selectedFolderId)
          .firstOrNull;
      final selectedPlans = selectedFolderId == _unassignedProjectFolderId
          ? unassigned
          : plansByProject[selectedFolderId] ?? const <SafetyPlan>[];
      final selectedTitle = selectedFolderId == _unassignedProjectFolderId
          ? 'Unassigned plans'
          : selectedProject?.name;
      if (selectedFolderId != null) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                TextButton.icon(
                  key: const ValueKey('back-to-contract-folders'),
                  onPressed: () => setState(() {
                    _selectedProjectFolderOrganizationId = organizationId;
                    _selectedProjectFolderId = null;
                  }),
                  icon: const Icon(Icons.arrow_back),
                  label: const Text('Contracts'),
                ),
                const SizedBox(width: AppSpacing.sm),
                Icon(
                  Icons.folder_open_rounded,
                  color: AppColors.riskAssessments,
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Text(
                    selectedTitle ?? 'Contract folder',
                    style: AppTextStyles.titleLarge,
                  ),
                ),
              ],
            ),
            const Divider(),
            if (selectedPlans.isEmpty)
              const Text(
                'This contract folder has no Safety Plans yet.',
                style: AppTextStyles.bodyMedium,
              )
            else
              for (var index = 0; index < selectedPlans.length; index++) ...[
                if (index > 0) const Divider(height: AppSpacing.lg),
                _planFolderContents(
                  context,
                  organizationId,
                  selectedPlans[index],
                  viewer,
                ),
              ],
          ],
        );
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Choose a contract folder to see its Safety Plan, AHA, and '
            'available revisions.',
            style: AppTextStyles.bodyMedium,
          ),
          const SizedBox(height: AppSpacing.sm),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: [
              for (final project in projects)
                ProjectFolderCard(
                  key: ValueKey('project-plan-folder-${project.id}'),
                  title: project.name,
                  subtitle:
                      '${project.code.isEmpty ? '' : '${project.code} · '}'
                      '${(plansByProject[project.id] ?? const []).length} '
                      '${(plansByProject[project.id] ?? const []).length == 1 ? 'plan' : 'plans'}',
                  color: AppColors.riskAssessments,
                  selected: false,
                  onTap: () => setState(() {
                    _selectedProjectFolderOrganizationId = organizationId;
                    _selectedProjectFolderId = project.id;
                  }),
                ),
              if (unassigned.isNotEmpty)
                ProjectFolderCard(
                  key: const ValueKey('project-plan-folder-unassigned'),
                  title: 'Unassigned plans',
                  subtitle:
                      '${unassigned.length} '
                      '${unassigned.length == 1 ? 'plan' : 'plans'}',
                  color: AppColors.warning,
                  selected: false,
                  onTap: () => setState(() {
                    _selectedProjectFolderOrganizationId = organizationId;
                    _selectedProjectFolderId = _unassignedProjectFolderId;
                  }),
                ),
            ],
          ),
        ],
      );
    },
  );

  String? _intakeStep;
  double? _intakeFraction;

  /// One step: the Admin chooses the Safety Plan PDF and its AHA; the plan
  /// and its draft version are created and both documents stored. No
  /// project or site is created by hand — they come from the documents.
  Future<void> _intake(BuildContext context, String organizationId) async {
    final choice = await pickPlanDocuments(context, picker: widget.picker);
    if (choice == null || !context.mounted) return;
    setState(() => _intakeStep = 'Starting');
    final outcome = await runPlanIntake(
      service: _service,
      organizationId: organizationId,
      choice: choice,
      onProgress: (step, fraction) {
        if (mounted) {
          setState(() {
            _intakeStep = step;
            _intakeFraction = fraction;
          });
        }
      },
    );
    if (!mounted) return;
    setState(() {
      _intakeStep = null;
      _intakeFraction = null;
      _loadQueue(organizationId);
    });
    if (!context.mounted) return;
    if (outcome.error != null) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(outcome.error!)));
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            choice.aha == null
                ? 'Safety Plan stored (no AHA yet). Extracting it now.'
                : 'Safety Plan and AHA stored. Extracting them now.',
          ),
        ),
      );
    }
    final planId = outcome.planId;
    if (planId == null) return;
    context.go(
      Uri(
        path: outcome.versionId == null
            ? AppRoutes.safetyPlan
            : AppRoutes.safetyPlanVersion,
        queryParameters: {
          'org': organizationId,
          'plan': planId,
          'version': ?outcome.versionId,
          // Uploaded documents are extracted straight away.
          if (outcome.versionId != null && outcome.error == null)
            'extract': '1',
        },
      ).toString(),
    );
  }

  Future<void> _createPlan(BuildContext context, String organizationId) async {
    final result = await showDialog<_NewPlan>(
      context: context,
      builder: (_) => _NewPlanDialog(
        projects: _projectsFor(organizationId).watchAll(),
        sites:
            (widget.siteRepository ??
                    SiteRepository(
                      firestoreService: FirestoreService(),
                      organizationId: organizationId,
                    ))
                .watchAll(),
      ),
    );
    if (result == null || !context.mounted) return;
    try {
      await _service.createPlan(
        organizationId: organizationId,
        projectId: result.projectId,
        title: result.title,
        siteId: result.siteId,
      );
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Safety Plan created.')));
      }
    } on AppException catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(e.message)));
      }
    }
  }
}

/// A server-computed version summary as a card: status, counts, and how
/// many blockers remain.
class PlanVersionSummaryCard extends StatelessWidget {
  const PlanVersionSummaryCard({super.key, required this.summary, this.onTap});

  final PlanVersionSummary summary;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return AccentCard(
      color: switch (summary.status) {
        PlanVersionStatus.inReview => AppColors.warning,
        PlanVersionStatus.reviewed => AppColors.success,
        _ => AppColors.riskAssessments,
      },
      icon: Icons.fact_check,
      title:
          '${summary.planTitle ?? 'Safety Plan'} · v${summary.versionNumber}'
          '${summary.isAmendment ? ' (amendment)' : ''}',
      badges: [AccentBadge(label: summary.status.label, color: AppColors.stop)],
      details: [
        AccentDetail(
          icon: Icons.checklist,
          text:
              '${summary.activeItems} items · ${summary.unverifiedItems} '
              'unverified · ${summary.disputedItems} disputed',
        ),
        AccentDetail(
          icon: Icons.report_problem_outlined,
          text: '${summary.openIssues} open issue(s)',
        ),
        if (summary.awaitingImpactDetermination)
          const AccentDetail(
            icon: Icons.balance,
            text: 'Amendment impact not yet determined',
          ),
      ],
      trailing: onTap == null ? null : const Icon(Icons.chevron_right),
      onTap: onTap,
    );
  }
}

class _NewPlan {
  const _NewPlan(this.title, this.projectId, this.siteId);
  final String title;
  final String projectId;
  final String? siteId;
}

class _NewPlanDialog extends StatefulWidget {
  const _NewPlanDialog({required this.projects, required this.sites});

  final Stream<List<Project>> projects;
  final Stream<List<Site>> sites;

  @override
  State<_NewPlanDialog> createState() => _NewPlanDialogState();
}

class _NewPlanDialogState extends State<_NewPlanDialog> {
  final _title = TextEditingController();
  String? _projectId;
  String? _siteId;

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('New Safety Plan'),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: _title,
                decoration: const InputDecoration(labelText: 'Title'),
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: AppSpacing.md),
              StreamBuilder<List<Project>>(
                stream: widget.projects,
                builder: (context, snapshot) => snapshot.hasError
                    ? AsyncErrorView(error: snapshot.error, compact: true)
                    : snapshot.hasData && snapshot.data!.isEmpty
                    ? Column(
                        key: const ValueKey('no-projects'),
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'There is no project yet. Create the project '
                            "first; the site is created when this plan's "
                            'first baseline is published.',
                            style: AppTextStyles.bodyMedium,
                          ),
                          TextButton.icon(
                            onPressed: () {
                              Navigator.of(context).pop();
                              GoRouter.of(context).go(AppRoutes.projects);
                            },
                            icon: const Icon(Icons.add_business),
                            label: const Text('Go to Projects'),
                          ),
                        ],
                      )
                    : ChoiceList<String>(
                        label: 'Project',
                        items: [
                          for (final p in snapshot.data ?? const <Project>[])
                            ChoiceItem(
                              value: p.id,
                              title: p.name,
                              badge: p.code,
                            ),
                        ],
                        selected: _projectId,
                        onChanged: (v) => setState(() {
                          _projectId = v;
                          _siteId = null;
                        }),
                      ),
              ),
              const SizedBox(height: AppSpacing.md),
              StreamBuilder<List<Site>>(
                stream: widget.sites,
                builder: (context, snapshot) => ChoiceList<String>(
                  label:
                      'Existing site to link (optional — otherwise the site '
                      'is created when the first baseline is published)',
                  items: [
                    for (final s in snapshot.data ?? const <Site>[])
                      if (s.projectId == _projectId)
                        ChoiceItem(value: s.id, title: s.name),
                  ],
                  selected: _siteId,
                  onChanged: (v) => setState(() => _siteId = v),
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        ElevatedButton(
          onPressed: _projectId == null || _title.text.trim().isEmpty
              ? null
              : () => Navigator.of(
                  context,
                ).pop(_NewPlan(_title.text.trim(), _projectId!, _siteId)),
          child: const Text('Create'),
        ),
      ],
    );
  }
}
