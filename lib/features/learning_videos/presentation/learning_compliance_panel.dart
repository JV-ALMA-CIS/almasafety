import 'package:flutter/material.dart';

import '../../../core/errors/app_exception.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/widgets/accent_card.dart';
import '../../../core/widgets/choice_list.dart';
import '../../safety_plans/presentation/safety_plan_dialogs.dart';
import '../../work_schedule/data/safety_review_service.dart';
import '../data/video_service.dart';
import '../domain/video_models.dart';

/// R4 (Area E) — cross-site learning compliance for the Safety Officer
/// (and, read-only, the Site Manager): per activity and per person, video
/// completion told apart from in-person briefing, language gaps, concerns
/// and P1 learning-content issues. A Safety Officer raises a P1
/// learning-content finding through the existing review route. Nothing
/// here schedules, approves or publishes anything.
class LearningCompliancePanel extends StatefulWidget {
  const LearningCompliancePanel({
    super.key,
    required this.organizationId,
    this.service,
    this.reviewService,
  });

  final String organizationId;
  final VideoService? service;
  final SafetyReviewService? reviewService;

  @override
  State<LearningCompliancePanel> createState() =>
      _LearningCompliancePanelState();
}

class _LearningCompliancePanelState extends State<LearningCompliancePanel> {
  late final VideoService _service = widget.service ?? VideoService();
  late final SafetyReviewService _review =
      widget.reviewService ?? SafetyReviewService();
  late Future<LearningCompliance> _data = _service.compliance(
    widget.organizationId,
  );
  String _view = 'activity';

  void _toast(String t) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t)));

  Future<void> _raise(ComplianceActivity a) async {
    final text = await promptForText(
      context,
      title: 'Raise a learning-content finding',
      label: 'What is unsuitable or missing in "${a.activityName}"?',
      action: 'Raise',
    );
    if (text == null) return;
    try {
      await _review.raiseFinding(
        organizationId: widget.organizationId,
        scheduleId: a.nextScheduleId!,
        entryId: a.nextEntryId!,
        kind: 'learningContent',
        category: a.videoId == null ? 'videoMissing' : 'videoUnsuitable',
        severity: 'advisory',
        text: text,
        videoId: a.videoId,
      );
      if (mounted) _toast('Finding raised. The Admin responds to it.');
    } on AppException catch (e) {
      if (mounted) _toast(e.message);
    }
    if (mounted) {
      setState(() => _data = _service.compliance(widget.organizationId));
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<LearningCompliance>(
    future: _data,
    builder: (context, snapshot) {
      if (snapshot.hasError) {
        final e = snapshot.error;
        return Text(
          e is AppException ? e.message : 'Could not load compliance.',
        );
      }
      final c = snapshot.data;
      if (c == null) return const LinearProgressIndicator();
      final total = c.sites.fold<ComplianceCounts>(
        const ComplianceCounts(),
        (t, s) => ComplianceCounts(
          outstanding: t.outstanding + s.counts.outstanding,
          completedByVideo: t.completedByVideo + s.counts.completedByVideo,
          completedInPerson: t.completedInPerson + s.counts.completedInPerson,
          inPersonVideoStillDue:
              t.inPersonVideoStillDue + s.counts.inPersonVideoStillDue,
        ),
      );
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text('Learning compliance', style: AppTextStyles.titleLarge),
          const SizedBox(height: AppSpacing.sm),
          AccentCard(
            key: const ValueKey('compliance-summary'),
            color: total.outstanding == 0
                ? AppColors.success
                : AppColors.warning,
            icon: Icons.fact_check,
            title: 'All sites',
            details: [
              AccentDetail(
                icon: Icons.ondemand_video,
                text: '${total.completedByVideo} completed by video',
              ),
              AccentDetail(
                icon: Icons.record_voice_over,
                text:
                    '${total.completedInPerson} briefed in person '
                    '(${total.inPersonVideoStillDue} with the video still '
                    'due)',
              ),
              AccentDetail(
                icon: Icons.pending_actions,
                text: '${total.outstanding} outstanding',
              ),
              AccentDetail(
                icon: Icons.translate,
                text:
                    '${c.activitiesMissingALanguage} activities missing a '
                    'language · ${c.openLanguageConcerns} open language '
                    'concerns',
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          ChoiceList<String>(
            label: 'View by',
            items: const [
              ChoiceItem(value: 'activity', title: 'Activity'),
              ChoiceItem(value: 'worker', title: 'Person'),
            ],
            selected: _view,
            onChanged: (v) => setState(() => _view = v ?? 'activity'),
          ),
          const SizedBox(height: AppSpacing.sm),
          if (_view == 'activity')
            for (final a in c.activities) _activity(c, a)
          else
            for (final w in c.workers) _worker(w),
        ],
      );
    },
  );

  Widget _activity(LearningCompliance c, ComplianceActivity a) => Padding(
    padding: const EdgeInsets.only(bottom: AppSpacing.sm),
    child: AccentCard(
      color: !a.onCurrentBaseline
          ? AppColors.textSecondary
          : a.counts.outstanding > 0
          ? AppColors.warning
          : AppColors.success,
      icon: Icons.construction,
      title: '${a.activityName} · ${a.siteName}',
      dimmed: !a.onCurrentBaseline,
      badges: [
        if (!a.onCurrentBaseline)
          const AccentBadge(
            label: 'Earlier Safety Plan',
            color: AppColors.textSecondary,
          ),
        if (a.missingLanguages.isNotEmpty)
          AccentBadge(
            label:
                'No ${a.missingLanguages.map((l) => videoLanguageNames[l] ?? l).join(', ')}',
            color: AppColors.hazards,
          ),
        if (a.videoId == null)
          const AccentBadge(label: 'No video', color: AppColors.hazards),
        if (a.openP1Issues > 0)
          AccentBadge(
            label: '${a.openP1Issues} open P1 issue(s)',
            color: AppColors.stop,
          ),
      ],
      details: [
        AccentDetail(
          icon: Icons.ondemand_video,
          text:
              'Video: ${a.counts.completedByVideo} · In person: '
              '${a.counts.completedInPerson} · Outstanding: '
              '${a.counts.outstanding}',
        ),
        if (a.counts.inPersonVideoStillDue > 0)
          AccentDetail(
            icon: Icons.history_toggle_off,
            text:
                '${a.counts.inPersonVideoStillDue} briefed in person; the '
                'video is still due (not blocking)',
          ),
        if (a.unsuitableConcerns + a.languageConcerns > 0)
          AccentDetail(
            icon: Icons.forum,
            text:
                '${a.unsuitableConcerns} content concern(s) · '
                '${a.languageConcerns} language concern(s)',
          ),
      ],
      actions: [
        if (c.canRaiseFindings && a.nextEntryId != null)
          TextButton(
            onPressed: () => _raise(a),
            child: const Text('Raise content finding'),
          ),
      ],
    ),
  );

  Widget _worker(ComplianceWorker w) => Padding(
    padding: const EdgeInsets.only(bottom: AppSpacing.sm),
    child: AccentCard(
      color: w.counts.outstanding > 0 ? AppColors.warning : AppColors.success,
      icon: Icons.person,
      title: w.name,
      details: [
        AccentDetail(
          icon: Icons.verified,
          text:
              'Video: ${w.counts.completedByVideo} · In person: '
              '${w.counts.completedInPerson}',
        ),
        if (w.outstanding.isNotEmpty)
          AccentDetail(
            icon: Icons.pending_actions,
            text: 'Outstanding: ${w.outstanding.join(', ')}',
          ),
        if (w.inPersonVideoDue.isNotEmpty)
          AccentDetail(
            icon: Icons.history_toggle_off,
            text: 'Video still due: ${w.inPersonVideoDue.join(', ')}',
          ),
      ],
    ),
  );
}
