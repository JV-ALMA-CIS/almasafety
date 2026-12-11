import '../../../l10n/safety_labels.dart';
import '../../../l10n/l10n.dart';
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
///  - Site Manager: reviewed packages awaiting publication and published baselines.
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

  Future<String> _planContext(
    String organizationId,
    SafetyPlan plan,
    AppLocalizations l10n,
  ) {
    final key =
        '${plan.id}/${plan.projectId}/${plan.siteId ?? ''}/${l10n.localeName}';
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
          ? l10n.spProjectPending
          : project == null
          ? l10n.spProjectUnavailable
          : l10n.spProject(project.name);
      final siteLabel = plan.siteId == null
          ? l10n.spSiteNotAssigned
          : site == null
          ? l10n.spSiteUnavailable
          : l10n.spSite(site.name);
      return '$projectLabel · $siteLabel';
    });
  }

  Widget _planFolderContents(
    BuildContext context,
    String organizationId,
    SafetyPlan plan,
    SafetyPlanViewer viewer,
  ) {
    final l10n = context.l10n;
    final contextFuture = _planContext(organizationId, plan, l10n);
    final key =
        '${plan.id}/${plan.projectId}/${plan.siteId ?? ''}/${l10n.localeName}';
    final repository = _plansFor(organizationId);
    return FutureBuilder<String>(
      future: contextFuture,
      builder: (context, snapshot) {
        final contextLabel = snapshot.hasError
            ? snapshot.error is AppException
                  ? localizedError(l10n, snapshot.error! as AppException)
                  : l10n.spContextFailed
            : snapshot.data ?? l10n.spContextLoading;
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
                            l10n.spCurrentBaseline(
                              plan.currentVersionNumber ?? 0,
                            ),
                            style: AppTextStyles.bodyMedium,
                          ),
                      ],
                    ),
                  ),
                  if (snapshot.hasError)
                    IconButton(
                      tooltip: l10n.spRetryContext,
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
                      child: Text(l10n.spOpenWorkspace),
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
                                  l10n.spVersionChip(
                                    version.versionNumber,
                                    localizedPlanVersionStatus(
                                      l10n,
                                      version.status,
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        )
                      else
                        Text(
                          l10n.spNoRevision,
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
                              ? l10n.spHintAddAha
                              : viewer == SafetyPlanViewer.admin &&
                                    plan.hasPublishedBaseline &&
                                    plan.openVersionId == null
                              ? l10n.spHintPublished
                              : viewer == SafetyPlanViewer.admin &&
                                    plan.openVersionId != null
                              ? l10n.spHintWithSo
                              : viewer == SafetyPlanViewer.admin
                              ? l10n.spHintStart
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
    final viewer = safetyPlanViewerOf(context.read<SessionController>());
    _queue = viewer == SafetyPlanViewer.siteManager
        ? _service.publicationQueue(organizationId)
        : _service.reviewQueue(organizationId);
  }

  @override
  Widget build(BuildContext context) {
    final viewer = safetyPlanViewerOf(context.watch<SessionController>());
    if (viewer == SafetyPlanViewer.none) {
      return Center(
        child: Padding(
          padding: EdgeInsets.all(AppSpacing.lg),
          child: Text(
            context.l10n.spNotRole,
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
          return Center(
            child: Text(
              context.l10n.ptOrgNotSetUp,
              style: AppTextStyles.bodyMedium,
            ),
          );
        }
        if (_queue == null) {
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
            title: context.l10n.navSafetyPlans,
            subtitle: switch (viewer) {
              SafetyPlanViewer.admin => context.l10n.spSubAdmin,
              SafetyPlanViewer.safetyOfficer => context.l10n.spSubSo,
              _ => context.l10n.spSubSm,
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
                        label: Text(context.l10n.spUploadDocs),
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
          if (viewer != SafetyPlanViewer.none) ...[
            const SizedBox(height: AppSpacing.lg),
            Text(
              viewer == SafetyPlanViewer.siteManager
                  ? context.l10n.spReadyToPublish
                  : viewer == SafetyPlanViewer.safetyOfficer
                  ? context.l10n.spAwaitingYourReview
                  : context.l10n.spInProgress,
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
                    viewer == SafetyPlanViewer.siteManager
                        ? context.l10n.spQueueEmptySm
                        : viewer == SafetyPlanViewer.safetyOfficer
                        ? context.l10n.spQueueEmptySo
                        : context.l10n.spQueueEmptyAdmin,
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
                ? context.l10n.spPublishedByContract
                : context.l10n.spByContract,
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
                  context.l10n.spNoBaseline,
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
              ? context.l10n.spNoPlanAdmin
              : context.l10n.spNoPlan,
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
          ? context.l10n.spUnassigned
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
                  label: Text(context.l10n.spContracts),
                ),
                const SizedBox(width: AppSpacing.sm),
                Icon(
                  Icons.folder_open_rounded,
                  color: AppColors.riskAssessments,
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Text(
                    selectedTitle ?? context.l10n.spContractFolder,
                    style: AppTextStyles.titleLarge,
                  ),
                ),
              ],
            ),
            const Divider(),
            if (selectedPlans.isEmpty)
              Text(context.l10n.spFolderEmpty, style: AppTextStyles.bodyMedium)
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
          Text(context.l10n.spChooseFolder, style: AppTextStyles.bodyMedium),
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
                      '${context.l10n.spPlanCount((plansByProject[project.id] ?? const []).length)}',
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
                  title: context.l10n.spUnassigned,
                  subtitle: context.l10n.spPlanCount(unassigned.length),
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
    setState(() => _intakeStep = context.l10n.spStarting);
    final outcome = await runPlanIntake(
      service: _service,
      organizationId: organizationId,
      choice: choice,
      l10n: context.l10n,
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
                ? context.l10n.spStoredNoAha
                : context.l10n.spStoredWithAha,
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
}

/// A server-computed version summary as a card: status, counts, and how
/// many blockers remain.
class PlanVersionSummaryCard extends StatelessWidget {
  const PlanVersionSummaryCard({super.key, required this.summary, this.onTap});

  final PlanVersionSummary summary;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return AccentCard(
      color: switch (summary.status) {
        PlanVersionStatus.inReview => AppColors.warning,
        PlanVersionStatus.reviewed => AppColors.success,
        _ => AppColors.riskAssessments,
      },
      icon: Icons.fact_check,
      title:
          '${l10n.spSummaryTitle(summary.planTitle ?? l10n.hzSafetyPlan, summary.versionNumber)}'
          '${summary.isAmendment ? l10n.spAmendmentSuffix : ''}',
      badges: [
        AccentBadge(
          label: localizedPlanVersionStatus(l10n, summary.status),
          color: AppColors.stop,
        ),
      ],
      details: [
        AccentDetail(
          icon: Icons.checklist,
          text: l10n.spItemCounts(
            summary.activeItems,
            summary.unverifiedItems,
            summary.disputedItems,
          ),
        ),
        AccentDetail(
          icon: Icons.report_problem_outlined,
          text: l10n.spOpenIssues(summary.openIssues),
        ),
        if (summary.awaitingImpactDetermination)
          AccentDetail(icon: Icons.balance, text: l10n.spImpactPending),
      ],
      trailing: onTap == null ? null : const Icon(Icons.chevron_right),
      onTap: onTap,
    );
  }
}
