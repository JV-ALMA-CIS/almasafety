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
    this.manualName,
  });

  final String? activityItemId;
  final List<String> activityItemIds;
  final List<String> days;
  final String? foremanUid;
  final List<String> crewUids;
  final bool makeSafe;
  final String? reason;

  /// Non-null for a MANUAL activity (not in the Safety Plan): the
  /// Site Manager's typed name; [reason] is why it is missing there.
  final String? manualName;

  bool get isManual => manualName != null;
}

/// Schedules an activity ([existing] null) or changes [existing].
///
/// [crews], when given (the planner always gives it), changes the
/// people flow to the one the Site Manager asked for: pick the
/// Foreman ONLY — that Foreman's crew (their primary-Foreman workers
/// on this site) is filled in automatically, and individuals are
/// adjusted afterwards on the activity card, never by ticking the
/// whole site crew (potentially 200 people across projects) here.
///
/// [urgentMakeSafeOnly] is the separate emergency path: an urgent
/// make-safe entry (one activity, one day, reason required — the only
/// entry allowed while an activity is blocked, and it never
/// authorises normal work). Normal scheduling never shows a
/// "Type of entry" choice at all.
Future<ScheduleForm?> showScheduleForm(
  BuildContext context, {
  required ScheduleCatalogue catalogue,
  required List<String> weekDays,
  required String today,
  required bool weekIssued,
  ScheduleEntry? existing,
  String? initialActivityItemId,
  List<String> initialDays = const [],
  SiteCrews? crews,
  bool urgentMakeSafeOnly = false,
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
    crews: crews,
    urgentMakeSafeOnly: urgentMakeSafeOnly,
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
    this.crews,
    this.urgentMakeSafeOnly = false,
  });

  final ScheduleCatalogue catalogue;
  final List<String> weekDays;
  final String today;
  final bool weekIssued;
  final ScheduleEntry? existing;
  final String? initialActivityItemId;
  final List<String> initialDays;

  /// Site crews for the Foreman-only flow (see [showScheduleForm]).
  final SiteCrews? crews;

  /// True only on the separate urgent make-safe path.
  final bool urgentMakeSafeOnly;

  @override
  State<_ScheduleDialog> createState() => _ScheduleDialogState();
}

class _ScheduleDialogState extends State<_ScheduleDialog> {
  late final String? _activityId =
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
  late final bool _makeSafe = widget.urgentMakeSafeOnly;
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
            : _makeSafe
            ? l10n.sdMakeSafe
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
                // No "Type of entry" choice here: this dialog is
                // either normal planned work, or — only when opened
                // from the planner's separate Urgent make-safe
                // button — an urgent make-safe entry. The Site
                // Manager planning the week never has to decide
                // what "make-safe" means to schedule ordinary work.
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
                onChanged: (v) => setState(() {
                  // Picking a (new) Foreman brings their crew with
                  // them — the Site Manager never ticks individual
                  // crew members while planning. When editing and
                  // the Foreman is unchanged, the entry's crew
                  // (including anyone adjusted onto it) is kept.
                  if (widget.crews != null && v != _foremanUid) {
                    _crew = {
                      if (v != null) ...widget.crews!.crewOf(v),
                    };
                  }
                  _foremanUid = v;
                }),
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
              if (widget.crews != null) ...[
                const SizedBox(height: AppSpacing.md),
                // Foreman-only flow: the crew is the Foreman's and
                // is adjusted on the activity card afterwards.
                Text(
                  l10n.wpCrewCount(_crew.length),
                  style: AppTextStyles.titleLarge,
                ),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  l10n.sdCrewAuto,
                  style: AppTextStyles.bodyMedium.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ] else ...[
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
              ],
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

/// MANUAL activity: work the Site Manager must schedule although it
/// is not in the Safety Plan (missing activity, or a sub-activity the
/// extraction never listed). Name + mandatory reason + days + ONE
/// Foreman (crew follows him, as everywhere in the planner). The
/// server flags it `manual`, prepares no briefings for it, and the
/// Safety Officer's weekly review sees it.
Future<ScheduleForm?> showManualActivityForm(
  BuildContext context, {
  required ScheduleCatalogue catalogue,
  required List<String> weekDays,
  required String today,
  required bool weekIssued,
  SiteCrews? crews,
}) => showDialog<ScheduleForm>(
  context: context,
  builder: (_) => _ManualActivityDialog(
    catalogue: catalogue,
    weekDays: weekDays,
    today: today,
    weekIssued: weekIssued,
    crews: crews,
  ),
);

class _ManualActivityDialog extends StatefulWidget {
  const _ManualActivityDialog({
    required this.catalogue,
    required this.weekDays,
    required this.today,
    required this.weekIssued,
    this.crews,
  });

  final ScheduleCatalogue catalogue;
  final List<String> weekDays;
  final String today;
  final bool weekIssued;
  final SiteCrews? crews;

  @override
  State<_ManualActivityDialog> createState() => _ManualActivityDialogState();
}

class _ManualActivityDialogState extends State<_ManualActivityDialog> {
  final _name = TextEditingController();
  final _reason = TextEditingController();
  final Set<String> _days = {};
  String? _foremanUid;
  Set<String> _crew = {};

  @override
  void dispose() {
    _name.dispose();
    _reason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final selectable = [
      for (final day in widget.weekDays)
        if (day.compareTo(widget.today) >= 0) day,
    ];
    final ready =
        _name.text.trim().isNotEmpty &&
        _reason.text.trim().isNotEmpty &&
        _days.isNotEmpty;
    final crews = widget.crews;
    return AlertDialog(
      title: Text(l10n.sdManualActivity),
      content: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              l10n.sdManualHint,
              style: AppTextStyles.bodyMedium.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            TextField(
              controller: _name,
              decoration: InputDecoration(labelText: l10n.sdManualName),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: AppSpacing.md),
            TextField(
              controller: _reason,
              maxLines: 2,
              decoration: InputDecoration(labelText: l10n.sdManualReason),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: AppSpacing.md),
            Text(l10n.sdWorkDates, style: AppTextStyles.titleLarge),
            if (selectable.isEmpty) ...[
              const SizedBox(height: AppSpacing.xs),
              Text(
                widget.weekIssued ? l10n.sdOnlyToday : l10n.sdNoFutureDates,
                style: AppTextStyles.bodyMedium,
              ),
            ] else
              Wrap(
                spacing: AppSpacing.sm,
                children: [
                  for (final day in selectable)
                    FilterChip(
                      key: ValueKey('schedule-day-$day'),
                      label: Text(day),
                      selected: _days.contains(day),
                      onSelected: (v) => setState(() {
                        v ? _days.add(day) : _days.remove(day);
                      }),
                    ),
                ],
              ),
            const SizedBox(height: AppSpacing.md),
            ChoiceList<String>(
              label: l10n.sdForeman,
              items: [
                for (final p in widget.catalogue.foremen)
                  ChoiceItem(value: p.uid, title: p.name),
              ],
              selected: _foremanUid,
              onChanged: (v) => setState(() {
                if (crews != null && v != _foremanUid) {
                  _crew = {if (v != null) ...crews.crewOf(v)};
                }
                _foremanUid = v;
              }),
            ),
            if (crews != null) ...[
              const SizedBox(height: AppSpacing.md),
              Text(
                l10n.wpCrewCount(_crew.length),
                style: AppTextStyles.titleLarge,
              ),
              const SizedBox(height: AppSpacing.xs),
              Text(l10n.sdCrewAuto, style: AppTextStyles.bodyMedium),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.commonCancel),
        ),
        ElevatedButton(
          onPressed: !ready
              ? null
              : () => Navigator.of(context).pop(
                  ScheduleForm(
                    days: _days.toList()..sort(),
                    foremanUid: _foremanUid,
                    crewUids: _crew.toList(),
                    reason: _reason.text.trim(),
                    manualName: _name.text.trim(),
                  ),
                ),
          child: Text(l10n.sdSchedule),
        ),
      ],
    );
  }
}
