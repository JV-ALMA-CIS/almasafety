import '../../../l10n/safety_labels.dart';
import '../../../l10n/l10n.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:printing/printing.dart';
import 'package:provider/provider.dart';

import '../../../core/errors/app_exception.dart';
import '../../../core/services/session_controller.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/widgets/choice_list.dart';
import '../../../core/widgets/accent_card.dart';
import '../../../core/widgets/feature_header.dart';
import '../../../routing/app_routes.dart';
import '../data/safety_plan_repository.dart';
import '../data/safety_plan_service.dart';
import '../domain/safety_plan_models.dart';
import 'ai_extraction_panel.dart';
import 'plan_intake.dart';
import 'safety_plan_dialogs.dart';
import 'safety_plans_screen.dart';
import '../../../core/widgets/async_error_view.dart';

/// One plan version's workspace.
///
///  - Admin, `draft`: upload documents, transcribe/correct/withdraw items,
///    raise issues, submit for the Safety Officer's verification; withdraw;
///    `reviewed`: publish or reopen.
///  - Safety Officer, `inReview`: verify or dispute items, raise and
///    resolve issues, determine an amendment's impact, complete the review
///    or return it to the Admin.
///  - Site Manager: a published or superseded baseline, read-only.
///
/// Every button calls an R2 callable; every refusal comes from the server
/// and is shown as it is. Counts and blockers come from
/// `getSafetyPlanVersionSummary`, never re-computed here.
class SafetyPlanVersionScreen extends StatefulWidget {
  const SafetyPlanVersionScreen({
    super.key,
    required this.organizationId,
    required this.planId,
    required this.versionId,
    this.service,
    this.repository,
    this.autoExtract = false,
  });

  final String organizationId;
  final String planId;
  final String versionId;

  /// Arrived straight after uploading documents: start extracting.
  final bool autoExtract;
  final SafetyPlanService? service;
  final SafetyPlanRepository? repository;

  @override
  State<SafetyPlanVersionScreen> createState() =>
      _SafetyPlanVersionScreenState();
}

class _SafetyPlanVersionScreenState extends State<SafetyPlanVersionScreen> {
  /// Bumped to start an extraction (after an upload or the intake).
  late int _extractRequests = widget.autoExtract ? 1 : 0;
  final ScrollController _scrollController = ScrollController();
  final GlobalKey _issuesKey = GlobalKey();

  late final SafetyPlanService _service = widget.service ?? SafetyPlanService();
  late final SafetyPlanRepository _repository =
      widget.repository ??
      SafetyPlanRepository(organizationId: widget.organizationId);
  Future<PlanVersionSummary>? _summary;
  Future<List<PlanDocumentRevision>>? _revisions;
  bool _busy = false;
  double? _uploadProgress;

  String get _org => widget.organizationId;
  String get _plan => widget.planId;
  String get _version => widget.versionId;

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  void _reload(SafetyPlanViewer viewer) {
    _revisions = _repository.loadRevisions(_plan);
    _summary = viewer == SafetyPlanViewer.siteManager
        ? null
        : _service.summary(_org, _plan, _version);
  }

  /// Runs one server action, shows its refusal if any, then reloads.
  Future<void> _run(
    SafetyPlanViewer viewer,
    String done,
    Future<void> Function() action, {
    String Function()? message,
  }) async {
    setState(() => _busy = true);
    try {
      await action();
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(message?.call() ?? done)));
      }
    } on AppException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(localizedError(context.l10n, e))),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _uploadProgress = null;
          _reload(viewer);
        });
      }
    }
  }

  Future<void> _startAmendment() async {
    setState(() => _busy = true);
    try {
      final versionId = await _service.startVersion(
        organizationId: _org,
        planId: _plan,
        amendment: true,
      );
      if (!mounted) return;
      context.go(
        Uri(
          path: AppRoutes.safetyPlanVersion,
          queryParameters: {'org': _org, 'plan': _plan, 'version': versionId},
        ).toString(),
      );
    } on AppException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(localizedError(context.l10n, e))),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final viewer = safetyPlanViewerOf(context.watch<SessionController>());
    if (_revisions == null) _reload(viewer);

    return StreamBuilder<PlanVersion?>(
      stream: _repository.watchVersion(_plan, _version),
      builder: (context, snapshot) {
        final version = snapshot.data;
        if (snapshot.hasError) {
          return Center(child: Text(context.l10n.pvNotAvailable));
        }
        if (version == null) {
          return const Center(child: CircularProgressIndicator());
        }
        return FutureBuilder<List<PlanDocumentRevision>>(
          future: _revisions,
          builder: (context, revisionsSnapshot) {
            final revisions = <PlanDocumentRevision>[
              for (final r
                  in revisionsSnapshot.data ?? const <PlanDocumentRevision>[])
                if (version.documentRevisionIds.contains(r.revisionId)) r,
            ];
            return StreamBuilder<List<PlanItem>>(
              stream: _repository.watchItems(_plan, _version),
              builder: (context, itemsSnapshot) => _buildWorkspace(
                context,
                viewer,
                version,
                revisions,
                itemsSnapshot.data ?? const [],
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildWorkspace(
    BuildContext context,
    SafetyPlanViewer viewer,
    PlanVersion version,
    List<PlanDocumentRevision> revisions,
    List<PlanItem> items,
  ) {
    final isAdmin = viewer == SafetyPlanViewer.admin;
    final isOfficer = viewer == SafetyPlanViewer.safetyOfficer;
    final isPublisher = viewer == SafetyPlanViewer.siteManager;
    final status = version.status;
    final l10n = context.l10n;
    if (isPublisher &&
        status == PlanVersionStatus.reviewed &&
        _summary == null) {
      _summary = _service.summary(_org, _plan, _version);
    }
    final adminEdits = isAdmin && status == PlanVersionStatus.draft;
    final officerReviews = isOfficer && status == PlanVersionStatus.inReview;
    final open =
        status == PlanVersionStatus.draft ||
        status == PlanVersionStatus.inReview ||
        status == PlanVersionStatus.reviewed;

    final actions = <Widget>[
      if (adminEdits) ...[
        _action(
          Icons.add_circle_outline,
          l10n.pvAddMissing,
          () => _addItem(viewer, items, revisions),
        ),
      ],
      if ((adminEdits || officerReviews))
        _action(
          Icons.report_problem_outlined,
          l10n.pdRaiseTitle,
          () => _raiseIssue(viewer, items),
        ),
      if (officerReviews &&
          items.any((i) => i.isActive && i.verificationStatus == 'unverified'))
        _action(
          Icons.done_all,
          context.l10n.pvVerifyAllRemaining,
          () => _verifyAll(viewer),
        ),
      if (officerReviews) ...[
        _action(
          Icons.verified,
          context.l10n.pvCompleteReview,
          () => _completeReview(viewer),
          key: const ValueKey('complete-review-action'),
        ),
        _action(
          Icons.undo,
          l10n.pvReturnToAdmin,
          () => _withReason(
            viewer,
            l10n.pvReturnToAdmin,
            l10n.pvWhatChange,
            l10n.pvReturned,
            (r) => _service.returnToAdmin(_org, _plan, _version, r),
          ),
        ),
      ],
      if (isOfficer &&
          version.isAmendment &&
          (status == PlanVersionStatus.inReview ||
              status == PlanVersionStatus.reviewed))
        _action(Icons.balance, l10n.pvDetermineImpact, () async {
          final result = await showImpactDetermination(context);
          if (result == null || !mounted) return;
          await _run(
            viewer,
            l10n.pvImpactRecorded,
            () => _service.determineImpact(
              organizationId: _org,
              planId: _plan,
              versionId: _version,
              material: result.material,
              affectedAreas: result.areas,
              note: result.note,
            ),
          );
        }),
      if (isAdmin && status == PlanVersionStatus.reviewed) ...[
        _action(
          Icons.lock_open,
          l10n.pvReopen,
          () => _withReason(
            viewer,
            l10n.pvReopen,
            l10n.pvWhyChange,
            l10n.pvReopened,
            (r) => _service.reopen(_org, _plan, _version, r),
          ),
        ),
      ],
    ];

    return ListView(
      key: PageStorageKey<String>('plan-version-$_plan-$_version'),
      controller: _scrollController,
      primary: false,
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.all(AppSpacing.md),
      children: [
        FeatureHeader(
          title: localizedPlanVersionLabel(l10n, version),
          subtitle: localizedPlanVersionStatus(l10n, status),
          icon: Icons.description,
          color: AppColors.riskAssessments,
          leading: IconButton(
            tooltip: l10n.pvBack,
            onPressed: () => context.go(
              Uri(
                path: AppRoutes.safetyPlan,
                queryParameters: {'org': _org, 'plan': _plan},
              ).toString(),
            ),
            icon: const Icon(Icons.arrow_back, color: Colors.white),
          ),
        ),
        if (isAdmin && open) ...[
          const SizedBox(height: AppSpacing.md),
          AccentCard(
            key: const ValueKey('withdraw-version-priority'),
            color: AppColors.warning,
            icon: Icons.archive_outlined,
            title: l10n.pvMistakenTitle,
            body: l10n.pvMistakenBody,
            actions: [
              OutlinedButton.icon(
                key: const ValueKey('withdraw-plan-version'),
                onPressed: _busy
                    ? null
                    : () => _withReason(
                        viewer,
                        l10n.pvWithdrawVersionN(version.versionNumber),
                        l10n.pvWithdrawReason,
                        l10n.pvVersionWithdrawn,
                        (reason) => _service.withdrawVersion(
                          _org,
                          _plan,
                          _version,
                          reason,
                        ),
                        actionLabel: l10n.pvWithdrawVersion,
                      ),
                icon: const Icon(Icons.archive_outlined),
                label: Text(l10n.pvWithdrawVersionN(version.versionNumber)),
              ),
            ],
          ),
        ],
        if (adminEdits) ...[
          const SizedBox(height: AppSpacing.md),
          AccentCard(
            key: const ValueKey('plan-document-actions'),
            color: AppColors.riskAssessments,
            icon: Icons.upload_file,
            title: l10n.pvAddSourceTitle,
            body: l10n.pvAddSourceBody,
            actions: [
              FilledButton.icon(
                key: const ValueKey('add-aha-document'),
                onPressed: _busy ? null : () => _upload(viewer, revisions),
                icon: const Icon(Icons.health_and_safety),
                label: Text(l10n.docAddAha),
              ),
            ],
          ),
        ],
        if (isPublisher && status == PlanVersionStatus.reviewed) ...[
          const SizedBox(height: AppSpacing.md),
          AccentCard(
            key: const ValueKey('publish-priority'),
            color: AppColors.success,
            icon: Icons.publish,
            title: l10n.pvReadyTitle,
            body: version.isAmendment
                ? l10n.pvReadyAmendment
                : l10n.pvReadyOriginal,
            actions: [
              OutlinedButton.icon(
                onPressed: () => context.go(AppRoutes.workSchedule),
                icon: const Icon(Icons.calendar_month_outlined),
                label: Text(l10n.pvReviewSchedule),
              ),
              FilledButton.icon(
                key: const ValueKey('publish-baseline'),
                onPressed: _busy ? null : () => _publish(viewer),
                icon: const Icon(Icons.publish),
                label: Text(l10n.pvPublish),
              ),
            ],
          ),
        ],
        if (isAdmin && status == PlanVersionStatus.inReview) ...[
          const SizedBox(height: AppSpacing.md),
          AccentCard(
            key: const ValueKey('admin-awaiting-review-completion'),
            color: AppColors.info,
            icon: Icons.hourglass_top,
            title: l10n.pvWaitingTitle,
            body: version.isAmendment
                ? l10n.pvWaitingAmendment
                : l10n.pvWaitingOriginal,
          ),
        ],
        if (version.returnedReason != null &&
            status == PlanVersionStatus.draft) ...[
          const SizedBox(height: AppSpacing.md),
          AccentCard(
            color: AppColors.warning,
            icon: Icons.undo,
            title: l10n.pvReturnedTitle,
            body: version.returnedReason,
          ),
        ],
        if (viewer == SafetyPlanViewer.siteManager &&
            version.outstandingGapCount > 0) ...[
          const SizedBox(height: AppSpacing.md),
          AccentCard(
            color: AppColors.stop,
            icon: Icons.block,
            title: l10n.pvGapsAwaiting(version.outstandingGapCount),
            body: l10n.pvGapsBody,
          ),
        ],
        if (isAdmin && status == PlanVersionStatus.published) ...[
          const SizedBox(height: AppSpacing.md),
          AccentCard(
            key: const ValueKey('start-amendment-for-ai-proposals'),
            color: AppColors.primaryBright,
            icon: Icons.auto_awesome,
            title: l10n.pvAiTitle,
            body: l10n.pvAiBody,
            actions: [
              FilledButton.icon(
                key: const ValueKey('start-amendment-from-version'),
                onPressed: _busy ? null : _startAmendment,
                icon: const Icon(Icons.add),
                label: Text(l10n.pvStartAmendment),
              ),
            ],
          ),
        ],
        if (isAdmin || isOfficer) ...[
          const SizedBox(height: AppSpacing.md),
          AiExtractionPanel(
            key: ValueKey('ai-$_version-${status.name}-$_extractRequests'),
            autoStart: _extractRequests > 0 && isAdmin,
            organizationId: _org,
            planId: _plan,
            versionId: _version,
            // The Safety Officer triages proposals in draft — the
            // knowledgeable sorting the uploading Admin should not
            // have to do. Runs and the submit handoff stay Admin.
            editable: adminEdits ||
                (isOfficer && status == PlanVersionStatus.draft),
            canRunExtraction: isAdmin,
            canSubmit: isAdmin,
            items: items,
            service: _service,
            hasGanttDocument: revisions.any((r) => r.role == 'gantt'),
            documents: revisions,
            onChanged: () => setState(() => _reload(viewer)),
          ),
        ],
        if (_summary != null) ...[
          const SizedBox(height: AppSpacing.md),
          FutureBuilder<PlanVersionSummary>(
            future: _summary,
            builder: (context, snapshot) {
              if (snapshot.hasError) {
                return AsyncErrorView(error: snapshot.error, compact: true);
              }
              final summary = snapshot.data;
              if (summary == null) return const LinearProgressIndicator();
              final blockers = status == PlanVersionStatus.reviewed
                  ? summary.publishBlockers
                  : summary.reviewBlockers;
              return AccentCard(
                color: blockers.isEmpty ? AppColors.success : AppColors.warning,
                icon: Icons.fact_check,
                title: blockers.isEmpty
                    ? l10n.pvNothingBlocking
                    : l10n.pvBeforeNext,
                details: [
                  AccentDetail(
                    icon: Icons.checklist,
                    text: l10n.pvSummaryCounts(
                      summary.activeItems,
                      summary.unverifiedItems,
                      summary.disputedItems,
                      summary.outdatedItems,
                    ),
                  ),
                  AccentDetail(
                    icon: Icons.report_problem_outlined,
                    text: l10n.pvOpenIssues(summary.openIssues),
                  ),
                  for (final b in blockers.take(6))
                    AccentDetail(icon: Icons.chevron_right, text: b),
                ],
              );
            },
          ),
        ],
        if (actions.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.md),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: actions,
          ),
        ],
        if (isOfficer && status == PlanVersionStatus.draft) ...[
          const SizedBox(height: AppSpacing.sm),
          AccentCard(
            key: const ValueKey('officer-waiting'),
            color: AppColors.warning,
            icon: Icons.hourglass_top,
            title: l10n.pvBeingPrepared,
            body: l10n.pvAdoptedSoFar(items.where((i) => i.isActive).length),
            // Adopted items already exist, so the Officer need not wait
            // for an Admin handoff they may never send: starting the
            // review is theirs to do right away (undecided proposals
            // simply stay out of the verified plan).
            actions: [
              if (items.any((i) => i.isActive))
                FilledButton.icon(
                  key: const ValueKey('officer-start-review-hero'),
                  onPressed: _busy
                      ? null
                      : () => _run(
                          viewer,
                          l10n.pvReviewStarted,
                          () => _service.startReview(
                            _org,
                            _plan,
                            _version,
                          ),
                        ),
                  icon: const Icon(Icons.play_arrow),
                  label: Text(l10n.pvStartVerifying),
                ),
            ],
          ),
        ],
        if (adminEdits && items.any((i) => i.isActive)) ...[
          const SizedBox(height: AppSpacing.sm),
          AccentCard(
            key: const ValueKey('next-submit'),
            color: AppColors.primaryBright,
            icon: Icons.send,
            title: l10n.pvNextSubmitTitle,
            body: l10n.pvNextSubmitBody,
            actions: [
              FilledButton.icon(
                key: const ValueKey('submit-for-review'),
                onPressed: _busy
                    ? null
                    : () => _run(
                        viewer,
                        l10n.pvSubmitted,
                        () => _service.submitForReview(_org, _plan, _version),
                      ),
                icon: const Icon(Icons.send),
                label: Text(l10n.pvSubmit),
              ),
            ],
          ),
        ],
        if (_uploadProgress != null) ...[
          const SizedBox(height: AppSpacing.sm),
          LinearProgressIndicator(value: _uploadProgress),
        ],
        if (viewer != SafetyPlanViewer.siteManager &&
            (status == PlanVersionStatus.inReview ||
                status == PlanVersionStatus.draft)) ...[
          const SizedBox(height: AppSpacing.md),
          Text(
            l10n.pvFindings,
            key: _issuesKey,
            style: AppTextStyles.titleLarge,
          ),
          const SizedBox(height: AppSpacing.sm),
          StreamBuilder<List<PlanIssue>>(
            stream: _repository.watchIssues(_plan, _version),
            builder: (context, snapshot) {
              final openIssues = (snapshot.data ?? const <PlanIssue>[])
                  .where((issue) => issue.isOpen)
                  .toList();
              if (openIssues.isEmpty) {
                return Text(l10n.pvNoFindings);
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    l10n.pvFindingsNeed(openIssues.length),
                    style: AppTextStyles.bodyMedium,
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  for (final issue in openIssues)
                    Padding(
                      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                      child: AccentCard(
                        color: AppColors.stop,
                        icon: Icons.report_problem_outlined,
                        title: issue.description,
                        badges: [
                          AccentBadge(
                            label: localizedPlanIssueType(l10n, issue.type),
                            color: AppColors.hazards,
                          ),
                          if (issue.fromAi)
                            AccentBadge(
                              label: l10n.pvSourceReview,
                              color: AppColors.primaryBright,
                            ),
                        ],
                        actions: [
                          if (officerReviews)
                            FilledButton.tonalIcon(
                              onPressed: () =>
                                  _resolveIssue(viewer, issue, revisions),
                              icon: const Icon(Icons.fact_check_outlined),
                              label: Text(l10n.pvRecordDecision),
                            ),
                        ],
                      ),
                    ),
                ],
              );
            },
          ),
        ],
        const SizedBox(height: AppSpacing.lg),
        Text(l10n.pvSourceDocuments, style: AppTextStyles.titleLarge),
        const SizedBox(height: AppSpacing.sm),
        if (revisions.isEmpty)
          Text(l10n.pvNoDocument, style: AppTextStyles.bodyMedium),
        for (final role in documentRoleOrder)
          for (final (i, r)
              in revisions.where((r) => r.role == role).indexed) ...[
            if (i == 0)
              Padding(
                padding: const EdgeInsets.only(top: AppSpacing.sm),
                child: Text(
                  localizedDocumentRole(l10n, role),
                  key: ValueKey('version-documents-$role'),
                  style: AppTextStyles.label,
                ),
              ),
            ListTile(
              leading: Icon(
                role == 'aha' ? Icons.health_and_safety : Icons.picture_as_pdf,
              ),
              title: Text(r.title),
              subtitle: Text(
                '${l10n.pvRevisionLine(r.revisionNumber, r.fileName, (r.sizeBytes / 1024).ceil())}'
                '${r.uploadedByName == null ? '' : ' · ${r.uploadedByName}'}',
              ),
              trailing: IconButton(
                tooltip: l10n.pvDownload,
                icon: const Icon(Icons.download),
                onPressed: _busy ? null : () => _download(viewer, r),
              ),
            ),
          ],
        const SizedBox(height: AppSpacing.lg),
        Text(l10n.pvTranscribed, style: AppTextStyles.titleLarge),
        const SizedBox(height: AppSpacing.sm),
        if (isOfficer) ...[
          _officerVerifyCard(viewer, status, items),
          const SizedBox(height: AppSpacing.sm),
        ],
        if (items.isEmpty)
          Text(l10n.pvNothingTranscribed, style: AppTextStyles.bodyMedium),
        for (final entry in _ordered(items))
          Padding(
            padding: EdgeInsets.only(
              left: entry.depth * 16.0,
              bottom: AppSpacing.sm,
            ),
            child: _itemCard(
              viewer,
              entry.item,
              items,
              revisions,
              adminEdits: adminEdits,
              officerReviews: officerReviews,
            ),
          ),
        if (viewer != SafetyPlanViewer.siteManager)
          StreamBuilder<List<PlanIssue>>(
            stream: _repository.watchIssues(_plan, _version),
            builder: (context, snapshot) {
              final resolved = (snapshot.data ?? const <PlanIssue>[])
                  .where((issue) => !issue.isOpen)
                  .toList();
              if (resolved.isEmpty) return const SizedBox.shrink();
              return ExpansionTile(
                title: Text(l10n.pvResolvedHistory(resolved.length)),
                children: [
                  for (final issue in resolved)
                    ListTile(
                      leading: const Icon(Icons.check_circle_outline),
                      title: Text(issue.description),
                      subtitle: Text(
                        '${localizedPlanIssueType(l10n, issue.type)} · '
                        '${issue.resolution == null ? l10n.pvResolved : localizedPlanIssueResolution(l10n, issue.resolution!)}'
                        '${issue.resolutionNote == null ? '' : ' · ${issue.resolutionNote}'}',
                      ),
                    ),
                ],
              );
            },
          ),
      ],
    );
  }

  Widget _action(
    IconData icon,
    String label,
    VoidCallback onPressed, {
    Key? key,
  }) => ElevatedButton.icon(
    key: key,
    onPressed: _busy ? null : onPressed,
    icon: Icon(icon),
    label: Text(label),
  );

  Widget _itemCard(
    SafetyPlanViewer viewer,
    PlanItem item,
    List<PlanItem> items,
    List<PlanDocumentRevision> revisions, {
    required bool adminEdits,
    required bool officerReviews,
  }) {
    final status = item.verificationStatus;
    final l10n = context.l10n;
    return AccentCard(
      color: switch (status) {
        'verified' => AppColors.success,
        'disputed' => AppColors.stop,
        _ => AppColors.warning,
      },
      icon: Icons.segment,
      title: '${localizedPlanItemType(l10n, item.type)}: ${item.title}',
      dimmed: !item.isActive,
      badges: [
        AccentBadge(
          label: localizedPlanItemStatus(
            l10n,
            item.isActive ? status : 'withdrawn',
          ),
          color: AppColors.primary,
        ),
        if (item.citationOutdated)
          AccentBadge(label: l10n.pvCitesReplaced, color: AppColors.stop),
        if (item.fromAiProposal)
          AccentBadge(label: l10n.pvAiAdopted, color: AppColors.learning),
        if (item.reverificationReason == 'dependsOnChangedItem' &&
            status == 'unverified')
          AccentBadge(label: l10n.pvItemAboveChanged, color: AppColors.hazards),
      ],
      details: [
        for (final e in item.fields.entries)
          AccentDetail(
            icon: Icons.notes,
            // English keeps the stored field name as shown before.
            text:
                '${l10n.localeName == 'en' ? e.key : localizedPlanFieldLabel(l10n, e.key)}: '
                '${e.value}',
          ),
        for (final c in item.citations)
          AccentDetail(
            icon: Icons.bookmark_border,
            text:
                '${l10n.pvPage(c.page)}'
                '${c.section == null ? '' : ' · ${c.section}'}',
          ),
        AccentDetail(icon: Icons.format_quote, text: item.sourceText),
        if (item.disputeNote != null)
          AccentDetail(
            icon: Icons.feedback_outlined,
            text: l10n.pvDisputed(item.disputeNote!),
          ),
      ],
      actions: [
        if (adminEdits && item.isActive) ...[
          TextButton(
            onPressed: _busy
                ? null
                : () => _correctItem(viewer, item, items, revisions),
            child: Text(l10n.pvCorrect),
          ),
          TextButton(
            onPressed: _busy
                ? null
                : () => _withReason(
                    viewer,
                    l10n.pvWithdrawItem,
                    l10n.pvReason,
                    l10n.pvItemWithdrawn,
                    (r) => _service.withdrawItem(
                      organizationId: _org,
                      planId: _plan,
                      versionId: _version,
                      itemId: item.id,
                      reason: r,
                    ),
                  ),
            child: Text(l10n.pvWithdraw),
          ),
        ],
        if (officerReviews && item.isActive) ...[
          TextButton(
            onPressed: _busy
                ? null
                : () => _run(
                    viewer,
                    l10n.pvItemVerified,
                    () => _service.reviewItem(
                      organizationId: _org,
                      planId: _plan,
                      versionId: _version,
                      itemId: item.id,
                      verified: true,
                    ),
                  ),
            child: Text(l10n.pvVerify),
          ),
          TextButton(
            onPressed: _busy
                ? null
                : () => _withReason(
                    viewer,
                    l10n.pvDisputeItem,
                    l10n.pvWhatWrong,
                    l10n.pvItemDisputed,
                    (note) => _service.reviewItem(
                      organizationId: _org,
                      planId: _plan,
                      versionId: _version,
                      itemId: item.id,
                      verified: false,
                      note: note,
                    ),
                  ),
            child: Text(l10n.pvDispute),
          ),
        ],
      ],
    );
  }

  /// Items in hierarchy order with their depth — layout only.
  List<({PlanItem item, int depth})> _ordered(List<PlanItem> items) {
    final children = <String?, List<PlanItem>>{};
    for (final item in items) {
      children.putIfAbsent(item.parentItemId, () => []).add(item);
    }
    final ids = {for (final i in items) i.id};
    final out = <({PlanItem item, int depth})>[];
    void walk(String? parent, int depth) {
      final list = [...?children[parent]]
        ..sort((a, b) => a.type.index.compareTo(b.type.index));
      for (final item in list) {
        out.add((item: item, depth: depth));
        walk(item.id, depth + 1);
      }
    }

    walk(null, 0);
    // Items whose parent is not loaded still appear, at the top level.
    for (final item in items) {
      if (item.parentItemId != null && !ids.contains(item.parentItemId)) {
        out.add((item: item, depth: 0));
      }
    }
    return out;
  }

  Future<void> _withReason(
    SafetyPlanViewer viewer,
    String title,
    String label,
    String done,
    Future<void> Function(String reason) action, {
    String? actionLabel,
  }) async {
    final reason = await promptForText(
      context,
      title: title,
      label: label,
      action: actionLabel,
    );
    if (reason == null || !mounted) return;
    await _run(viewer, done, () => action(reason));
  }

  Future<void> _upload(
    SafetyPlanViewer viewer,
    List<PlanDocumentRevision> revisions,
  ) async {
    final picked = await pickSourceDocument(context, existing: revisions);
    if (picked == null || !mounted) return;
    setState(() => _uploadProgress = 0);
    await _run(viewer, context.l10n.pvDocumentAdded, () async {
      await _service.uploadDocument(
        organizationId: _org,
        planId: _plan,
        versionId: _version,
        bytes: picked.bytes,
        fileName: picked.fileName,
        contentType: picked.contentType,
        documentId: picked.documentId,
        title: picked.title,
        role: picked.role,
        onProgress: (f) {
          if (mounted) setState(() => _uploadProgress = f);
        },
      );
      // Each upload is extracted at once (alone or with the others).
      _extractRequests++;
    });
  }

  /// The Safety Officer's card at the top of the transcribed items: how many
  /// are left to verify, and "Verify all" right there.
  Widget _officerVerifyCard(
    SafetyPlanViewer viewer,
    PlanVersionStatus status,
    List<PlanItem> items,
  ) {
    final active = items.where((i) => i.isActive).toList();
    final unverified = active
        .where((i) => i.verificationStatus == 'unverified')
        .length;
    final verified = active
        .where((i) => i.verificationStatus == 'verified')
        .length;
    final disputed = active
        .where((i) => i.verificationStatus == 'disputed')
        .length;
    final l10n = context.l10n;
    final counts = l10n.pvCounts(verified, unverified, disputed, active.length);
    if (status == PlanVersionStatus.draft) {
      return AccentCard(
        key: const ValueKey('officer-verify-not-yet'),
        color: AppColors.warning,
        icon: Icons.hourglass_top,
        title: l10n.pvReadyToVerify,
        body: l10n.pvNotYetBody(counts),
        actions: [
          if (active.isNotEmpty)
            FilledButton.icon(
              key: const ValueKey('officer-start-review'),
              onPressed: _busy
                  ? null
                  : () => _run(
                      viewer,
                      l10n.pvReviewStarted,
                      () => _service.startReview(_org, _plan, _version),
                    ),
              icon: const Icon(Icons.play_arrow),
              label: Text(l10n.pvStartVerifying),
            ),
        ],
      );
    }
    if (status != PlanVersionStatus.inReview) {
      return AccentCard(
        key: const ValueKey('officer-verify-done'),
        color: AppColors.success,
        icon: Icons.verified,
        title: l10n.pvReviewState(
          localizedPlanVersionStatus(l10n, status).toLowerCase(),
        ),
        body: counts,
      );
    }
    return AccentCard(
      key: const ValueKey('officer-verify-card'),
      color: unverified == 0 ? AppColors.success : AppColors.primaryBright,
      icon: Icons.done_all,
      title: unverified == 0 ? l10n.pvAllDecided : l10n.pvVerifyTitle,
      body: l10n.pvVerifyBody(counts),
      actions: [
        if (unverified > 0)
          FilledButton.icon(
            key: const ValueKey('verify-all-items'),
            onPressed: _busy ? null : () => _verifyAll(viewer),
            icon: const Icon(Icons.done_all),
            label: Text(l10n.pvVerifyAllN(unverified)),
          ),
        if (unverified == 0)
          FilledButton.icon(
            key: const ValueKey('complete-review-items'),
            onPressed: _busy ? null : () => _completeReview(viewer),
            icon: const Icon(Icons.verified),
            label: Text(context.l10n.pvCompleteReview),
          ),
      ],
    );
  }

  /// The Safety Officer verifies every remaining item at once — only after
  /// confirming each was checked against its cited page.
  Future<void> _verifyAll(SafetyPlanViewer viewer) async {
    var checked = false;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setLocal) => AlertDialog(
          title: Text(context.l10n.pvVerifyAllRemaining),
          content: SizedBox(
            width: 460,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  context.l10n.pvVerifyAllBody,
                  style: AppTextStyles.bodyMedium,
                ),
                const SizedBox(height: AppSpacing.sm),
                MultiChoiceList<String>(
                  items: [
                    ChoiceItem(
                      value: 'checked',
                      title: context.l10n.pvVerifyAllCheck,
                    ),
                  ],
                  selected: {if (checked) 'checked'},
                  onChanged: (v) => setLocal(() => checked = v.isNotEmpty),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: Text(context.l10n.commonCancel),
            ),
            FilledButton(
              key: const ValueKey('confirm-verify-all'),
              onPressed: checked ? () => Navigator.of(context).pop(true) : null,
              child: Text(context.l10n.pvVerifyAll),
            ),
          ],
        ),
      ),
    );
    if (ok != true || !mounted) return;
    final l10n = context.l10n;
    var message = l10n.pvVerifiedDone;
    await _run(viewer, l10n.pvVerifiedDone, () async {
      final r = await _service.verifyAll(_org, _plan, _version);
      message = r.skipped == 0
          ? l10n.pvVerifiedNext(r.verified)
          : l10n.pvVerifiedSkipped(
              r.verified,
              r.skipped,
              r.firstReason ?? l10n.pvSeeItems,
            );
    }, message: () => message);
  }

  /// Checks server readiness before calling the review completion action.
  /// This keeps an officer from pressing a button that is guaranteed to fail
  /// when Gemini has raised unresolved findings and takes them to those
  /// findings so they can be resolved.
  Future<void> _completeReview(SafetyPlanViewer viewer) async {
    final l10n = context.l10n;
    var message = l10n.pvReviewCompleted;
    await _run(viewer, l10n.pvReviewCompleted, () async {
      final summary = await _service.summary(_org, _plan, _version);
      if (summary.reviewBlockers.isNotEmpty) {
        message = summary.openIssues > 0
            ? l10n.pvBlockedIssues(summary.openIssues)
            : l10n.pvBlocked(summary.reviewBlockers.first);
        if (summary.openIssues > 0 && _issuesKey.currentContext != null) {
          await Scrollable.ensureVisible(
            _issuesKey.currentContext!,
            duration: const Duration(milliseconds: 250),
            alignment: 0.08,
          );
        }
        return;
      }
      await _service.completeReview(_org, _plan, _version);
    }, message: () => message);
  }

  /// Publishes; a plan created from its documents first confirms the
  /// project the documents name (create it, or link the existing one).
  Future<void> _publish(SafetyPlanViewer viewer) async {
    Map<String, Object?>? decision;
    try {
      final identity = await _service.projectIdentity(_org, _plan, _version);
      if (identity.needsDecision) {
        if (!mounted) return;
        decision = await confirmPlanProject(context, identity);
        if (decision == null) return;
      }
    } on AppException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(localizedError(context.l10n, e))),
        );
      }
      return;
    }
    if (!mounted) return;
    await _run(
      viewer,
      context.l10n.pvPublished,
      () => _service.publish(_org, _plan, _version, projectDecision: decision),
    );
  }

  Future<void> _download(
    SafetyPlanViewer viewer,
    PlanDocumentRevision revision,
  ) async {
    await _run(viewer, context.l10n.pvDownloaded, () async {
      final bytes = await _service.readDocument(
        organizationId: _org,
        planId: _plan,
        documentId: revision.documentId,
        revisionId: revision.revisionId,
      );
      await Printing.sharePdf(bytes: bytes, filename: revision.fileName);
    });
  }

  Future<void> _addItem(
    SafetyPlanViewer viewer,
    List<PlanItem> items,
    List<PlanDocumentRevision> revisions,
  ) async {
    final result = await showItemForm(
      context,
      items: items,
      revisions: revisions,
    );
    if (result == null || !mounted) return;
    await _run(
      viewer,
      context.l10n.pvItemAdded,
      () => _service.addItem(
        organizationId: _org,
        planId: _plan,
        versionId: _version,
        type: result.type,
        parentItemId: result.parentItemId,
        fields: result.fields,
        sourceText: result.sourceText ?? '',
        citations: result.citations,
      ),
    );
  }

  Future<void> _correctItem(
    SafetyPlanViewer viewer,
    PlanItem item,
    List<PlanItem> items,
    List<PlanDocumentRevision> revisions,
  ) async {
    final result = await showItemForm(
      context,
      items: items,
      revisions: revisions,
      existing: item,
    );
    if (result == null || !mounted) return;
    await _run(
      viewer,
      context.l10n.pvCorrectionSaved,
      () => _service.correctItem(
        organizationId: _org,
        planId: _plan,
        versionId: _version,
        itemId: item.id,
        reason: result.reason ?? '',
        fields: result.fields,
        citations: result.citations,
      ),
    );
  }

  Future<void> _raiseIssue(
    SafetyPlanViewer viewer,
    List<PlanItem> items,
  ) async {
    final result = await showRaiseIssue(context, items: items);
    if (result == null || !mounted) return;
    await _run(
      viewer,
      context.l10n.pvIssueRaised,
      () => _service.raiseIssue(
        organizationId: _org,
        planId: _plan,
        versionId: _version,
        type: result.type,
        description: result.description,
        itemIds: result.itemIds,
      ),
    );
  }

  Future<void> _resolveIssue(
    SafetyPlanViewer viewer,
    PlanIssue issue,
    List<PlanDocumentRevision> revisions,
  ) async {
    final result = await showResolveIssue(
      context,
      issue: issue,
      revisions: revisions,
    );
    if (result == null || !mounted) return;
    await _run(
      viewer,
      context.l10n.pvIssueResolved,
      () => _service.resolveIssue(
        organizationId: _org,
        planId: _plan,
        versionId: _version,
        issueId: issue.id,
        resolution: result.resolution,
        note: result.note,
        citations: [?result.citation],
      ),
    );
  }
}
