import 'package:flutter/material.dart';

import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/widgets/choice_list.dart';
import '../domain/schedule_models.dart';

/// Planner dialogs. They only COLLECT input; every rule (baseline, blocks,
/// make-safe, reasons, people) is checked by the R3 callables.

/// What the schedule / change dialog returns.
class ScheduleForm {
  const ScheduleForm({
    required this.days,
    required this.foremanUid,
    required this.crewUids,
    this.activityItemId,
    this.makeSafe = false,
    this.reason,
  });

  final String? activityItemId;
  final List<String> days;
  final String foremanUid;
  final List<String> crewUids;
  final bool makeSafe;
  final String? reason;
}

/// Schedules an activity ([existing] null) or changes [existing].
Future<ScheduleForm?> showScheduleForm(
  BuildContext context, {
  required ScheduleCatalogue catalogue,
  required List<String> weekDays,
  required String today,
  required bool weekIssued,
  ScheduleEntry? existing,
}) => showDialog<ScheduleForm>(
  context: context,
  builder: (_) => _ScheduleDialog(
    catalogue: catalogue,
    weekDays: weekDays,
    today: today,
    weekIssued: weekIssued,
    existing: existing,
  ),
);

class _ScheduleDialog extends StatefulWidget {
  const _ScheduleDialog({
    required this.catalogue,
    required this.weekDays,
    required this.today,
    required this.weekIssued,
    this.existing,
  });

  final ScheduleCatalogue catalogue;
  final List<String> weekDays;
  final String today;
  final bool weekIssued;
  final ScheduleEntry? existing;

  @override
  State<_ScheduleDialog> createState() => _ScheduleDialogState();
}

class _ScheduleDialogState extends State<_ScheduleDialog> {
  late String? _activityId = widget.existing?.activityItemId;
  late Set<String> _days = {...?widget.existing?.days};
  late String? _foremanUid = widget.existing?.foremanUid;
  late Set<String> _crew = {...?widget.existing?.crewUids};
  bool _makeSafe = false;
  final _reason = TextEditingController();

  bool get _changing => widget.existing != null;

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final activity = widget.catalogue.activities
        .where((a) => a.activityItemId == _activityId)
        .firstOrNull;
    final needsReason = widget.weekIssued || _makeSafe;
    final ready =
        _activityId != null &&
        _days.isNotEmpty &&
        _foremanUid != null &&
        (!needsReason || _reason.text.trim().isNotEmpty);
    return AlertDialog(
      title: Text(_changing ? 'Change scheduled work' : 'Schedule an activity'),
      content: SizedBox(
        width: 560,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (!_changing) ...[
                ChoiceList<String>(
                  label: 'Activity (from the published baseline)',
                  items: [
                    for (final a in widget.catalogue.activities)
                      ChoiceItem(
                        value: a.activityItemId,
                        title: a.name,
                        subtitle: a.blocked
                            ? a.blockMessages.join(' ')
                            : (a.requirements.trade ??
                                  a.requirements.workPackageName),
                      ),
                  ],
                  selected: _activityId,
                  onChanged: (v) => setState(() => _activityId = v),
                ),
                if (activity != null && activity.blocked)
                  Padding(
                    padding: const EdgeInsets.only(top: AppSpacing.sm),
                    child: Text(
                      'This activity is blocked and cannot be scheduled as '
                      'normal work. Only an urgent make-safe record is '
                      'possible, and it never authorises normal work.',
                      style: AppTextStyles.bodyMedium.copyWith(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ),
                const SizedBox(height: AppSpacing.md),
                ChoiceList<bool>(
                  label: 'Type of entry',
                  allowDeselect: false,
                  items: const [
                    ChoiceItem(
                      value: false,
                      title: 'Normal work',
                      subtitle: 'Only for activities that are not blocked',
                    ),
                    ChoiceItem(
                      value: true,
                      title: 'Urgent make-safe',
                      subtitle:
                          'One day, with a reason. Never authorises normal '
                          'work; the Safety Officer reviews it.',
                    ),
                  ],
                  selected: _makeSafe,
                  onChanged: (v) => setState(() {
                    _makeSafe = v ?? false;
                    if (_makeSafe && _days.length > 1) {
                      _days = {_days.first};
                    }
                  }),
                ),
              ],
              MultiChoiceList<String>(
                label: _makeSafe ? 'Day (one only)' : 'Days',
                items: [
                  for (final d in widget.weekDays)
                    if (d.compareTo(widget.today) >= 0)
                      ChoiceItem(value: d, title: d),
                ],
                selected: _days,
                onChanged: (v) => setState(() {
                  _days = _makeSafe && v.length > 1 ? {v.last} : v;
                }),
              ),
              const SizedBox(height: AppSpacing.md),
              ChoiceList<String>(
                label: 'Foreman',
                items: [
                  for (final p in widget.catalogue.foremen)
                    ChoiceItem(value: p.uid, title: p.name),
                ],
                selected: _foremanUid,
                onChanged: (v) => setState(() => _foremanUid = v),
              ),
              const SizedBox(height: AppSpacing.md),
              MultiChoiceList<String>(
                label: 'Crew',
                items: [
                  for (final p in widget.catalogue.workers)
                    ChoiceItem(value: p.uid, title: p.name),
                ],
                selected: _crew,
                onChanged: (v) => setState(() => _crew = v),
              ),
              if (needsReason)
                TextField(
                  controller: _reason,
                  maxLines: 2,
                  decoration: InputDecoration(
                    labelText: _makeSafe
                        ? 'Why this make-safe work is urgent'
                        : 'Reason for the change (the week is issued)',
                  ),
                  onChanged: (_) => setState(() {}),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        ElevatedButton(
          onPressed: !ready
              ? null
              : () => Navigator.of(context).pop(
                  ScheduleForm(
                    activityItemId: _activityId,
                    days: _days.toList()..sort(),
                    foremanUid: _foremanUid!,
                    crewUids: _crew.toList(),
                    makeSafe: _makeSafe,
                    reason: needsReason ? _reason.text.trim() : null,
                  ),
                ),
          child: Text(_changing ? 'Save change' : 'Schedule'),
        ),
      ],
    );
  }
}

/// The Safety Officer's review of a make-safe record.
Future<({bool concern, String note})?> showMakeSafeReview(
  BuildContext context,
  MakeSafeRecord record,
) => showDialog(
  context: context,
  builder: (_) => _ReviewDialog(record: record),
);

class _ReviewDialog extends StatefulWidget {
  const _ReviewDialog({required this.record});
  final MakeSafeRecord record;

  @override
  State<_ReviewDialog> createState() => _ReviewDialogState();
}

class _ReviewDialogState extends State<_ReviewDialog> {
  bool? _concern;
  final _note = TextEditingController();

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Review the make-safe record'),
    content: SizedBox(
      width: 520,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${widget.record.activityName} · ${widget.record.days.join(', ')}',
              style: AppTextStyles.bodyLarge,
            ),
            Text(widget.record.reason, style: AppTextStyles.bodyMedium),
            const SizedBox(height: AppSpacing.sm),
            const Text(
              'Your review is recorded. It authorises nothing: it does not '
              'make this normal work and does not resume any Stop Work.',
              style: AppTextStyles.bodyMedium,
            ),
            const SizedBox(height: AppSpacing.md),
            ChoiceList<bool>(
              label: 'Outcome',
              items: const [
                ChoiceItem(value: false, title: 'Acknowledged'),
                ChoiceItem(value: true, title: 'Concern raised'),
              ],
              selected: _concern,
              onChanged: (v) => setState(() => _concern = v),
            ),
            TextField(
              controller: _note,
              maxLines: 3,
              decoration: const InputDecoration(labelText: 'Note'),
              onChanged: (_) => setState(() {}),
            ),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('Cancel'),
      ),
      ElevatedButton(
        onPressed: _concern == null || _note.text.trim().isEmpty
            ? null
            : () => Navigator.of(
                context,
              ).pop((concern: _concern!, note: _note.text.trim())),
        child: const Text('Record review'),
      ),
    ],
  );
}
