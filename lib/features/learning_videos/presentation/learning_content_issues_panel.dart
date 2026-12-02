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
      const Text('Learning-content issues', style: AppTextStyles.titleLarge),
      const SizedBox(height: AppSpacing.sm),
      FutureBuilder(
        future: _data,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            final e = snapshot.error;
            return Text(
              e is AppException ? e.message : 'Could not load the issues.',
            );
          }
          final data = snapshot.data;
          if (data == null) return const LinearProgressIndicator();
          if (data.issues.isEmpty) {
            return const Text(
              'No learning-content issues.',
              style: AppTextStyles.bodyMedium,
            );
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
                        label: findingCategoryLabel(
                          'learningContent',
                          i.category,
                        ),
                        color: AppColors.videos,
                      ),
                      AccentBadge(
                        label: i.severity == 'blocking'
                            ? 'Blocking'
                            : 'Advisory',
                        color: i.severity == 'blocking'
                            ? AppColors.stop
                            : AppColors.warning,
                      ),
                      AccentBadge(
                        label: i.open
                            ? 'Open — a Safety Officer closes it'
                            : 'Closed',
                        color: i.open ? AppColors.warning : AppColors.success,
                      ),
                    ],
                    details: [
                      if (i.videoTitle != null)
                        AccentDetail(
                          icon: Icons.video_library,
                          text: 'Video: ${i.videoTitle}',
                        ),
                      for (final r in i.responses)
                        AccentDetail(
                          icon: Icons.reply,
                          text: 'Admin: ${r.text}',
                        ),
                      if (i.closeNote != null)
                        AccentDetail(
                          icon: Icons.check,
                          text: 'Closed by the Safety Officer: ${i.closeNote}',
                        ),
                    ],
                    actions: [
                      if (data.canRespond && i.open)
                        TextButton(
                          onPressed: () async {
                            final text = await promptForText(
                              context,
                              title: 'Respond to the content issue',
                              label: 'What will be done',
                              action: 'Send',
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
                              if (mounted) _toast(e.message);
                            }
                          },
                          child: const Text('Respond'),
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
