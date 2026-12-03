import 'package:flutter/material.dart';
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
///    raise issues, submit for the Safety Officer's verification; for a
///    substantive amendment, record external approval evidence; withdraw;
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
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(e.message)));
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

  @override
  Widget build(BuildContext context) {
    final viewer = safetyPlanViewerOf(context.watch<SessionController>());
    if (_revisions == null) _reload(viewer);

    return StreamBuilder<PlanVersion?>(
      stream: _repository.watchVersion(_plan, _version),
      builder: (context, snapshot) {
        final version = snapshot.data;
        if (snapshot.hasError) {
          return const Center(
            child: Text('This plan version is not available to you.'),
          );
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
    final status = version.status;
    final adminEdits = isAdmin && status == PlanVersionStatus.draft;
    final officerReviews = isOfficer && status == PlanVersionStatus.inReview;
    final open =
        status == PlanVersionStatus.draft ||
        status == PlanVersionStatus.inReview ||
        status == PlanVersionStatus.reviewed;

    final actions = <Widget>[
      if (adminEdits) ...[
        _action(
          Icons.post_add,
          'Transcribe an item',
          () => _addItem(viewer, items, revisions),
        ),
        _action(
          Icons.send,
          'Submit for Safety Officer review',
          () => _run(
            viewer,
            'Submitted for review.',
            () => _service.submitForReview(_org, _plan, _version),
          ),
        ),
      ],
      if ((adminEdits || officerReviews))
        _action(
          Icons.report_problem_outlined,
          'Raise an issue',
          () => _raiseIssue(viewer, items),
        ),
      if (officerReviews &&
          items.any((i) => i.isActive && i.verificationStatus == 'unverified'))
        _action(
          Icons.done_all,
          'Verify all remaining items',
          () => _verifyAll(viewer),
        ),
      if (officerReviews) ...[
        _action(
          Icons.verified,
          'Complete the review',
          () => _run(
            viewer,
            'Review completed.',
            () => _service.completeReview(_org, _plan, _version),
          ),
        ),
        _action(
          Icons.undo,
          'Return to the Admin',
          () => _withReason(
            viewer,
            'Return to the Admin',
            'What must be changed?',
            'Returned to the Admin.',
            (r) => _service.returnToAdmin(_org, _plan, _version, r),
          ),
        ),
      ],
      if (isOfficer &&
          version.isAmendment &&
          (status == PlanVersionStatus.inReview ||
              status == PlanVersionStatus.reviewed))
        _action(Icons.balance, 'Determine amendment impact', () async {
          final result = await showImpactDetermination(context);
          if (result == null) return;
          await _run(
            viewer,
            'Impact determination recorded.',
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
      if (isAdmin && open && version.isAmendment)
        _action(Icons.how_to_reg, 'Record external approval', () async {
          final evidence = await showApprovalEvidenceForm(
            context,
            amendment: version.isAmendment,
          );
          if (evidence == null) return;
          await _run(
            viewer,
            'Approval evidence recorded.',
            () => _service.recordApprovalEvidence(
              organizationId: _org,
              planId: _plan,
              versionId: _version,
              evidence: evidence,
            ),
          );
        }),
      if (isAdmin && status == PlanVersionStatus.reviewed) ...[
        _action(
          Icons.lock_open,
          'Reopen for changes',
          () => _withReason(
            viewer,
            'Reopen for changes',
            'Why must it change?',
            'Reopened.',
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
          title: version.label,
          subtitle: status.label,
          icon: Icons.description,
          color: AppColors.riskAssessments,
        ),
        if (isAdmin && open) ...[
          const SizedBox(height: AppSpacing.md),
          AccentCard(
            key: const ValueKey('withdraw-version-priority'),
            color: AppColors.warning,
            icon: Icons.archive_outlined,
            title: 'Mistaken or unwanted version?',
            body:
                'Withdraw this version instead of deleting it. Its source '
                'documents and review history are preserved for the audit '
                'trail.',
            actions: [
              OutlinedButton.icon(
                key: const ValueKey('withdraw-plan-version'),
                onPressed: _busy
                    ? null
                    : () => _withReason(
                        viewer,
                        'Withdraw version ${version.versionNumber}',
                        'Reason for withdrawal (required)',
                        'Version withdrawn.',
                        (reason) => _service.withdrawVersion(
                          _org,
                          _plan,
                          _version,
                          reason,
                        ),
                        actionLabel: 'Withdraw version',
                      ),
                icon: const Icon(Icons.archive_outlined),
                label: Text('Withdraw version ${version.versionNumber}'),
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
            title: 'Add a source document',
            body:
                'Add the AHA to this plan version. It stays with this plan '
                'and will not create a second Safety Plan.',
            actions: [
              FilledButton.icon(
                key: const ValueKey('add-aha-document'),
                onPressed: _busy ? null : () => _upload(viewer, revisions),
                icon: const Icon(Icons.health_and_safety),
                label: const Text('Add AHA document'),
              ),
            ],
          ),
        ],
        if (isAdmin && status == PlanVersionStatus.reviewed) ...[
          const SizedBox(height: AppSpacing.md),
          AccentCard(
            key: const ValueKey('publish-priority'),
            color: AppColors.success,
            icon: Icons.publish,
            title: 'Safety Officer review complete',
            body:
                'Publish this reviewed baseline. The platform will check '
                'any remaining publication requirements.',
            actions: [
              FilledButton.icon(
                key: const ValueKey('publish-baseline'),
                onPressed: _busy ? null : () => _publish(viewer),
                icon: const Icon(Icons.publish),
                label: const Text('Publish baseline'),
              ),
            ],
          ),
        ],
        if (version.returnedReason != null &&
            status == PlanVersionStatus.draft) ...[
          const SizedBox(height: AppSpacing.md),
          AccentCard(
            color: AppColors.warning,
            icon: Icons.undo,
            title: 'Returned by the Safety Officer',
            body: version.returnedReason,
          ),
        ],
        if (viewer == SafetyPlanViewer.siteManager &&
            version.outstandingGapCount > 0) ...[
          const SizedBox(height: AppSpacing.md),
          AccentCard(
            color: AppColors.stop,
            icon: Icons.block,
            title:
                '${version.outstandingGapCount} outstanding gap(s) awaiting '
                'an amendment',
            body:
                'Work in the affected scope cannot be normally scheduled or '
                'carried out until an approved amendment resolves it.',
          ),
        ],
        if (isAdmin) ...[
          const SizedBox(height: AppSpacing.md),
          AiExtractionPanel(
            key: ValueKey('ai-$_version-${status.name}-$_extractRequests'),
            autoStart: _extractRequests > 0,
            organizationId: _org,
            planId: _plan,
            versionId: _version,
            editable: adminEdits,
            items: items,
            service: _service,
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
                    ? 'Nothing is blocking the next step'
                    : 'Before the next step',
                details: [
                  AccentDetail(
                    icon: Icons.checklist,
                    text:
                        '${summary.activeItems} items · '
                        '${summary.unverifiedItems} unverified · '
                        '${summary.disputedItems} disputed · '
                        '${summary.outdatedItems} cite a replaced document',
                  ),
                  AccentDetail(
                    icon: Icons.report_problem_outlined,
                    text: '${summary.openIssues} open issue(s)',
                  ),
                  if (version.isAmendment)
                    AccentDetail(
                      icon: Icons.how_to_reg,
                      text: summary.approvalEvidenceRecorded
                          ? 'External approval recorded'
                          : 'External approval not recorded',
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
            title: 'Being prepared by the Admin',
            body:
                '${items.where((i) => i.isActive).length} item(s) adopted so '
                'far. Press "Start verifying" under Transcribed items to '
                'verify them now, one by one or all at once.',
          ),
        ],
        if (adminEdits && items.any((i) => i.isActive)) ...[
          const SizedBox(height: AppSpacing.sm),
          AccentCard(
            key: const ValueKey('next-submit'),
            color: AppColors.primaryBright,
            icon: Icons.send,
            title: 'Next: send it to the Safety Officer',
            body:
                'When every proposal is decided, submit this version. Only '
                'then does it appear in the Safety Officer\'s review queue, '
                'where each item is verified or disputed.',
            actions: [
              FilledButton.icon(
                key: const ValueKey('submit-for-review'),
                onPressed: _busy
                    ? null
                    : () => _run(
                        viewer,
                        'Submitted. The Safety Officer can now review it.',
                        () => _service.submitForReview(_org, _plan, _version),
                      ),
                icon: const Icon(Icons.send),
                label: const Text('Submit for Safety Officer review'),
              ),
            ],
          ),
        ],
        if (_uploadProgress != null) ...[
          const SizedBox(height: AppSpacing.sm),
          LinearProgressIndicator(value: _uploadProgress),
        ],
        const SizedBox(height: AppSpacing.lg),
        const Text('Source documents', style: AppTextStyles.titleLarge),
        const SizedBox(height: AppSpacing.sm),
        if (revisions.isEmpty)
          const Text(
            'No document yet. Upload the Safety Plan and its AHA (choose the '
            'document role when uploading).',
            style: AppTextStyles.bodyMedium,
          ),
        for (final role in documentRoleOrder)
          for (final (i, r)
              in revisions.where((r) => r.role == role).indexed) ...[
            if (i == 0)
              Padding(
                padding: const EdgeInsets.only(top: AppSpacing.sm),
                child: Text(
                  documentRoleLabel(role),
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
                'Revision ${r.revisionNumber} · ${r.fileName} · '
                '${(r.sizeBytes / 1024).ceil()} KB'
                '${r.uploadedByName == null ? '' : ' · ${r.uploadedByName}'}',
              ),
              trailing: IconButton(
                tooltip: 'Download',
                icon: const Icon(Icons.download),
                onPressed: _busy ? null : () => _download(viewer, r),
              ),
            ),
          ],
        const SizedBox(height: AppSpacing.lg),
        const Text('Transcribed items', style: AppTextStyles.titleLarge),
        const SizedBox(height: AppSpacing.sm),
        if (isOfficer) ...[
          _officerVerifyCard(viewer, status, items),
          const SizedBox(height: AppSpacing.sm),
        ],
        if (items.isEmpty)
          const Text(
            'Nothing transcribed yet.',
            style: AppTextStyles.bodyMedium,
          ),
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
        const SizedBox(height: AppSpacing.lg),
        if (viewer != SafetyPlanViewer.siteManager) ...[
          const Text('Issues', style: AppTextStyles.titleLarge),
          const SizedBox(height: AppSpacing.sm),
          StreamBuilder<List<PlanIssue>>(
            stream: _repository.watchIssues(_plan, _version),
            builder: (context, snapshot) {
              final issues = snapshot.data ?? const <PlanIssue>[];
              if (issues.isEmpty) {
                return const Text(
                  'No issues raised.',
                  style: AppTextStyles.bodyMedium,
                );
              }
              return Column(
                children: [
                  for (final issue in issues)
                    Padding(
                      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                      child: AccentCard(
                        color: issue.isOpen
                            ? AppColors.stop
                            : AppColors.success,
                        icon: Icons.report_problem_outlined,
                        title: issue.description,
                        dimmed: !issue.isOpen,
                        badges: [
                          AccentBadge(
                            label: issue.type,
                            color: AppColors.hazards,
                          ),
                          if (issue.fromAi)
                            const AccentBadge(
                              label: 'AI-flagged',
                              color: AppColors.primaryBright,
                            ),
                          AccentBadge(
                            label: issue.isOpen
                                ? 'Open'
                                : (issue.resolution ?? 'Resolved'),
                            color: AppColors.primary,
                          ),
                        ],
                        body: issue.resolutionNote,
                        actions: [
                          if (officerReviews && issue.isOpen)
                            TextButton(
                              onPressed: () =>
                                  _resolveIssue(viewer, issue, revisions),
                              child: const Text('Resolve'),
                            ),
                        ],
                      ),
                    ),
                ],
              );
            },
          ),
        ],
      ],
    );
  }

  Widget _action(IconData icon, String label, VoidCallback onPressed) =>
      ElevatedButton.icon(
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
    return AccentCard(
      color: switch (status) {
        'verified' => AppColors.success,
        'disputed' => AppColors.stop,
        _ => AppColors.warning,
      },
      icon: Icons.segment,
      title: '${item.type.label}: ${item.title}',
      dimmed: !item.isActive,
      badges: [
        AccentBadge(
          label: item.isActive ? status : 'withdrawn',
          color: AppColors.primary,
        ),
        if (item.citationOutdated)
          const AccentBadge(
            label: 'cites a replaced document',
            color: AppColors.stop,
          ),
        if (item.fromAiProposal)
          const AccentBadge(
            label: 'AI-proposed, adopted by Admin',
            color: AppColors.learning,
          ),
        if (item.reverificationReason == 'dependsOnChangedItem' &&
            status == 'unverified')
          const AccentBadge(
            label: 'item above changed',
            color: AppColors.hazards,
          ),
      ],
      details: [
        for (final e in item.fields.entries)
          AccentDetail(icon: Icons.notes, text: '${e.key}: ${e.value}'),
        for (final c in item.citations)
          AccentDetail(
            icon: Icons.bookmark_border,
            text: 'Page ${c.page}${c.section == null ? '' : ' · ${c.section}'}',
          ),
        AccentDetail(icon: Icons.format_quote, text: item.sourceText),
        if (item.disputeNote != null)
          AccentDetail(
            icon: Icons.feedback_outlined,
            text: 'Disputed: ${item.disputeNote}',
          ),
      ],
      actions: [
        if (adminEdits && item.isActive) ...[
          TextButton(
            onPressed: _busy
                ? null
                : () => _correctItem(viewer, item, items, revisions),
            child: const Text('Correct'),
          ),
          TextButton(
            onPressed: _busy
                ? null
                : () => _withReason(
                    viewer,
                    'Withdraw this item',
                    'Reason',
                    'Item withdrawn.',
                    (r) => _service.withdrawItem(
                      organizationId: _org,
                      planId: _plan,
                      versionId: _version,
                      itemId: item.id,
                      reason: r,
                    ),
                  ),
            child: const Text('Withdraw'),
          ),
        ],
        if (officerReviews && item.isActive) ...[
          TextButton(
            onPressed: _busy
                ? null
                : () => _run(
                    viewer,
                    'Item verified.',
                    () => _service.reviewItem(
                      organizationId: _org,
                      planId: _plan,
                      versionId: _version,
                      itemId: item.id,
                      verified: true,
                    ),
                  ),
            child: const Text('Verify'),
          ),
          TextButton(
            onPressed: _busy
                ? null
                : () => _withReason(
                    viewer,
                    'Dispute this item',
                    'What is wrong?',
                    'Item disputed.',
                    (note) => _service.reviewItem(
                      organizationId: _org,
                      planId: _plan,
                      versionId: _version,
                      itemId: item.id,
                      verified: false,
                      note: note,
                    ),
                  ),
            child: const Text('Dispute'),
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
    String actionLabel = 'Save',
  }) async {
    final reason = await promptForText(
      context,
      title: title,
      label: label,
      action: actionLabel,
    );
    if (reason == null) return;
    await _run(viewer, done, () => action(reason));
  }

  Future<void> _upload(
    SafetyPlanViewer viewer,
    List<PlanDocumentRevision> revisions,
  ) async {
    final picked = await pickSourceDocument(context, existing: revisions);
    if (picked == null) return;
    setState(() => _uploadProgress = 0);
    await _run(
      viewer,
      'Document added to this plan version. Extracting it now.',
      () async {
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
      },
    );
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
    final counts =
        '$verified verified · $unverified to verify · $disputed disputed '
        '(${active.length} items)';
    if (status == PlanVersionStatus.draft) {
      return AccentCard(
        key: const ValueKey('officer-verify-not-yet'),
        color: AppColors.warning,
        icon: Icons.hourglass_top,
        title: 'Ready for you to verify?',
        body:
            '$counts. The Admin has not submitted this version yet. Start '
            'the review to verify the items here (the Admin can then no '
            'longer change them; you can return it to the Admin).',
        actions: [
          if (active.isNotEmpty)
            FilledButton.icon(
              key: const ValueKey('officer-start-review'),
              onPressed: _busy
                  ? null
                  : () => _run(
                      viewer,
                      'Review started. Verify the items below.',
                      () => _service.startReview(_org, _plan, _version),
                    ),
              icon: const Icon(Icons.play_arrow),
              label: const Text('Start verifying'),
            ),
        ],
      );
    }
    if (status != PlanVersionStatus.inReview) {
      return AccentCard(
        key: const ValueKey('officer-verify-done'),
        color: AppColors.success,
        icon: Icons.verified,
        title: 'Review ${status.label.toLowerCase()}',
        body: counts,
      );
    }
    return AccentCard(
      key: const ValueKey('officer-verify-card'),
      color: unverified == 0 ? AppColors.success : AppColors.primaryBright,
      icon: Icons.done_all,
      title: unverified == 0
          ? 'Every item is decided. Next: complete the review.'
          : 'Verify the transcribed items',
      body:
          '$counts. Verify or dispute each item below, or verify all the '
          'remaining ones at once.',
      actions: [
        if (unverified > 0)
          FilledButton.icon(
            key: const ValueKey('verify-all-items'),
            onPressed: _busy ? null : () => _verifyAll(viewer),
            icon: const Icon(Icons.done_all),
            label: Text('Verify all $unverified'),
          ),
        if (unverified == 0)
          FilledButton.icon(
            key: const ValueKey('complete-review-items'),
            onPressed: _busy
                ? null
                : () => _run(
                    viewer,
                    'Review completed.',
                    () => _service.completeReview(_org, _plan, _version),
                  ),
            icon: const Icon(Icons.verified),
            label: const Text('Complete the review'),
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
          title: const Text('Verify all remaining items'),
          content: SizedBox(
            width: 460,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  'Every remaining unverified item is marked verified by you. '
                  'Items you entered or corrected are left for someone else; '
                  'disputed items stay disputed.',
                  style: AppTextStyles.bodyMedium,
                ),
                const SizedBox(height: AppSpacing.sm),
                MultiChoiceList<String>(
                  items: const [
                    ChoiceItem(
                      value: 'checked',
                      title:
                          'I checked every item against its cited page of '
                          'the Safety Plan or AHA',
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
              child: const Text('Cancel'),
            ),
            FilledButton(
              key: const ValueKey('confirm-verify-all'),
              onPressed: checked ? () => Navigator.of(context).pop(true) : null,
              child: const Text('Verify all'),
            ),
          ],
        ),
      ),
    );
    if (ok != true) return;
    var message = 'Verified.';
    await _run(viewer, 'Verified.', () async {
      final r = await _service.verifyAll(_org, _plan, _version);
      message = r.skipped == 0
          ? 'Verified ${r.verified}. Next: complete the review.'
          : 'Verified ${r.verified}; ${r.skipped} left '
                '(${r.firstReason ?? 'see the items'}).';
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
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(e.message)));
      }
      return;
    }
    await _run(
      viewer,
      'Baseline published.',
      () => _service.publish(_org, _plan, _version, projectDecision: decision),
    );
  }

  Future<void> _download(
    SafetyPlanViewer viewer,
    PlanDocumentRevision revision,
  ) async {
    await _run(viewer, 'Document downloaded.', () async {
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
    if (result == null) return;
    await _run(
      viewer,
      'Item added.',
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
    if (result == null) return;
    await _run(
      viewer,
      'Correction saved — the item needs verifying again.',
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
    if (result == null) return;
    await _run(
      viewer,
      'Issue raised.',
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
    if (result == null) return;
    await _run(
      viewer,
      'Issue resolved.',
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
