import '../../../l10n/safety_labels.dart';
import '../../../l10n/l10n.dart';
import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';
import 'package:go_router/go_router.dart';
import 'package:mime/mime.dart';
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
  bool _ganttBusy = false;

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
    final l10n = context.l10n;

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
                      ? l10n.psActiveBaseline(plan.currentVersionNumber ?? 0)
                      : l10n.psNoBaseline,
                  icon: Icons.menu_book,
                  color: AppColors.riskAssessments,
                  leading: IconButton(
                    tooltip: l10n.psBack,
                    onPressed: () => context.go(AppRoutes.safetyPlans),
                    icon: const Icon(Icons.arrow_back, color: Colors.white),
                  ),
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
                                label: Text(l10n.docAddAha),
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
                                      ? l10n.psStartAmendment
                                      : l10n.psStartOriginal,
                                ),
                              ),
                          ],
                        )
                      : null,
                ),
                if (viewer == SafetyPlanViewer.admin &&
                    plan.siteId != null &&
                    plan.hasPublishedBaseline) ...[
                  const SizedBox(height: AppSpacing.md),
                  AccentCard(
                    key: const ValueKey('active-gantt-revision'),
                    color: AppColors.info,
                    icon: Icons.calendar_view_week_outlined,
                    title: l10n.psProgramme,
                    body: l10n.psProgrammeBody,
                    actions: [
                      OutlinedButton.icon(
                        onPressed: _ganttBusy
                            ? null
                            : () =>
                                  _uploadSiteGantt(context, svc, plan.siteId!),
                        icon: const Icon(Icons.upload_file),
                        label: Text(l10n.psUploadGantt),
                      ),
                      FilledButton.tonalIcon(
                        onPressed: _ganttBusy
                            ? null
                            : () =>
                                  _extractSiteGantt(context, svc, plan.siteId!),
                        icon: const Icon(Icons.auto_awesome),
                        label: Text(l10n.psExtractGantt),
                      ),
                    ],
                  ),
                ],
                const SizedBox(height: AppSpacing.lg),
                if (snapshot.hasData && versions.isEmpty)
                  Text(l10n.psNoVersion, style: AppTextStyles.bodyMedium),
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
                      title: localizedPlanVersionLabel(l10n, version),
                      dimmed:
                          version.status == PlanVersionStatus.superseded ||
                          version.status == PlanVersionStatus.withdrawn,
                      badges: [
                        AccentBadge(
                          label: localizedPlanVersionStatus(
                            l10n,
                            version.status,
                          ),
                          color: AppColors.primaryBright,
                        ),
                        if (version.outstandingGapCount > 0)
                          AccentBadge(
                            label: l10n.psGaps(version.outstandingGapCount),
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
                        ? l10n.psHintDraft(openDraft.versionNumber)
                        : canStartAmendment
                        ? l10n.psHintAmend
                        : canStartOriginal
                        ? l10n.psHintOriginal
                        : l10n.psHintWithSo,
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
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(localizedError(context.l10n, e))),
        );
      }
    }
  }

  Future<void> _uploadSiteGantt(
    BuildContext context,
    SafetyPlanService service,
    String siteId,
  ) async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['pdf', 'jpg', 'jpeg', 'png', 'xlsx'],
      withData: true,
    );
    if (!context.mounted) return;
    final file = result?.files.single;
    if (file?.bytes == null) return;
    final mime = lookupMimeType(file!.name) ?? '';
    if (!{
      'application/pdf',
      'image/jpeg',
      'image/png',
      'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
    }.contains(mime)) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(context.l10n.psChooseFile)));
      return;
    }
    setState(() => _ganttBusy = true);
    try {
      await service.uploadSiteGanttRevision(
        organizationId: widget.organizationId,
        siteId: siteId,
        bytes: file.bytes!,
        fileName: file.name,
        contentType: mime,
      );
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(context.l10n.psGanttUploaded)));
      }
    } on AppException catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(localizedError(context.l10n, e))),
        );
      }
    } finally {
      if (mounted) setState(() => _ganttBusy = false);
    }
  }

  Future<void> _extractSiteGantt(
    BuildContext context,
    SafetyPlanService service,
    String siteId,
  ) async {
    setState(() => _ganttBusy = true);
    try {
      final result = await service.runSiteGanttExtraction(
        organizationId: widget.organizationId,
        siteId: siteId,
      );
      if (context.mounted) {
        final count = result['activityCount'] ?? 0;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(context.l10n.psGanttExtracted('$count'))),
        );
      }
    } on AppException catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(localizedError(context.l10n, e))),
        );
      }
    } finally {
      if (mounted) setState(() => _ganttBusy = false);
    }
  }
}
