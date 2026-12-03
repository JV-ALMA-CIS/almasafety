import 'package:flutter/material.dart';
import 'package:printing/printing.dart';

import '../../../core/errors/app_exception.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/widgets/accent_card.dart';
import '../../../core/widgets/async_error_view.dart';
import '../data/safety_plan_repository.dart';
import '../data/safety_plan_service.dart';
import '../domain/safety_plan_models.dart';

/// What a stored revision is now, from the version it was uploaded into.
/// Uploading never approves anything: a document is only "adopted" once
/// the version citing it is verified by the Safety Officer and published.
({String label, Color color}) revisionStatus(
  PlanDocumentRevision revision,
  List<PlanVersion> versions,
) {
  final version = versions
      .where((v) => v.id == revision.planVersionId)
      .firstOrNull;
  if (version == null) {
    return (label: 'Uploaded', color: AppColors.textSecondary);
  }
  final n = version.versionNumber;
  if (!version.documentRevisionIds.contains(revision.revisionId)) {
    return (
      label: 'Replaced by a later revision',
      color: AppColors.textSecondary,
    );
  }
  return switch (version.status) {
    PlanVersionStatus.draft => (
      label: 'Uploaded — being transcribed (draft v$n)',
      color: AppColors.warning,
    ),
    PlanVersionStatus.inReview => (
      label: 'Under Safety Officer review (v$n)',
      color: AppColors.primaryBright,
    ),
    PlanVersionStatus.reviewed => (
      label: 'Reviewed — awaiting publication (v$n)',
      color: AppColors.primaryBright,
    ),
    PlanVersionStatus.published => (
      label: 'Adopted — published baseline v$n',
      color: AppColors.success,
    ),
    PlanVersionStatus.superseded => (
      label: 'Superseded (was baseline v$n)',
      color: AppColors.textSecondary,
    ),
    PlanVersionStatus.withdrawn => (
      label: 'Withdrawn (v$n)',
      color: AppColors.textSecondary,
    ),
  };
}

String _date(DateTime? d) {
  if (d == null) return 'date pending';
  final l = d.toLocal();
  String two(int v) => v.toString().padLeft(2, '0');
  return '${l.year}-${two(l.month)}-${two(l.day)} '
      '${two(l.hour)}:${two(l.minute)}';
}

/// Every source document of a plan — Safety Plan, AHA, approval evidence
/// and the rest — each with its full revision history (date, uploader,
/// status) and a download. Previous revisions are never hidden.
class PlanDocumentsPanel extends StatefulWidget {
  const PlanDocumentsPanel({
    super.key,
    required this.organizationId,
    required this.planId,
    required this.versions,
    required this.repository,
    required this.service,
    this.compact = false,
    this.uploadHint,
    this.onUpload,
  });

  final String organizationId;
  final String planId;
  final List<PlanVersion> versions;
  final SafetyPlanRepository repository;
  final SafetyPlanService service;
  final bool compact;

  /// How a new document or revision is added now (Admin only).
  final String? uploadHint;

  /// Opens the place to upload (the open draft), when there is one.
  final VoidCallback? onUpload;

  @override
  State<PlanDocumentsPanel> createState() => _PlanDocumentsPanelState();
}

class _PlanDocumentsPanelState extends State<PlanDocumentsPanel> {
  late Future<List<PlanDocumentRevision>> _revisions = widget.repository
      .loadRevisions(widget.planId);

  Future<void> _download(PlanDocumentRevision r) async {
    try {
      final bytes = await widget.service.readDocument(
        organizationId: widget.organizationId,
        planId: widget.planId,
        documentId: r.documentId,
        revisionId: r.revisionId,
      );
      await Printing.sharePdf(bytes: bytes, filename: r.fileName);
    } on AppException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(e.message)));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!widget.compact) ...[
          const Text('Documents', style: AppTextStyles.titleLarge),
          const SizedBox(height: AppSpacing.xs),
          const Text(
            'Documents are grouped by type within this plan. Add an AHA to the '
            'existing plan version; do not upload it as a new Safety Plan.',
            style: AppTextStyles.bodyMedium,
          ),
        ],
        if (widget.uploadHint != null || widget.onUpload != null) ...[
          const SizedBox(height: AppSpacing.sm),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.xs,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (widget.onUpload != null)
                ElevatedButton.icon(
                  key: const ValueKey('upload-documents'),
                  onPressed: widget.onUpload,
                  icon: const Icon(Icons.upload_file),
                  label: const Text('Add AHA document'),
                ),
              if (widget.uploadHint != null)
                Text(widget.uploadHint!, style: AppTextStyles.bodyMedium),
            ],
          ),
        ],
        const SizedBox(height: AppSpacing.sm),
        FutureBuilder<List<PlanDocumentRevision>>(
          future: _revisions,
          builder: (context, snapshot) {
            if (snapshot.hasError) {
              return AsyncErrorView(
                error: snapshot.error,
                compact: true,
                onRetry: () => setState(() {
                  _revisions = widget.repository.loadRevisions(widget.planId);
                }),
              );
            }
            final all = snapshot.data;
            if (all == null) return const LinearProgressIndicator();
            if (all.isEmpty) {
              return const Text(
                'No document uploaded yet.',
                key: ValueKey('no-documents'),
                style: AppTextStyles.bodyMedium,
              );
            }
            final byDocument = <String, List<PlanDocumentRevision>>{};
            for (final r in all) {
              byDocument.putIfAbsent(r.documentId, () => []).add(r);
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final role in documentRoleOrder)
                  if (byDocument.values.any((d) => d.first.role == role)) ...[
                    Padding(
                      padding: const EdgeInsets.only(
                        top: AppSpacing.sm,
                        bottom: AppSpacing.xs,
                      ),
                      child: Text(
                        documentRoleLabel(role),
                        key: ValueKey('documents-$role'),
                        style: AppTextStyles.label,
                      ),
                    ),
                    for (final revisions in byDocument.values.where(
                      (d) => d.first.role == role,
                    ))
                      _document(
                        revisions..sort(
                          (a, b) =>
                              b.revisionNumber.compareTo(a.revisionNumber),
                        ),
                      ),
                  ],
              ],
            );
          },
        ),
      ],
    );
  }

  Widget _document(List<PlanDocumentRevision> revisions) {
    final latest = revisions.first;
    final status = revisionStatus(latest, widget.versions);
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
      child: AccentCard(
        key: ValueKey('document-${latest.documentId}'),
        color: status.color,
        icon: latest.role == 'aha'
            ? Icons.health_and_safety
            : Icons.description,
        title: latest.title,
        badges: [
          AccentBadge(
            label: 'Rev ${latest.revisionNumber}',
            color: status.color,
          ),
          AccentBadge(label: status.label, color: status.color),
        ],
        details: [
          for (final r in revisions)
            AccentDetail(
              icon: r == latest ? Icons.star : Icons.history,
              text:
                  'Rev ${r.revisionNumber} · ${r.fileName} · '
                  '${_date(r.uploadedAt)} · '
                  '${r.uploadedByName ?? 'Admin'} · '
                  '${revisionStatus(r, widget.versions).label}',
            ),
        ],
        actions: [
          for (final r in revisions)
            TextButton.icon(
              key: ValueKey('download-${r.revisionId}'),
              onPressed: () => _download(r),
              icon: const Icon(Icons.download),
              label: Text('Rev ${r.revisionNumber}'),
            ),
        ],
      ),
    );
  }
}
