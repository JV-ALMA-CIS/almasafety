import 'package:flutter/material.dart';

import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/widgets/choice_list.dart';
import '../../../l10n/l10n.dart';
import '../domain/schedule_models.dart';
import 'sub_activities_editor.dart';
import 'work_days.dart';

/// Planner dialogs. They only COLLECT input; every rule (baseline, blocks,
/// make-safe, reasons, people) is checked by the R3 callables. New work is
/// planned on its own page (`schedule_work_screen.dart`).

/// Why published work is changed: one tap on a usual reason, or typed. Null
/// when the change is called off.
Future<String?> askChangeReason(BuildContext context, {String? title}) =>
    showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _ReasonSheet(title: title),
    );

class _ReasonSheet extends StatefulWidget {
  const _ReasonSheet({this.title});

  final String? title;

  @override
  State<_ReasonSheet> createState() => _ReasonSheetState();
}

class _ReasonSheetState extends State<_ReasonSheet> {
  final _other = TextEditingController();

  @override
  void dispose() {
    _other.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final reasons = [
      (l10n.pwReasonWeather, Icons.thunderstorm),
      (l10n.pwReasonMaterials, Icons.local_shipping),
      (l10n.pwReasonPeople, Icons.person_off),
      (l10n.pwReasonSafety, Icons.health_and_safety),
      (l10n.pwReasonPlan, Icons.edit_calendar),
    ];
    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          AppSpacing.md,
          0,
          AppSpacing.md,
          AppSpacing.md + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              widget.title ?? l10n.wpChangeReasonTitle,
              style: AppTextStyles.titleLarge,
            ),
            const SizedBox(height: AppSpacing.sm),
            for (final (index, (text, icon)) in reasons.indexed)
              Padding(
                padding: const EdgeInsets.only(bottom: AppSpacing.xs + 2),
                child: ChoiceTile(
                  title: text,
                  icon: icon,
                  color: choicePaletteColor(index),
                  selected: false,
                  onTap: () => Navigator.of(context).pop(text),
                ),
              ),
            const SizedBox(height: AppSpacing.xs),
            TextField(
              controller: _other,
              maxLength: 500,
              textCapitalization: TextCapitalization.sentences,
              decoration: InputDecoration(
                labelText: l10n.pwReasonOther,
                counterText: '',
                border: const OutlineInputBorder(),
              ),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: AppSpacing.sm),
            FilledButton(
              onPressed: _other.text.trim().isEmpty
                  ? null
                  : () => Navigator.of(context).pop(_other.text.trim()),
              child: Text(l10n.sdSaveChange),
            ),
          ],
        ),
      ),
    );
  }
}

/// New days and sub-activities for scheduled work.
typedef ScheduleChange = ({List<String> days, List<String> subActivities});

/// Changes the days and sub-activities of [entry] within its week. Days
/// already worked are not offered: the server keeps them.
Future<ScheduleChange?> showChangeWorkForm(
  BuildContext context, {
  required ScheduleEntry entry,
  required List<String> weekDays,
  required String today,
  List<String> suggestions = const [],
}) {
  final open = [
    for (final day in weekDays)
      if (day.compareTo(today) >= 0) day,
  ];
  final days = {...entry.days.where(open.contains)};
  final selected = [...entry.subActivities];
  final offered = {...suggestions, ...selected}.toList();
  return showDialog<ScheduleChange>(
    context: context,
    builder: (_) => StatefulBuilder(
      builder: (context, setState) {
        final l10n = context.l10n;
        return AlertDialog(
          title: Text(entry.activityName),
          content: SizedBox(
            width: 480,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(l10n.sdWorkDates, style: AppTextStyles.titleLarge),
                  const SizedBox(height: AppSpacing.xs),
                  if (entry.days.any((day) => day.compareTo(today) < 0))
                    Text(l10n.pwPastDays, style: AppTextStyles.bodyMedium),
                  _DayChips(
                    days: open,
                    selected: days,
                    onTap: (day) => setState(() {
                      if (!days.remove(day)) days.add(day);
                    }),
                  ),
                  const SizedBox(height: AppSpacing.md),
                  Text(l10n.pwSubTitle, style: AppTextStyles.titleLarge),
                  const SizedBox(height: AppSpacing.xs),
                  SubActivitiesEditor(suggestions: offered, selected: selected),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: Text(l10n.commonCancel),
            ),
            FilledButton(
              onPressed: days.isEmpty
                  ? null
                  : () => Navigator.of(context).pop((
                      days: days.toList()..sort(),
                      subActivities: selected,
                    )),
              child: Text(l10n.sdSaveChange),
            ),
          ],
        );
      },
    ),
  );
}

/// One day of urgent make-safe work.
typedef MakeSafeWork = ({String day, String foremanUid, String reason});

/// Urgent make-safe work on a BLOCKED [activity]: one day, one Foreman and
/// the reason. Reached only from the blocked activity itself; it never
/// authorises normal work.
Future<MakeSafeWork?> showMakeSafeForm(
  BuildContext context, {
  required CatalogueActivity activity,
  required List<SchedulePerson> foremen,
  required String today,
}) => showDialog<MakeSafeWork>(
  context: context,
  builder: (_) =>
      _MakeSafeDialog(activity: activity, foremen: foremen, today: today),
);

class _MakeSafeDialog extends StatefulWidget {
  const _MakeSafeDialog({
    required this.activity,
    required this.foremen,
    required this.today,
  });

  final CatalogueActivity activity;
  final List<SchedulePerson> foremen;
  final String today;

  @override
  State<_MakeSafeDialog> createState() => _MakeSafeDialogState();
}

class _MakeSafeDialogState extends State<_MakeSafeDialog> {
  late String _day = widget.today;
  String? _foreman;
  final _reason = TextEditingController();

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final foreman = _foreman;
    final reason = _reason.text.trim();
    return AlertDialog(
      title: Text(l10n.wpUrgentMakeSafeWork),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(widget.activity.name, style: AppTextStyles.titleLarge),
              const SizedBox(height: AppSpacing.xs),
              Text(l10n.sdBlockedNote, style: AppTextStyles.bodyMedium),
              const SizedBox(height: AppSpacing.md),
              TextField(
                controller: _reason,
                maxLines: 2,
                decoration: InputDecoration(
                  labelText: l10n.sdUrgentReason,
                  border: const OutlineInputBorder(),
                ),
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: AppSpacing.md),
              _DayChips(
                days: [for (var i = 0; i < 7; i++) addDays(widget.today, i)],
                selected: {_day},
                onTap: (day) => setState(() => _day = day),
              ),
              const SizedBox(height: AppSpacing.md),
              if (widget.foremen.isEmpty)
                Text(l10n.wpNoForemen, style: AppTextStyles.bodyMedium)
              else
                ChoiceList<String>(
                  label: l10n.wpChooseForeman,
                  items: [
                    for (final f in widget.foremen)
                      ChoiceItem(
                        value: f.uid,
                        title: f.name,
                        icon: Icons.engineering,
                      ),
                  ],
                  selected: foreman,
                  onChanged: (uid) => setState(() => _foreman = uid),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.commonCancel),
        ),
        FilledButton(
          onPressed: foreman == null || reason.isEmpty
              ? null
              : () => Navigator.of(
                  context,
                ).pop((day: _day, foremanUid: foreman, reason: reason)),
          child: Text(l10n.pwSave),
        ),
      ],
    );
  }
}

class _DayChips extends StatelessWidget {
  const _DayChips({
    required this.days,
    required this.selected,
    required this.onTap,
  });

  final List<String> days;
  final Set<String> selected;
  final ValueChanged<String> onTap;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: AppSpacing.xs,
    runSpacing: AppSpacing.xs,
    children: [
      for (final day in days)
        FilterChip(
          key: ValueKey('schedule-day-$day'),
          label: Text(dayLabel(context, day)),
          selected: selected.contains(day),
          onSelected: (_) => onTap(day),
        ),
    ],
  );
}
