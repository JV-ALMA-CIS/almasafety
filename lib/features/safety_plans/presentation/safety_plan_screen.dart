import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../../core/errors/app_exception.dart';
import '../../../core/services/session_controller.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/widgets/accent_card.dart';
import '../../../core/widgets/feature_header.dart';
import '../../../routing/app_routes.dart';
import '../data/safety_plan_repository.dart';
import '../data/safety_plan_service.dart';
import '../domain/safety_plan_models.dart';
import 'plan_documents_panel.dart';
import 'safety_plans_screen.dart';
import '../../../core/widgets/async_error_view.dart';

/// One Safety Plan: its versions, newest first. An Admin starts the
/// original or an amendment here. A Site Manager sees only published and
/// superseded baselines (the query is filtered, as the rules require).
class SafetyPlanScreen extends StatefulWidget {
  const SafetyPlanScreen({
    super.key,
    required this.organizationId,
    required this.planId,
    this.service,
    this.repository,
  });

  final String organizationId;
  final String planId;
  final SafetyPlanService? service;
  final SafetyPlanRepository? repository;

  @override
  State<SafetyPlanScreen> createState() => _SafetyPlanScreenState();
}

class _SafetyPlanScreenState extends State<SafetyPlanScreen> {
  final ScrollController _scrollController = ScrollController();

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final viewer = safetyPlanViewerOf(context.watch<SessionController>());
    final repo =
        widget.repository ??
        SafetyPlanRepository(organizationId: widget.organizationId);
    final svc = widget.service ?? SafetyPlanService();
    final publishedOnly = viewer == SafetyPlanViewer.siteManager;

    return StreamBuilder<SafetyPlan?>(
      stream: repo.watchPlan(widget.planId),
      builder: (context, planSnapshot) {
        if (planSnapshot.hasError) {
          return AsyncErrorView(error: planSnapshot.error);
        }
        final plan = planSnapshot.data;
        if (plan == null) {
          return const Center(child: CircularProgressIndicator());
        }
        return StreamBuilder<List<PlanVersion>>(
          stream: repo.watchVersions(
            widget.planId,
            publishedOnly: publishedOnly,
          ),
          builder: (context, snapshot) {
            final versions = snapshot.data ?? const <PlanVersion>[];
            final canStartOriginal =
                viewer == SafetyPlanViewer.admin &&
                snapshot.hasData &&
                versions.isEmpty;
            final openDraft = versions
                .where((v) => v.status == PlanVersionStatus.draft)
                .firstOrNull;
            final canStartAmendment =
                viewer == SafetyPlanViewer.admin &&
                plan.hasPublishedBaseline &&
                plan.openVersionId == null;
            return ListView(
              key: PageStorageKey<String>('safety-plan-${widget.planId}'),
              controller: _scrollController,
              primary: false,
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.all(AppSpacing.md),
              children: [
                FeatureHeader(
                  title: plan.title,
                  subtitle: plan.hasPublishedBaseline
                      ? 'Active baseline: version '
                            '${plan.currentVersionNumber}'
                      : 'No published baseline yet',
                  icon: Icons.menu_book,
                  color: AppColors.riskAssessments,
                  footer: viewer == SafetyPlanViewer.admin
                      ? Wrap(
                          spacing: AppSpacing.sm,
                          runSpacing: AppSpacing.sm,
                          children: [
                            if (openDraft != null)
                              ElevatedButton.icon(
                                key: const ValueKey('add-aha-from-plan'),
                                onPressed: () =>
                                    _openVersion(context, openDraft.id),
                                icon: const Icon(Icons.upload_file),
                                label: const Text('Add AHA document'),
                              ),
                            if (canStartOriginal || canStartAmendment)
                              OutlinedButton.icon(
                                onPressed: () => _start(
                                  context,
                                  svc,
                                  amendment: canStartAmendment,
                                ),
                                icon: const Icon(Icons.add),
                                label: Text(
                                  canStartAmendment
                                      ? 'Start amendment to add AHA'
                                      : 'Start the original version',
                                ),
                              ),
                          ],
                        )
                      : null,
                ),
                const SizedBox(height: AppSpacing.lg),
                if (snapshot.hasData && versions.isEmpty)
                  const Text(
                    'No version yet.',
                    style: AppTextStyles.bodyMedium,
                  ),
                if (snapshot.hasError)
                  AsyncErrorView(error: snapshot.error, compact: true),
                for (final version in versions)
                  Padding(
                    padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                    child: AccentCard(
                      color: version.status == PlanVersionStatus.published
                          ? AppColors.success
                          : AppColors.riskAssessments,
                      icon: Icons.description,
                      title: version.label,
                      dimmed:
                          version.status == PlanVersionStatus.superseded ||
                          version.status == PlanVersionStatus.withdrawn,
                      badges: [
                        AccentBadge(
                          label: version.status.label,
                          color: AppColors.primaryBright,
                        ),
                        if (version.outstandingGapCount > 0)
                          AccentBadge(
                            label:
                                '${version.outstandingGapCount} outstanding '
                                'gap(s)',
                            color: AppColors.stop,
                          ),
                      ],
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => context.go(
                        Uri(
                          path: AppRoutes.safetyPlanVersion,
                          queryParameters: {
                            'org': widget.organizationId,
                            'plan': widget.planId,
                            'version': version.id,
                          },
                        ).toString(),
                      ),
                    ),
                  ),
                if (snapshot.hasData &&
                    viewer != SafetyPlanViewer.siteManager) ...[
                  const SizedBox(height: AppSpacing.lg),
                  PlanDocumentsPanel(
                    key: ValueKey(
                      'documents-${widget.planId}-${versions.length}',
                    ),
                    organizationId: widget.organizationId,
                    planId: widget.planId,
                    versions: versions,
                    repository: repo,
                    service: svc,
                    onUpload:
                        viewer == SafetyPlanViewer.admin && openDraft != null
                        ? () => _openVersion(context, openDraft.id)
                        : null,
                    uploadHint: viewer != SafetyPlanViewer.admin
                        ? null
                        : openDraft != null
                        ? 'Add the AHA to draft v${openDraft.versionNumber}; '
                              'it stays in this plan.'
                        : canStartAmendment
                        ? 'This plan is published. Start an amendment above, '
                              'then add only the AHA to that version.'
                        : canStartOriginal
                        ? 'Start the original version above, then add the '
                              'Safety Plan and AHA to this plan.'
                        : 'The open version is with the Safety Officer. '
                              'If it is returned for correction, add the AHA '
                              'to that version.',
                  ),
                ],
              ],
            );
          },
        );
      },
    );
  }

  void _openVersion(BuildContext context, String versionId) => context.go(
    Uri(
      path: AppRoutes.safetyPlanVersion,
      queryParameters: {
        'org': widget.organizationId,
        'plan': widget.planId,
        'version': versionId,
      },
    ).toString(),
  );

  Future<void> _start(
    BuildContext context,
    SafetyPlanService svc, {
    required bool amendment,
  }) async {
    try {
      final versionId = await svc.startVersion(
        organizationId: widget.organizationId,
        planId: widget.planId,
        amendment: amendment,
      );
      if (!context.mounted) return;
      context.go(
        Uri(
          path: AppRoutes.safetyPlanVersion,
          queryParameters: {
            'org': widget.organizationId,
            'plan': widget.planId,
            'version': versionId,
          },
        ).toString(),
      );
    } on AppException catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(e.message)));
      }
    }
  }
}
