import '../../../l10n/safety_labels.dart';
import '../../../l10n/l10n.dart';
import 'package:flutter/material.dart';

import '../../../core/errors/app_exception.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/widgets/accent_card.dart';
import '../../safety_plans/presentation/safety_plan_dialogs.dart';
import '../../work_schedule/data/safety_review_service.dart';
import '../../work_schedule/domain/safety_review_models.dart';

/// P1 — learning-content issues raised by Safety Officers during the weekly
/// safety review, as the Admin sees them: CONTENT ONLY (activity, video,
/// category, text, responses, status) — never the schedule, crews or
/// people. The Admin responds (D5); only a Safety Officer closes. Safety
/// Officers see the same list read-only here.
class LearningContentIssuesPanel extends StatefulWidget {
  const LearningContentIssuesPanel({
    super.key,
    required this.organizationId,
    this.service,
  });

  final String organizationId;
  final SafetyReviewService? service;

  @override
  State<LearningContentIssuesPanel> createState() =>
      _LearningContentIssuesPanelState();
}

class _LearningContentIssuesPanelState
    extends State<LearningContentIssuesPanel> {
  late final SafetyReviewService _service =
      widget.service ?? SafetyReviewService();
  late Future<({List<LearningContentIssue> issues, bool canRespond})> _data =
      _service.contentIssues(widget.organizationId);

  void _toast(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(context.l10n.ciTitle, style: AppTextStyles.titleLarge),
      const SizedBox(height: AppSpacing.sm),
      FutureBuilder(
        future: _data,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            final e = snapshot.error;
            return Text(
              e is AppException
                  ? localizedError(context.l10n, e)
                  : context.l10n.ciLoadFailed,
            );
          }
          final data = snapshot.data;
          if (data == null) return const LinearProgressIndicator();
          if (data.issues.isEmpty) {
            return Text(context.l10n.ciEmpty, style: AppTextStyles.bodyMedium);
          }
          return Column(
            children: [
              for (final i in data.issues)
                Padding(
                  padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                  child: AccentCard(
                    color: i.open ? AppColors.warning : AppColors.success,
                    icon: Icons.ondemand_video,
                    title: i.activityName,
                    dimmed: !i.open,
                    body: i.text,
                    badges: [
                      AccentBadge(
                        label: localizedFindingCategory(
                          context.l10n,
                          'learningContent',
                          i.category,
                        ),
                        color: AppColors.videos,
                      ),
                      AccentBadge(
                        label: i.severity == 'blocking'
                            ? context.l10n.srBlocking
                            : context.l10n.srAdvisory,
                        color: i.severity == 'blocking'
                            ? AppColors.stop
                            : AppColors.warning,
                      ),
                      AccentBadge(
                        label: i.open
                            ? context.l10n.ciOpen
                            : context.l10n.srClosed,
                        color: i.open ? AppColors.warning : AppColors.success,
                      ),
                    ],
                    details: [
                      if (i.videoTitle != null)
                        AccentDetail(
                          icon: Icons.video_library,
                          text: context.l10n.ciVideo('${i.videoTitle}'),
                        ),
                      for (final r in i.responses)
                        AccentDetail(
                          icon: Icons.reply,
                          text: context.l10n.ciAdmin(r.text),
                        ),
                      if (i.closeNote != null)
                        AccentDetail(
                          icon: Icons.check,
                          text: context.l10n.ciClosedBy('${i.closeNote}'),
                        ),
                    ],
                    actions: [
                      if (data.canRespond && i.open)
                        TextButton(
                          onPressed: () async {
                            final l10n = context.l10n;
                            final text = await promptForText(
                              context,
                              title: l10n.ciRespondTitle,
                              label: l10n.ciWhatDone,
                              action: l10n.srSend,
                            );
                            if (text == null) return;
                            try {
                              await _service.respondToContentIssue(
                                widget.organizationId,
                                i.issueId,
                                text,
                              );
                              if (!mounted) return;
                              setState(
                                () => _data = _service.contentIssues(
                                  widget.organizationId,
                                ),
                              );
                            } on AppException catch (e) {
                              if (mounted) _toast(localizedError(l10n, e));
                            }
                          },
                          child: Text(context.l10n.ciRespond),
                        ),
                    ],
                  ),
                ),
            ],
          );
        },
      ),
    ],
  );
}
