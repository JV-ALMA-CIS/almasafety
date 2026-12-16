import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../../core/errors/app_exception.dart';
import '../../../core/offline/saved_on_phone_note.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/widgets/accent_card.dart';
import '../../../l10n/l10n.dart';
import '../../daily_safety_meetings/domain/field_day.dart';
import '../../../l10n/safety_labels.dart';
import '../../../routing/app_routes.dart';
import '../data/pre_start_check_service.dart';
import '../domain/pre_start_answer.dart';
import '../domain/pre_start_check.dart';
import '../domain/pre_start_outcome.dart';
import 'pre_start_outcome_style.dart';
import 'pre_start_visuals.dart';

/// The worker's Daily Pre-Start Check: one card per question with large
/// Yes / No buttons. A "No" asks whether the worker fixed it or cannot fix
/// it, and for a short note either way. Submitting shows the GO / GO
/// corrected / STOP result the SERVER decided, then pops with it.
///
/// The live "Your result so far" banner is only a preview of the same rule
/// the server applies — [PreStartCheckService.submitPreStartCheck]'s answer
/// is the one shown afterwards.
class PreStartCheckScreen extends StatefulWidget {
  const PreStartCheckScreen({
    super.key,
    required this.organizationId,
    required this.check,
    required this.service,
  });

  final String organizationId;
  final MyPreStartCheck check;
  final PreStartCheckService service;

  @override
  State<PreStartCheckScreen> createState() => _PreStartCheckScreenState();
}

class _PreStartCheckScreenState extends State<PreStartCheckScreen> {
  /// Each question's answer: null until the worker taps Yes or No; for a
  /// "No", [PreStartAnswer.fixed] or [PreStartAnswer.cannotFix] once chosen.
  final Map<String, PreStartAnswer?> _answers = {};

  /// Questions answered "No" but not yet marked fixed / cannot fix.
  final Set<String> _saidNo = {};
  final Map<String, TextEditingController> _notes = {};

  bool _isSubmitting = false;
  AppException? _error;
  PreStartOutcome? _result;

  /// True when there was no signal and the check was saved on this phone;
  /// [_result] is then this phone's own reading of the answers.
  bool _savedOffline = false;

  List<PreStartQuestion> get _questions => widget.check.questions;

  @override
  void dispose() {
    for (final controller in _notes.values) {
      controller.dispose();
    }
    super.dispose();
  }

  TextEditingController _noteFor(String id) =>
      _notes.putIfAbsent(id, TextEditingController.new);

  bool _isComplete(PreStartQuestion question) {
    final answer = _answers[question.id];
    if (answer == null) return false;
    return !answer.needsNote || _noteFor(question.id).text.trim().isNotEmpty;
  }

  int get _completeCount => _questions.where(_isComplete).length;

  bool get _canSubmit => !_isSubmitting && _completeCount == _questions.length;

  /// Preview of the server's rule: any "can't fix" is STOP, any "fixed" is
  /// GO corrected, otherwise GO.
  PreStartOutcome get _preview {
    final answers = _answers.values;
    if (answers.contains(PreStartAnswer.cannotFix)) return PreStartOutcome.stop;
    if (answers.contains(PreStartAnswer.fixed) || _saidNo.isNotEmpty) {
      return PreStartOutcome.goCorrected;
    }
    return PreStartOutcome.go;
  }

  void _answerYes(String id) => setState(() {
    _answers[id] = PreStartAnswer.yes;
    _saidNo.remove(id);
  });

  void _answerNo(String id) => setState(() {
    _answers.remove(id);
    _saidNo.add(id);
  });

  void _chooseNoKind(String id, PreStartAnswer kind) => setState(() {
    _answers[id] = kind;
  });

  Future<void> _submit() async {
    setState(() {
      _isSubmitting = true;
      _error = null;
    });
    try {
      final outcome = await widget.service.submitPreStartCheck(
        organizationId: widget.organizationId,
        forDate: widget.check.date.isEmpty ? null : widget.check.date,
        answers: {
          for (final question in _questions)
            question.id: (
              answer: _answers[question.id]!,
              note: _answers[question.id]!.needsNote
                  ? _noteFor(question.id).text.trim()
                  : null,
            ),
        },
      );
      if (!mounted) return;
      setState(() => _result = outcome);
    } on SavedOfflineException {
      if (!mounted) return;
      setState(() {
        _savedOffline = true;
        _result = _preview;
      });
    } on AppException catch (e) {
      if (!mounted) return;
      setState(() => _error = e);
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final result = _result;
    return Scaffold(
      appBar: AppBar(title: Text(context.l10n.preStartTitle)),
      body: result != null ? _resultView(result) : _form(),
    );
  }

  Widget _resultView(PreStartOutcome outcome) {
    final l10n = context.l10n;
    // UPGRADE PHASE 3b: a GO saved without signal is NOT shown as a GO —
    // only the server decides, and it refuses a GO while induction is
    // incomplete. A STOP is shown as it is: it is always accepted.
    final unconfirmedGo = _savedOffline && outcome != PreStartOutcome.stop;
    final goAllowed = widget.check.induction?.goAllowed ?? true;
    return ListView(
      padding: const EdgeInsets.all(AppSpacing.md),
      children: [
        if (unconfirmedGo)
          AccentCard(
            key: const ValueKey('pre-start-go-not-confirmed'),
            color: goAllowed ? AppColors.secondary : AppColors.stop,
            icon: goAllowed ? Icons.cloud_upload_outlined : Icons.block,
            title: l10n.preStartGoNotConfirmed,
            body: goAllowed ? null : l10n.preStartGoWillBeRefused,
          )
        else
          PreStartOutcomePanel(outcome: outcome),
        const SizedBox(height: AppSpacing.md),
        if (_savedOffline && !unconfirmedGo) ...[
          SavedOnPhoneNote(text: l10n.preStartSavedNote),
          const SizedBox(height: AppSpacing.md),
        ],
        if (outcome == PreStartOutcome.stop && _savedOffline)
          Text(l10n.preStartStopOffline, style: AppTextStyles.bodyLarge)
        else if (outcome == PreStartOutcome.stop)
          Text(l10n.preStartStopOnline, style: AppTextStyles.bodyLarge),
        const SizedBox(height: AppSpacing.lg),
        ElevatedButton(
          onPressed: () => Navigator.of(context).pop(outcome),
          child: Text(l10n.commonDone),
        ),
      ],
    );
  }

  Widget _form() {
    final l10n = context.l10n;
    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.all(AppSpacing.md),
            children: [
              Text(
                widget.check.siteName.isEmpty
                    ? l10n.preStartBeforeToday
                    : l10n.preStartBeforeAtSite(widget.check.siteName),
                style: AppTextStyles.titleLarge,
              ),
              const SizedBox(height: AppSpacing.xs),
              Text(l10n.preStartIntro, style: AppTextStyles.bodyMedium),
              if (widget.check.induction?.goAllowed == false) ...[
                const SizedBox(height: AppSpacing.md),
                PreStartInductionCard(induction: widget.check.induction!),
              ],
              if (widget.check.schedule != null) ...[
                const SizedBox(height: AppSpacing.md),
                ScheduledWorkStatusCard(schedule: widget.check.schedule!),
              ],
              const SizedBox(height: AppSpacing.md),
              for (final (index, question) in _questions.indexed) ...[
                _QuestionCard(
                  number: index + 1,
                  question: question,
                  answer: _answers[question.id],
                  saidNo: _saidNo.contains(question.id),
                  note: _noteFor(question.id),
                  onYes: () => _answerYes(question.id),
                  onNo: () => _answerNo(question.id),
                  onNoKind: (kind) => _chooseNoKind(question.id, kind),
                  onNoteChanged: () => setState(() {}),
                ),
                const SizedBox(height: AppSpacing.sm),
              ],
            ],
          ),
        ),
        _SubmitBar(
          answered: _completeCount,
          total: _questions.length,
          preview: _preview,
          error: _error,
          isSubmitting: _isSubmitting,
          onSubmit: _canSubmit ? _submit : null,
        ),
      ],
    );
  }
}

class _QuestionCard extends StatelessWidget {
  const _QuestionCard({
    required this.number,
    required this.question,
    required this.answer,
    required this.saidNo,
    required this.note,
    required this.onYes,
    required this.onNo,
    required this.onNoKind,
    required this.onNoteChanged,
  });

  final int number;
  final PreStartQuestion question;
  final PreStartAnswer? answer;
  final bool saidNo;
  final TextEditingController note;
  final VoidCallback onYes;
  final VoidCallback onNo;
  final ValueChanged<PreStartAnswer> onNoKind;
  final VoidCallback onNoteChanged;

  @override
  Widget build(BuildContext context) {
    final visuals = visualsFor(question);
    final isYes = answer == PreStartAnswer.yes;
    final isNo = saidNo || (answer != null && answer!.needsNote);
    final accent = isYes
        ? AppColors.go
        : isNo
        ? AppColors.stop
        : AppColors.primaryBright;

    return Card(
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(
          color: accent.withValues(alpha: isYes || isNo ? 0.8 : 0.25),
          width: isYes || isNo ? 2 : 1,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                CircleAvatar(
                  radius: 14,
                  backgroundColor: accent,
                  child: Text(
                    '$number',
                    style: TextStyle(
                      color: AppColors.onColor(accent),
                      fontWeight: FontWeight.w700,
                      fontSize: 13,
                    ),
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (question.isHighRisk)
                        Container(
                          margin: const EdgeInsets.only(bottom: 4),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.danger,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            context.l10n.preStartHighRisk,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      Text(question.prompt, style: AppTextStyles.bodyLarge),
                    ],
                  ),
                ),
              ],
            ),
            // The controls themselves, so the worker knows what they confirm.
            if (question.kind == 'requirement')
              for (final item in question.items ?? const <String>[])
                Padding(
                  padding: const EdgeInsets.only(top: AppSpacing.xs),
                  child: Text('✅ $item', style: AppTextStyles.bodyMedium),
                ),
            if (visuals.isNotEmpty) ...[
              const SizedBox(height: AppSpacing.md),
              PreStartVisualStrip(
                visuals: visuals,
                color: question.isHighRisk ? AppColors.danger : null,
              ),
            ],
            const SizedBox(height: AppSpacing.md),
            Row(
              children: [
                Expanded(
                  child: _ChoiceButton(
                    label: context.l10n.preStartYes,
                    icon: Icons.check,
                    color: AppColors.go,
                    selected: isYes,
                    onTap: onYes,
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: _ChoiceButton(
                    label: context.l10n.preStartNo,
                    icon: Icons.close,
                    color: AppColors.stop,
                    selected: isNo,
                    onTap: onNo,
                  ),
                ),
              ],
            ),
            if (isNo) ...[
              const SizedBox(height: AppSpacing.md),
              Wrap(
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.sm,
                children: [
                  for (final kind in const [
                    PreStartAnswer.fixed,
                    PreStartAnswer.cannotFix,
                  ])
                    ChoiceChip(
                      label: Text(localizedPreStartAnswer(context.l10n, kind)),
                      selected: answer == kind,
                      selectedColor: kind == PreStartAnswer.fixed
                          ? AppColors.goCorrected
                          : AppColors.stop,
                      labelStyle: TextStyle(
                        color: answer == kind ? Colors.white : null,
                        fontWeight: FontWeight.w600,
                      ),
                      onSelected: (_) => onNoKind(kind),
                    ),
                ],
              ),
              if (answer != null && answer!.needsNote) ...[
                const SizedBox(height: AppSpacing.sm),
                TextField(
                  controller: note,
                  maxLength: 500,
                  maxLines: 2,
                  onChanged: (_) => onNoteChanged(),
                  decoration: InputDecoration(
                    labelText: answer == PreStartAnswer.fixed
                        ? context.l10n.preStartWhatFixed
                        : context.l10n.preStartWhatWrong,
                  ),
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }
}

class _ChoiceButton extends StatelessWidget {
  const _ChoiceButton({
    required this.label,
    required this.icon,
    required this.color,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final Color color;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 52,
      child: selected
          ? ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: color,
                foregroundColor: Colors.white,
                minimumSize: const Size(0, 52),
              ),
              onPressed: onTap,
              icon: Icon(icon),
              label: Text(label),
            )
          : OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                foregroundColor: AppColors.readable(
                  color,
                  Theme.of(context).brightness,
                ),
                side: BorderSide(color: color, width: 1.5),
                minimumSize: const Size(0, 52),
              ),
              onPressed: onTap,
              icon: Icon(icon),
              label: Text(label),
            ),
    );
  }
}

class _SubmitBar extends StatelessWidget {
  const _SubmitBar({
    required this.answered,
    required this.total,
    required this.preview,
    required this.error,
    required this.isSubmitting,
    required this.onSubmit,
  });

  final int answered;
  final int total;
  final PreStartOutcome preview;
  final AppException? error;
  final bool isSubmitting;
  final VoidCallback? onSubmit;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final error = this.error;
    return Material(
      elevation: 8,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // A Wrap, not a Row: on a narrow phone with large text the
              // "So far" pill drops under the counter instead of overflowing.
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.xs,
                children: [
                  Text(
                    l10n.preStartAnswered(answered, total),
                    style: AppTextStyles.bodyMedium,
                  ),
                  if (answered > 0)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: preview.color,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        l10n.preStartSoFar(
                          localizedOutcomeLabel(l10n, preview),
                        ),
                        style: AppTextStyles.label.copyWith(
                          color: AppColors.onColor(preview.color),
                        ),
                      ),
                    ),
                ],
              ),
              if (error != null) ...[
                const SizedBox(height: AppSpacing.sm),
                Text(
                  localizedPreStartError(l10n, error),
                  style: AppTextStyles.bodyMedium.copyWith(
                    color: AppColors.danger,
                  ),
                ),
              ],
              const SizedBox(height: AppSpacing.sm),
              ElevatedButton.icon(
                onPressed: onSubmit,
                icon: isSubmitting
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.send),
                label: Text(l10n.preStartSubmit),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// P5 — the worker's scheduled activities today and their statuses, from
/// the weekly schedule. Shown to inform, never to block: answering the
/// questions below is what records the worker's own GO or STOP.
class ScheduledWorkStatusCard extends StatelessWidget {
  const ScheduledWorkStatusCard({super.key, required this.schedule});

  final PreStartSchedule schedule;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final stopped = schedule.entries.any((e) => e.stopWorkActive);
    return AccentCard(
      color: stopped ? AppColors.stop : AppColors.meetings,
      icon: Icons.event_available,
      title: l10n.preStartScheduleTitle,
      badges: [
        if (stopped)
          AccentBadge(label: l10n.fdStopWorkActive, color: AppColors.stop),
      ],
      details: [
        for (final e in schedule.entries) ...[
          AccentDetail(
            icon: Icons.construction,
            text:
                '${e.activityName} · '
                '${localizedBriefingLabel(l10n, e.briefing)}'
                '${e.stopWorkActive ? ' · ${l10n.preStartStopWorkDoNotStart}' : ''}',
          ),
          if (e.ppe.isNotEmpty)
            AccentDetail(icon: Icons.masks, text: l10n.fdPpe(e.ppe.join(', '))),
        ],
        AccentDetail(
          icon: Icons.report_problem_outlined,
          text: l10n.preStartOpenHazards(schedule.openHazardsAtSite),
        ),
        AccentDetail(
          icon: Icons.task_alt,
          text: l10n.preStartMyOpenActions(schedule.myOpenCorrectiveActions),
        ),
      ],
    );
  }
}

/// UPGRADE PHASE 3b: shown when the server says this worker's project
/// induction stops a GO. It never stops a STOP: the questions stay open
/// and a "can't fix" answer is always accepted.
class PreStartInductionCard extends StatelessWidget {
  const PreStartInductionCard({
    super.key,
    required this.induction,
    this.showOpenButton = true,
  });

  final PreStartInduction induction;
  final bool showOpenButton;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return AccentCard(
      key: const ValueKey('pre-start-induction-card'),
      color: AppColors.stop,
      icon: Icons.school,
      title: l10n.preStartInductionTitle,
      body: switch (induction.status) {
        'reAcknowledgementDue' => l10n.preStartInductionReAck,
        'expired' => l10n.preStartInductionExpired,
        _ => l10n.preStartInductionNotInducted,
      },
      details: [
        AccentDetail(icon: Icons.front_hand, text: l10n.preStartInductionStop),
      ],
      actions: [
        if (showOpenButton)
          AccentButton(
            label: l10n.preStartOpenInduction,
            icon: Icons.school,
            color: AppColors.learning,
            onPressed: () {
              final router = GoRouter.maybeOf(context);
              final navigator = Navigator.of(context, rootNavigator: true);
              if (navigator.canPop()) navigator.pop();
              router?.go(AppRoutes.projectInduction);
            },
          ),
      ],
    );
  }
}
