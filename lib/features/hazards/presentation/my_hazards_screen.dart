import '../../../l10n/l10n.dart';
import '../../../l10n/safety_labels.dart';
import 'package:flutter/material.dart';
import '../../corrective_actions/presentation/report_progress.dart';
import '../../safety_reporting/presentation/report_safety_issue_screen.dart';
import '../domain/hazard_category.dart';
import '../../corrective_actions/domain/corrective_action_status.dart';
import '../../corrective_actions/domain/corrective_action.dart';
import '../../corrective_actions/data/corrective_action_repository.dart';
import '../../../core/widgets/live_stream_builder.dart';
import 'package:provider/provider.dart';
import '../../../core/services/firestore_service.dart';
import '../../../core/services/session_controller.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../data/hazard_repository.dart';
import '../domain/hazard.dart';
import '../domain/hazard_kind.dart';
import '../domain/hazard_status.dart';
import 'report_hazard_screen.dart';
import '../../../core/widgets/accent_card.dart';
import '../../../core/widgets/feature_header.dart';
import 'hazard_style.dart';

/// The signed-in worker's own hazard reports — "what have I reported, and
/// what happened to it" — the natural landing view after
/// [ReportHazardScreen], and where a worker returns to check status without
/// needing reviewer-level visibility into every hazard on the site.
///
/// Read-only: this screen has no acknowledge/link/close actions — those
/// belong to an authorized reviewer's own view, out of scope for this
/// worker-facing stage (mirrors [AdminDailySafetyMeetingsScreen] being a
/// separate screen from the foreman's own [DailySafetyMeetingScreen]).
class MyHazardsScreen extends StatelessWidget {
  const MyHazardsScreen({
    super.key,
    this.hazardRepository,
    this.correctiveActionRepository,
  });

  /// Injected in tests — loads what is being done about each report.
  final CorrectiveActionRepository? correctiveActionRepository;

  /// Injected in tests. Production builds pass nothing and the state
  /// constructs the real dependency scoped to the signed-in user's
  /// organization.
  final HazardRepository? hazardRepository;

  @override
  Widget build(BuildContext context) {
    final sessionController = context.watch<SessionController>();
    final profile = sessionController.profile;
    final organizationId = sessionController.activeOrganizationId;
    final workerUid = profile?.uid;

    final l10n = context.l10n;
    if (organizationId == null || workerUid == null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Text(
            l10n.dashNoOrganization,
            style: AppTextStyles.bodyMedium,
            textAlign: TextAlign.center,
          ),
        ),
      );
    }

    final repository =
        hazardRepository ??
        HazardRepository(
          firestoreService: FirestoreService(),
          organizationId: organizationId,
        );
    final actionRepository =
        correctiveActionRepository ??
        CorrectiveActionRepository(
          firestoreService: FirestoreService(),
          organizationId: organizationId,
        );

    return Scaffold(
      body: LiveStreamBuilder<List<Hazard>>(
        streamKey: (organizationId, workerUid),
        stream: () => repository.watchReportedBy(workerUid),
        builder: (context, snapshot) {
          final hazards = snapshot.data ?? const <Hazard>[];
          final isLoading = snapshot.connectionState == ConnectionState.waiting;
          final hasError = snapshot.hasError;

          return ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.all(AppSpacing.md),
            children: [
              FeatureHeader(
                title: l10n.hzMyTitle,
                subtitle: l10n.hzMySubtitle,
                icon: Icons.warning_amber,
                color: AppColors.hazards,
                chips: [
                  FeatureChip(
                    icon: Icons.report,
                    label: l10n.hzOpenCount(
                      hazards
                          .where((h) => h.status != HazardStatus.closed)
                          .length,
                    ),
                  ),
                  FeatureChip(
                    icon: Icons.check_circle,
                    label: l10n.hzClosedCount(
                      hazards
                          .where((h) => h.status == HazardStatus.closed)
                          .length,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.lg),
              if (isLoading && hazards.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: AppSpacing.xl),
                  child: Center(child: CircularProgressIndicator()),
                ),
              if (hasError)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: AppSpacing.xl),
                  child: Text(
                    l10n.hzMyLoadFailed,
                    style: AppTextStyles.bodyMedium,
                    textAlign: TextAlign.center,
                  ),
                ),
              if (!isLoading && !hasError && hazards.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: AppSpacing.xl),
                  child: Text(
                    l10n.hzMyEmpty,
                    style: AppTextStyles.bodyMedium,
                    textAlign: TextAlign.center,
                  ),
                ),
              for (final hazard in hazards) ...[
                _HazardTile(hazard: hazard, actions: actionRepository),
                const SizedBox(height: AppSpacing.sm),
              ],
            ],
          );
        },
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => Navigator.of(context, rootNavigator: true).push(
          MaterialPageRoute(builder: (_) => const ReportSafetyIssueScreen()),
        ),
        icon: const Icon(Icons.campaign),
        label: Text(l10n.navReportSafetyIssue),
      ),
    );
  }
}

class _HazardTile extends StatelessWidget {
  const _HazardTile({required this.hazard, required this.actions});

  final Hazard hazard;
  final CorrectiveActionRepository actions;

  @override
  Widget build(BuildContext context) {
    final category = hazard.category;
    final actionId = hazard.correctiveActionId;
    Widget withCard(CorrectiveAction? action) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _card(context, category, action),
        const SizedBox(height: 6),
        _HazardOutcome(hazard: hazard, actions: actions),
      ],
    );
    if (actionId == null) return withCard(null);
    // The badge follows the fix ("Being fixed", "Awaiting review"…).
    return LiveStreamBuilder<CorrectiveAction?>(
      streamKey: (actions.organizationId, actionId),
      stream: () => actions.watchById(actionId),
      builder: (context, snapshot) => withCard(snapshot.data),
    );
  }

  Widget _card(
    BuildContext context,
    HazardCategory category,
    CorrectiveAction? action,
  ) {
    final l10n = context.l10n;
    final progress = ReportProgress.forHazard(hazard, action);
    return AccentCard(
      color: category.color,
      icon: category.icon,
      title: localizedHazardCategory(l10n, category),
      dimmed: hazard.status == HazardStatus.closed,
      trailing: Text(category.emoji, style: const TextStyle(fontSize: 26)),
      badges: [
        if (hazard.kind == HazardKind.nearMiss)
          AccentBadge(
            label: localizedHazardKind(l10n, hazard.kind),
            color: hazard.kind.color,
          ),
        AccentBadge(
          label: localizedReportProgress(l10n, progress),
          color: progress.color,
        ),
      ],
      body: hazard.description,
      details: [
        if (hazard.location != null)
          AccentDetail(icon: Icons.place, text: hazard.location!),
        if (hazard.photoUrl != null)
          AccentDetail(
            icon: Icons.photo_camera,
            text: l10n.commonPhotoAttached,
          ),
      ],
    );
  }
}

/// What happened to the worker's report — so the person who spotted a
/// hazard sees it was taken seriously and what was done about it, and
/// keeps reporting. Shown under each of their reports:
///
/// - waiting for / seen by a supervisor,
/// - "Being fixed: [the corrective action]" with its progress,
/// - "Fixed" with the assignee's own account of the fix and their photo,
/// - or closed with no work needed.
class _HazardOutcome extends StatelessWidget {
  const _HazardOutcome({required this.hazard, required this.actions});

  final Hazard hazard;
  final CorrectiveActionRepository actions;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final actionId = hazard.correctiveActionId;
    if (actionId == null) {
      return switch (hazard.status) {
        HazardStatus.closed => _OutcomeBox(
          icon: Icons.check_circle,
          color: AppColors.success,
          title: l10n.hazardStatusClosed,
          text: l10n.hzOutcomeClosedText,
        ),
        HazardStatus.acknowledged => _OutcomeBox(
          icon: Icons.visibility,
          color: AppColors.meetings,
          title: l10n.hzOutcomeSeenTitle,
          text: l10n.hzOutcomeSeenText,
        ),
        _ => _OutcomeBox(
          icon: Icons.hourglass_top,
          color: AppColors.textSecondary,
          title: l10n.hazardStatusReported,
          text: l10n.hzOutcomeReportedText,
        ),
      };
    }
    return LiveStreamBuilder<CorrectiveAction?>(
      streamKey: (actions.organizationId, actionId),
      stream: () => actions.watchById(actionId),
      builder: (context, snapshot) {
        final action = snapshot.data;
        if (action == null) {
          return _OutcomeBox(
            icon: Icons.build_circle,
            color: AppColors.correctiveActions,
            title: l10n.progressBeingFixed,
            text: l10n.hzOutcomeRaised,
          );
        }
        if (action.status == CorrectiveActionStatus.completed) {
          return _OutcomeBox(
            icon: Icons.check_circle,
            color: AppColors.success,
            title: l10n.hzOutcomeFixedTitle(action.title),
            text: [
              if (action.completionNote != null) action.completionNote!,
              l10n.hzOutcomeFixedThanks,
            ].join('\n'),
            photoUrl: action.evidencePhotos.firstOrNull?.downloadUrl,
          );
        }
        return _OutcomeBox(
          icon: Icons.build_circle,
          color: AppColors.correctiveActions,
          title: l10n.hzOutcomeBeingFixedTitle(action.title),
          text: action.status == CorrectiveActionStatus.submittedForReview
              ? l10n.hzOutcomeChecking
              : l10n.hzOutcomeAssigned(
                  action.assignedToName ?? l10n.commonATeamMember,
                  _formatDate(action.dueDate),
                ),
        );
      },
    );
  }
}

class _OutcomeBox extends StatelessWidget {
  const _OutcomeBox({
    required this.icon,
    required this.color,
    required this.title,
    required this.text,
    this.photoUrl,
  });

  final IconData icon;
  final Color color;
  final String title;
  final String text;
  final String? photoUrl;

  @override
  Widget build(BuildContext context) {
    final brightness = Theme.of(context).brightness;
    return Container(
      margin: const EdgeInsets.only(left: AppSpacing.md),
      padding: const EdgeInsets.all(AppSpacing.sm + 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.45)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: AppColors.readable(color, brightness)),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: AppTextStyles.bodyLarge.copyWith(
                    fontWeight: FontWeight.w700,
                    color: AppColors.readable(color, brightness),
                  ),
                ),
                Text(text, style: AppTextStyles.bodyMedium),
              ],
            ),
          ),
          if (photoUrl != null) ...[
            const SizedBox(width: AppSpacing.sm),
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: Image.network(
                photoUrl!,
                width: 64,
                height: 64,
                fit: BoxFit.cover,
                errorBuilder: (context, error, stackTrace) =>
                    const SizedBox.shrink(),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

String _formatDate(DateTime date) {
  String two(int v) => v.toString().padLeft(2, '0');
  return '${date.year}-${two(date.month)}-${two(date.day)}';
}
