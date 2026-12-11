import '../../../l10n/l10n.dart';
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
    this.activityItemIds = const [],
    this.activityItemId,
    this.makeSafe = false,
    this.reason,
  });

  final String? activityItemId;
  final List<String> activityItemIds;
  final List<String> days;
  final String? foremanUid;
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
  String? initialActivityItemId,
  List<String> initialDays = const [],
}) => showDialog<ScheduleForm>(
  context: context,
  builder: (_) => _ScheduleDialog(
    catalogue: catalogue,
    weekDays: weekDays,
    today: today,
    weekIssued: weekIssued,
    existing: existing,
    initialActivityItemId: initialActivityItemId,
    initialDays: initialDays,
  ),
);

class _ScheduleDialog extends StatefulWidget {
  const _ScheduleDialog({
    required this.catalogue,
    required this.weekDays,
    required this.today,
    required this.weekIssued,
    this.existing,
    this.initialActivityItemId,
    this.initialDays = const [],
  });

  final ScheduleCatalogue catalogue;
  final List<String> weekDays;
  final String today;
  final bool weekIssued;
  final ScheduleEntry? existing;
  final String? initialActivityItemId;
  final List<String> initialDays;

  @override
  State<_ScheduleDialog> createState() => _ScheduleDialogState();
}

class _ScheduleDialogState extends State<_ScheduleDialog> {
  late String? _activityId =
      widget.existing?.activityItemId ?? widget.initialActivityItemId;
  late Set<String> _activityIds = {
    if (widget.existing == null && widget.initialActivityItemId != null)
      widget.initialActivityItemId!,
  };
  late Set<String> _days = {
    ...?widget.existing?.days,
    if (widget.existing == null) ...widget.initialDays,
  };
  late String? _foremanUid = widget.existing?.foremanUid.isNotEmpty == true
      ? widget.existing!.foremanUid
      : null;
  late Set<String> _crew = {...?widget.existing?.crewUids};
  bool _makeSafe = false;
  final _reason = TextEditingController();

  bool get _changing => widget.existing != null;

  List<String> get _availableDays =>
      widget.weekDays.where((day) => day.compareTo(widget.today) >= 0).toList();

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final selectedActivities = widget.existing != null
        ? widget.catalogue.activities
              .where((a) => a.activityItemId == _activityId)
              .toList()
        : widget.catalogue.activities
              .where((a) => _activityIds.contains(a.activityItemId))
              .toList();
    final needsReason = widget.weekIssued || _makeSafe;
    final l10n = context.l10n;
    final ready =
        selectedActivities.isNotEmpty &&
        (!_makeSafe || selectedActivities.length == 1) &&
        (!_makeSafe || _days.length == 1) &&
        (_makeSafe || selectedActivities.every((a) => !a.blocked)) &&
        _days.isNotEmpty &&
        (!needsReason || _reason.text.trim().isNotEmpty);
    return AlertDialog(
      title: Text(
        _changing
            ? l10n.sdChangeTitle
            : selectedActivities.length > 1
            ? l10n.sdScheduleN(selectedActivities.length)
            : l10n.sdScheduleWork,
      ),
      content: SizedBox(
        width: 560,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (!_changing) ...[
                MultiChoiceList<String>(
                  label: l10n.sdActivities,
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
                  selected: _activityIds,
                  onChanged: (v) => setState(() => _activityIds = v),
                ),
                if (selectedActivities.any((activity) => activity.blocked))
                  Padding(
                    padding: const EdgeInsets.only(top: AppSpacing.sm),
                    child: Text(
                      l10n.sdBlockedNote,
                      style: AppTextStyles.bodyMedium.copyWith(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ),
                const SizedBox(height: AppSpacing.md),
                ChoiceList<bool>(
                  label: l10n.sdEntryType,
                  allowDeselect: false,
                  items: [
                    ChoiceItem(
                      value: false,
                      title: l10n.sdNormal,
                      subtitle: l10n.sdNormalSub,
                    ),
                    ChoiceItem(
                      value: true,
                      title: l10n.sdMakeSafe,
                      subtitle: l10n.sdMakeSafeSub,
                    ),
                  ],
                  selected: _makeSafe,
                  onChanged: (v) => setState(() {
                    _makeSafe = v ?? false;
                  }),
                ),
              ],
              if (_makeSafe && selectedActivities.length > 1)
                Padding(
                  padding: EdgeInsets.only(top: AppSpacing.xs),
                  child: Text(l10n.sdOneActivity),
                ),
              if (_makeSafe && _days.length > 1)
                Padding(
                  padding: EdgeInsets.only(top: AppSpacing.xs),
                  child: Text(l10n.sdOneDate),
                ),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      _makeSafe ? l10n.sdWorkDateOne : l10n.sdWorkDates,
                      style: AppTextStyles.titleLarge,
                    ),
                  ),
                ],
              ),
              if (!_makeSafe)
                Padding(
                  padding: EdgeInsets.only(bottom: AppSpacing.xs),
                  child: Text(l10n.sdChooseDates),
                ),
              Padding(
                padding: const EdgeInsets.only(bottom: AppSpacing.xs),
                child: Text(
                  l10n.sdSelectedWeek(
                    widget.weekDays.first,
                    widget.weekDays.last,
                  ),
                  style: AppTextStyles.label,
                ),
              ),
              if (_availableDays.length == 1 &&
                  _availableDays.single == widget.today)
                Padding(
                  padding: EdgeInsets.only(bottom: AppSpacing.xs),
                  child: Text(l10n.sdOnlyToday),
                ),
              if (_availableDays.isEmpty)
                Padding(
                  padding: EdgeInsets.only(bottom: AppSpacing.xs),
                  child: Text(l10n.sdNoFutureDates),
                ),
              if (_availableDays.isNotEmpty)
                Wrap(
                  spacing: AppSpacing.xs,
                  runSpacing: AppSpacing.xs,
                  children: [
                    for (final day in _availableDays)
                      FilterChip(
                        key: ValueKey('schedule-day-$day'),
                        label: Text(day),
                        selected: _days.contains(day),
                        onSelected: (selected) => setState(() {
                          if (_makeSafe) {
                            _days = {day};
                          } else if (selected) {
                            _days.add(day);
                          } else {
                            _days.remove(day);
                          }
                        }),
                      ),
                  ],
                ),
              if (_days.isEmpty)
                Padding(
                  padding: EdgeInsets.only(top: AppSpacing.xs),
                  child: Text(l10n.sdSelectDate),
                )
              else
                Padding(
                  padding: const EdgeInsets.only(top: AppSpacing.xs),
                  child: Wrap(
                    spacing: AppSpacing.xs,
                    runSpacing: AppSpacing.xs,
                    children: [
                      for (final day in (_days.toList()..sort()))
                        InputChip(
                          label: Text(day),
                          onDeleted: () => setState(() => _days.remove(day)),
                        ),
                    ],
                  ),
                ),
              const SizedBox(height: AppSpacing.md),
              ChoiceList<String>(
                label: l10n.sdForeman,
                items: [
                  for (final p in widget.catalogue.foremen)
                    ChoiceItem(value: p.uid, title: p.name),
                ],
                selected: _foremanUid,
                onChanged: (v) => setState(() => _foremanUid = v),
              ),
              if (_foremanUid == null)
                Padding(
                  padding: const EdgeInsets.only(top: AppSpacing.xs),
                  child: Text(
                    widget.catalogue.foremen.isEmpty
                        ? l10n.sdNoForemen
                        : l10n.sdAssignForeman,
                    style: AppTextStyles.bodyMedium.copyWith(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
              const SizedBox(height: AppSpacing.md),
              MultiChoiceList<String>(
                label: l10n.sdCrew,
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
                        ? l10n.sdUrgentReason
                        : l10n.sdChangeReason,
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
          child: Text(context.l10n.commonCancel),
        ),
        ElevatedButton(
          onPressed: !ready
              ? null
              : () => Navigator.of(context).pop(
                  ScheduleForm(
                    activityItemId: _activityId,
                    activityItemIds: _changing
                        ? const []
                        : (_activityIds.toList()..sort()),
                    days: _days.toList()..sort(),
                    foremanUid: _foremanUid,
                    crewUids: _crew.toList(),
                    makeSafe: _makeSafe,
                    reason: needsReason ? _reason.text.trim() : null,
                  ),
                ),
          child: Text(
            _changing
                ? l10n.sdSaveChange
                : _activityIds.length > 1
                ? l10n.sdScheduleN(_activityIds.length)
                : l10n.sdSchedule,
          ),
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
    title: Text(context.l10n.sdReviewTitle),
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
            Text(context.l10n.sdReviewNote, style: AppTextStyles.bodyMedium),
            const SizedBox(height: AppSpacing.md),
            ChoiceList<bool>(
              label: context.l10n.sdOutcome,
              items: [
                ChoiceItem(value: false, title: context.l10n.sdAcknowledged),
                ChoiceItem(value: true, title: context.l10n.sdConcern),
              ],
              selected: _concern,
              onChanged: (v) => setState(() => _concern = v),
            ),
            TextField(
              controller: _note,
              maxLines: 3,
              decoration: InputDecoration(labelText: context.l10n.sdNote),
              onChanged: (_) => setState(() {}),
            ),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: Text(context.l10n.commonCancel),
      ),
      ElevatedButton(
        onPressed: _concern == null || _note.text.trim().isEmpty
            ? null
            : () => Navigator.of(
                context,
              ).pop((concern: _concern!, note: _note.text.trim())),
        child: Text(context.l10n.sdRecordReview),
      ),
    ],
  );
}
