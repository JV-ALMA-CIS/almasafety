import '../../../l10n/l10n.dart';
import '../../../l10n/safety_labels.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../../core/services/firestore_service.dart';
import '../../../core/services/session_controller.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/widgets/accent_card.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../core/widgets/feature_header.dart';
import '../../../core/widgets/live_stream_builder.dart';
import '../data/corrective_action_repository.dart';
import '../data/corrective_action_service.dart';
import '../domain/corrective_action.dart';
import '../domain/corrective_action_status.dart';
import 'corrective_action_status_color.dart';
import 'review_corrective_action_screen.dart';
import 'submit_corrective_action_screen.dart';

/// A worker's own corrective actions — the jobs a supervisor has asked them
/// to do to fix a safety issue (from a hazard, an incident investigation or
/// a meeting). Reviewer roles reach their own work from the org-wide
/// [CorrectiveActionsScreen] instead ("Assigned to you").
///
/// Laid out as a work list:
///
/// - **To do** — open/in progress/overdue, most urgent first, each with
///   **Complete & Submit** (and the reviewer's reason if it was sent back);
/// - **Waiting for review** — submitted, for a supervisor to check;
/// - **Done** — approved.
///
/// Tapping a card opens it: [SubmitCorrectiveActionScreen] while there is
/// work to do, otherwise the read-only details with what was submitted.
class MyCorrectiveActionsScreen extends StatefulWidget {
  const MyCorrectiveActionsScreen({super.key, this.repository, this.service});

  /// Injected in tests.
  final CorrectiveActionRepository? repository;
  final CorrectiveActionService? service;

  @override
  State<MyCorrectiveActionsScreen> createState() =>
      _MyCorrectiveActionsScreenState();
}

class _MyCorrectiveActionsScreenState extends State<MyCorrectiveActionsScreen> {
  late final CorrectiveActionService _service =
      widget.service ?? CorrectiveActionService();

  Future<void> _open(String organizationId, CorrectiveAction action) async {
    final navigator = Navigator.of(context, rootNavigator: true);
    final canSubmit = context
        .read<SessionController>()
        .canSubmitCorrectiveActionWork(organizationId);
    final bool? done;
    // Only open/in-progress work goes to the submit form, and only for an
    // assignee who is still eligible. Everything else — an overdue action
    // (a reviewer must reopen it first), work awaiting review or done, or
    // an assignee no longer eligible (suspended, role changed to Safety
    // Officer, ...) — opens the read-only detail instead (fail closed).
    if (_isSubmittableStatus(action) && canSubmit) {
      done = await navigator.push<bool>(
        MaterialPageRoute(
          builder: (_) => SubmitCorrectiveActionScreen(
            organizationId: organizationId,
            action: action,
            service: _service,
          ),
        ),
      );
    } else {
      final uid = context.read<SessionController>().profile?.uid;
      done = await navigator.push<bool>(
        MaterialPageRoute(
          builder: (_) => ReviewCorrectiveActionScreen(
            organizationId: organizationId,
            action: action,
            assignedToName: context.l10n.incYou,
            siteName: '',
            currentUid: uid,
            service: _service,
            canSubmit: canSubmit,
          ),
        ),
      );
    }
    if (done == true && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(context.l10n.incSubmittedForReview)),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final session = context.watch<SessionController>();
    final organizationId = session.activeOrganizationId;
    final uid = session.profile?.uid;

    if (organizationId == null || uid == null) {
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
        widget.repository ??
        CorrectiveActionRepository(
          firestoreService: FirestoreService(),
          organizationId: organizationId,
        );
    final canSubmitWork = session.canSubmitCorrectiveActionWork(organizationId);

    return LiveStreamBuilder<List<CorrectiveAction>>(
      streamKey: (organizationId, uid),
      stream: () => repository.watchForAssignee(uid),
      builder: (context, snapshot) {
        final actions = snapshot.data ?? const <CorrectiveAction>[];
        final isLoading =
            snapshot.connectionState == ConnectionState.waiting &&
            snapshot.data == null;

        final toDo = actions.where(_isToDo).toList()
          ..sort((a, b) => a.dueDate.compareTo(b.dueDate));
        final waiting = actions
            .where((a) => a.status == CorrectiveActionStatus.submittedForReview)
            .toList();
        final done = actions.where((a) => a.isCompleted).toList()
          ..sort(
            (a, b) => (b.completedAt ?? b.dueDate).compareTo(
              a.completedAt ?? a.dueDate,
            ),
          );

        Widget section(
          String title,
          IconData icon,
          Color color,
          List<CorrectiveAction> list,
        ) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SizedBox(height: AppSpacing.md),
            FeatureSectionTitle(
              title: title,
              icon: icon,
              color: color,
              count: list.length,
            ),
            const SizedBox(height: AppSpacing.sm),
            for (final action in list) ...[
              _MyActionCard(
                action: action,
                canSubmitWork: canSubmitWork,
                onOpen: () => _open(organizationId, action),
              ),
              const SizedBox(height: AppSpacing.sm),
            ],
          ],
        );

        return ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(AppSpacing.md),
          children: [
            FeatureHeader(
              title: l10n.caMyTitle,
              subtitle: l10n.caMySubtitle,
              icon: Icons.build_circle,
              color: AppColors.correctiveActions,
              chips: [
                FeatureChip(
                  icon: Icons.pending_actions,
                  label: l10n.caToDoCount(toDo.length),
                ),
                FeatureChip(
                  icon: Icons.hourglass_top,
                  label: l10n.caInReviewCount(waiting.length),
                ),
                FeatureChip(
                  icon: Icons.task_alt,
                  label: l10n.caDoneCount(done.length),
                ),
              ],
            ),
            if (isLoading)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: AppSpacing.xl),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (snapshot.hasError)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: AppSpacing.xl),
                child: EmptyState(
                  icon: Icons.cloud_off,
                  title: l10n.caMyLoadFailed,
                ),
              )
            else if (actions.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: AppSpacing.xl),
                child: EmptyState(
                  icon: Icons.task_alt,
                  title: l10n.caNothingAssigned,
                ),
              )
            else ...[
              if (toDo.isNotEmpty)
                section(
                  l10n.caSectionToDo,
                  Icons.pending_actions,
                  AppColors.correctiveActions,
                  toDo,
                ),
              if (waiting.isNotEmpty)
                section(
                  l10n.caSectionWaiting,
                  Icons.hourglass_top,
                  AppColors.analytics,
                  waiting,
                ),
              if (done.isNotEmpty)
                section(
                  l10n.caSectionDone,
                  Icons.task_alt,
                  AppColors.success,
                  done,
                ),
            ],
          ],
        );
      },
    );
  }
}

/// Open, in progress or overdue — work the assignee still has to do.
bool _isToDo(CorrectiveAction action) =>
    action.status == CorrectiveActionStatus.open ||
    action.status == CorrectiveActionStatus.inProgress ||
    action.status == CorrectiveActionStatus.overdue;

/// Open or in progress — the only statuses `submitCorrectiveActionForReview`
/// accepts. Excludes [CorrectiveActionStatus.overdue], which is still listed
/// under To do ([_isToDo]) but must be reopened by a reviewer first.
bool _isSubmittableStatus(CorrectiveAction action) =>
    action.status == CorrectiveActionStatus.open ||
    action.status == CorrectiveActionStatus.inProgress;

class _MyActionCard extends StatelessWidget {
  const _MyActionCard({
    required this.action,
    required this.onOpen,
    this.canSubmitWork = false,
  });

  final CorrectiveAction action;
  final VoidCallback onOpen;

  /// The viewer is STILL eligible to submit remediation work
  /// (`SessionController.canSubmitCorrectiveActionWork`); false hides
  /// **Complete & Submit** (fail closed).
  final bool canSubmitWork;

  /// Open or in progress — evidence could be submitted on it.
  bool get _isSubmittable => _isSubmittableStatus(action);

  bool get _canSubmit => canSubmitWork && _isSubmittable;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final color = correctiveActionStatusColor(action.status);
    final today = DateUtils.dateOnly(DateTime.now());
    final isLate =
        !action.isCompleted &&
        action.status != CorrectiveActionStatus.submittedForReview &&
        DateUtils.dateOnly(action.dueDate).isBefore(today);
    final sentBack = _isSubmittable && action.reviewFeedback != null;

    return AccentCard(
      color: color,
      icon: correctiveActionStatusIcon(action.status),
      title: action.title,
      onTap: onOpen,
      dimmed: action.isCompleted,
      badges: [
        AccentBadge(
          label: localizedCorrectiveActionStatus(l10n, action.status),
          color: color,
        ),
        if (sentBack)
          AccentBadge(label: l10n.caSentBack, color: AppColors.hazards),
        if (isLate) AccentBadge(label: l10n.caLate, color: AppColors.danger),
      ],
      body: action.description,
      details: [
        AccentDetail(
          icon: action.incidentId != null
              ? Icons.personal_injury_outlined
              : action.hazardId != null
              ? Icons.warning_amber_outlined
              : Icons.groups_outlined,
          text: action.incidentId != null
              ? l10n.caFromIncident
              : action.hazardId != null
              ? l10n.caFromHazard
              : l10n.caFromMeeting,
        ),
        AccentDetail(
          icon: Icons.event,
          text: action.isCompleted
              ? l10n.caCompletedOn(
                  _formatDate(action.completedAt ?? action.dueDate),
                )
              : l10n.caDueChip(_formatDate(action.dueDate)),
        ),
        AccentDetail(
          icon: Icons.person_outline,
          text: l10n.caAskedBy(action.assignedByName ?? l10n.caASupervisor),
        ),
        if (action.requiredEvidence.isNotEmpty && !action.isCompleted)
          AccentDetail(
            icon: Icons.verified,
            text: l10n.caEvidenceLine(
              action.requiredEvidence
                  .map((k) => localizedEvidenceKind(l10n, k))
                  .join(' + '),
            ),
          ),
        if (sentBack)
          AccentDetail(
            icon: Icons.reply,
            text: l10n.caReviewerLine(action.reviewFeedback!),
          ),
        if (action.status == CorrectiveActionStatus.submittedForReview)
          AccentDetail(
            icon: Icons.hourglass_top,
            text: l10n.caWaitingSupervisor,
          ),
        if (action.status == CorrectiveActionStatus.overdue)
          AccentDetail(icon: Icons.info_outline, text: l10n.caMarkedOverdue),
      ],
      actions: [
        if (_canSubmit)
          AccentButton(
            label: l10n.incCompleteSubmit,
            icon: Icons.task_alt,
            color: AppColors.correctiveActions,
            onPressed: onOpen,
          ),
      ],
    );
  }
}

String _formatDate(DateTime date) {
  String two(int v) => v.toString().padLeft(2, '0');
  return '${date.year}-${two(date.month)}-${two(date.day)}';
}
