import 'package:intl/intl.dart';
import '../../../l10n/l10n.dart';
import '../../../l10n/safety_labels.dart';
import 'package:flutter/material.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/widgets/choice_list.dart';
import '../../../core/widgets/feature_header.dart';
import '../domain/incident.dart';
import '../domain/incident_reporting.dart';

/// "Reporting deadlines" on an incident — the Safety Plan's Section 8: the
/// reporting level, then each step it needs with its deadline, shown as
/// done, due (with time left) or OVERDUE. A Site Manager/Admin ([canEdit])
/// sets the level and ticks steps off.
class IncidentReportingSection extends StatelessWidget {
  const IncidentReportingSection({
    super.key,
    required this.incident,
    required this.canEdit,
    required this.busy,
    required this.onChooseLevel,
    required this.onStep,
    this.now,
  });

  final Incident incident;
  final bool canEdit;
  final bool busy;
  final VoidCallback onChooseLevel;

  /// Tick ([done] true) or un-tick a step.
  final void Function(ReportingStep step, bool done) onStep;
  final DateTime Function()? now;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final level = incident.reportingLevel;
    final current = (now ?? DateTime.now)();
    final editable = canEdit && !incident.isClosed;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FeatureSectionTitle(
          title: l10n.incReportingDeadlines,
          icon: Icons.timer_outlined,
          color: AppColors.stop,
        ),
        const SizedBox(height: AppSpacing.sm),
        if (level == null)
          _Box(
            color: AppColors.stop,
            icon: Icons.priority_high,
            title: l10n.incLevelNotSet,
            detail: editable
                ? l10n.incLevelNotSetEditable
                : l10n.incLevelNotSetReadOnly,
          )
        else
          _Box(
            color: AppColors.analytics,
            icon: Icons.rule,
            title: localizedReportingLevel(l10n, level),
            detail: localizedReportingLevelDescription(l10n, level),
          ),
        if (editable) ...[
          const SizedBox(height: AppSpacing.sm),
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton.icon(
              onPressed: busy ? null : onChooseLevel,
              icon: const Icon(Icons.tune),
              label: Text(
                level == null ? l10n.incSetLevel : l10n.incChangeLevel,
              ),
            ),
          ),
        ],
        for (final step in incident.reportingSteps) ...[
          const SizedBox(height: AppSpacing.sm),
          _StepRow(
            step: step,
            now: current,
            canEdit: editable,
            busy: busy,
            onTick: (done) => onStep(step, done),
          ),
        ],
      ],
    );
  }
}

class _Box extends StatelessWidget {
  const _Box({
    required this.color,
    required this.icon,
    required this.title,
    required this.detail,
  });

  final Color color;
  final IconData icon;
  final String title;
  final String detail;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(AppSpacing.sm + 4),
      decoration: BoxDecoration(
        color: Color.alphaBlend(
          color.withValues(alpha: 0.10),
          Theme.of(context).colorScheme.surface,
        ),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.5)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: color),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: AppTextStyles.bodyLarge.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 2),
                Text(detail, style: AppTextStyles.bodyMedium),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _StepRow extends StatelessWidget {
  const _StepRow({
    required this.step,
    required this.now,
    required this.canEdit,
    required this.busy,
    required this.onTick,
  });

  final ReportingStep step;
  final DateTime now;
  final bool canEdit;
  final bool busy;
  final ValueChanged<bool> onTick;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    String at(DateTime time) => formatReportingTimeFor(l10n, time);
    final overdue = step.isOverdue(now);
    final color = step.isDone
        ? AppColors.go
        : overdue
        ? AppColors.stop
        : AppColors.warning;
    final String status;
    if (step.isDone) {
      // Who did it and their note are shown as recorded.
      status =
          l10n.incStepDone(at(step.doneAt!)) +
          (step.doneByName == null
              ? ''
              : ' ${l10n.incStepDoneBy(step.doneByName!)}') +
          (step.note == null ? '' : ' — ${step.note}');
    } else if (_immediateSteps.contains(step.id)) {
      status = l10n.incStepDueNow;
    } else if (overdue) {
      status = l10n.incStepOverdue(
        at(step.dueAt),
        localizedRelativeTime(l10n, step.dueAt, now),
      );
    } else {
      status = l10n.incStepDue(
        at(step.dueAt),
        localizedRelativeTime(l10n, step.dueAt, now),
      );
    }
    return ChoiceTile(
      multi: true,
      title: localizedReportingStep(l10n, step),
      subtitle: status,
      icon: step.isDone
          ? Icons.check_circle
          : overdue
          ? Icons.error
          : Icons.timer_outlined,
      color: color,
      selected: step.isDone,
      trailingLabel: canEdit
          ? (step.isDone ? l10n.incUndo : l10n.incMarkDone)
          : null,
      onTap: canEdit && !busy ? () => onTick(!step.isDone) : null,
    );
  }
}

/// Steps due the moment the incident happens.
const _immediateSteps = {'notifyCor', 'immediatePhone', 'sealSite'};

const _weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
const _months = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

/// e.g. "Tue 13 Oct 14:30".
String formatReportingTime(DateTime time) {
  final local = time.toLocal();
  String two(int v) => v.toString().padLeft(2, '0');
  return '${_weekdays[local.weekday - 1]} ${local.day} '
      '${_months[local.month - 1]} ${two(local.hour)}:${two(local.minute)}';
}

/// [formatReportingTime] in the user's language ("Jumanne 13 Okt 14:30"),
/// falling back to the English form when that locale's date names are not
/// loaded.
String formatReportingTimeFor(AppLocalizations l10n, DateTime time) {
  if (l10n.localeName.startsWith('en')) return formatReportingTime(time);
  try {
    return DateFormat(
      'EEE d MMM HH:mm',
      l10n.localeName,
    ).format(time.toLocal());
  } on Object {
    return formatReportingTime(time);
  }
}

/// Picks the reporting level — a bottom sheet of the plan's levels, each
/// with when it applies. Returns the chosen level, or null.
Future<IncidentReportingLevel?> pickReportingLevel(
  BuildContext context, {
  IncidentReportingLevel? current,
}) {
  return showModalBottomSheet<IncidentReportingLevel>(
    context: context,
    isScrollControlled: true,
    builder: (context) => SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: ChoiceList<IncidentReportingLevel>(
          label: context.l10n.incHowSeriousReporting,
          items: [
            for (final level in IncidentReportingLevel.values)
              ChoiceItem(
                value: level,
                title: localizedReportingLevel(context.l10n, level),
                subtitle: localizedReportingLevelDescription(
                  context.l10n,
                  level,
                ),
                icon: switch (level) {
                  IncidentReportingLevel.immediate => Icons.crisis_alert,
                  IncidentReportingLevel.lostTime => Icons.event_busy,
                  IncidentReportingLevel.medical => Icons.local_hospital,
                  IncidentReportingLevel.minorDamage => Icons.broken_image,
                  IncidentReportingLevel.firstAid => Icons.healing,
                },
                color: switch (level) {
                  IncidentReportingLevel.immediate => AppColors.stop,
                  IncidentReportingLevel.lostTime => AppColors.hazards,
                  IncidentReportingLevel.medical => AppColors.warning,
                  IncidentReportingLevel.minorDamage => AppColors.projects,
                  IncidentReportingLevel.firstAid => AppColors.go,
                },
              ),
          ],
          selected: current,
          allowDeselect: false,
          onChanged: (value) => Navigator.of(context).pop(value),
        ),
      ),
    ),
  );
}
