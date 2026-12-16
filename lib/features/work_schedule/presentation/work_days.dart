import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../l10n/l10n.dart';

// Work dates are plain `YYYY-MM-DD` days in the site's own time zone; they
// are handled in UTC here so no phone's clock can move them.

DateTime _parse(String day) => DateTime.parse('${day}T00:00:00Z');
String _format(DateTime date) => date.toIso8601String().substring(0, 10);

/// The day [count] days after [day].
String addDays(String day, int count) =>
    _format(_parse(day).add(Duration(days: count)));

/// The Monday of [day]'s week.
String mondayOfDay(String day) => addDays(day, 1 - _parse(day).weekday);

/// "Tue, Dec 1" in the user's language.
String dayLabel(BuildContext context, String day) {
  final date = DateTime.tryParse(day);
  return date == null
      ? day
      : MaterialLocalizations.of(context).formatMediumDate(date);
}

String daysLabel(BuildContext context, Iterable<String> days) =>
    days.map((day) => dayLabel(context, day)).join(' · ');

/// A month calendar on which ANY number of days are tapped on and off, from
/// [today] on — this week, tomorrow or months ahead.
class WorkDaysPicker extends StatefulWidget {
  const WorkDaysPicker({
    super.key,
    required this.today,
    required this.selected,
    required this.onChanged,
  });

  final String today;
  final Set<String> selected;
  final ValueChanged<Set<String>> onChanged;

  @override
  State<WorkDaysPicker> createState() => _WorkDaysPickerState();
}

class _WorkDaysPickerState extends State<WorkDaysPicker> {
  late DateTime _month = () {
    final first =
        (widget.selected.toList()..sort()).firstOrNull ?? widget.today;
    final date = _parse(first);
    return DateTime.utc(date.year, date.month);
  }();

  void _toggleAll(List<String> days) {
    final next = {...widget.selected};
    if (next.containsAll(days)) {
      next.removeAll(days);
    } else {
      next.addAll(days);
      final first = _parse(days.first);
      _month = DateTime.utc(first.year, first.month);
    }
    widget.onChanged(next);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final words = MaterialLocalizations.of(context);
    final today = widget.today;
    final monday = mondayOfDay(today);
    final tomorrow = addDays(today, 1);
    final shortcuts = <(String, List<String>)>[
      (l10n.pwToday, [today]),
      (l10n.pwTomorrow, [tomorrow]),
      (
        l10n.pwRestOfWeek,
        [
          for (var i = 0; i < 6; i++)
            if (addDays(monday, i).compareTo(today) >= 0) addDays(monday, i),
        ],
      ),
      (l10n.pwNextWeek, [for (var i = 7; i < 13; i++) addDays(monday, i)]),
    ];
    final length = DateTime.utc(_month.year, _month.month + 1, 0).day;
    final blanks = _month.weekday - 1;
    final thisMonth = _parse(today);
    final canGoBack = _month.isAfter(
      DateTime.utc(thisMonth.year, thisMonth.month),
    );
    Widget cell(int index) {
      final number = index - blanks + 1;
      if (number < 1 || number > length) return const SizedBox(height: 44);
      final day = _format(DateTime.utc(_month.year, _month.month, number));
      return _DayCell(
        key: ValueKey('day-$day'),
        number: number,
        label: words.formatFullDate(DateTime.parse(day)),
        selected: widget.selected.contains(day),
        isToday: day == today,
        onTap: day.compareTo(today) < 0 ? null : () => _toggleAll([day]),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.xs,
          children: [
            for (final (label, days) in shortcuts)
              if (days.isNotEmpty)
                FilterChip(
                  label: Text(label),
                  selected: widget.selected.containsAll(days),
                  onSelected: (_) => _toggleAll(days),
                ),
            if (widget.selected.isNotEmpty)
              ActionChip(
                avatar: const Icon(Icons.clear, size: 18),
                label: Text(l10n.pwClearDays),
                onPressed: () => widget.onChanged({}),
              ),
          ],
        ),
        const SizedBox(height: AppSpacing.sm),
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460),
            child: Column(
              children: [
                Row(
                  children: [
                    IconButton(
                      tooltip: l10n.pwPrevMonth,
                      icon: const Icon(Icons.chevron_left),
                      onPressed: canGoBack
                          ? () => setState(
                              () => _month = DateTime.utc(
                                _month.year,
                                _month.month - 1,
                              ),
                            )
                          : null,
                    ),
                    Expanded(
                      child: Text(
                        words.formatMonthYear(_month),
                        textAlign: TextAlign.center,
                        style: AppTextStyles.titleLarge,
                      ),
                    ),
                    IconButton(
                      tooltip: l10n.pwNextMonth,
                      icon: const Icon(Icons.chevron_right),
                      onPressed: () => setState(
                        () => _month = DateTime.utc(
                          _month.year,
                          _month.month + 1,
                        ),
                      ),
                    ),
                  ],
                ),
                ExcludeSemantics(
                  child: Row(
                    children: [
                      for (var i = 1; i <= 7; i++)
                        Expanded(
                          child: Text(
                            words.narrowWeekdays[i % 7],
                            textAlign: TextAlign.center,
                            style: AppTextStyles.label,
                          ),
                        ),
                    ],
                  ),
                ),
                for (var week = 0; week * 7 < blanks + length; week++)
                  Row(
                    children: [
                      for (var i = 0; i < 7; i++)
                        Expanded(child: cell(week * 7 + i)),
                    ],
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _DayCell extends StatelessWidget {
  const _DayCell({
    super.key,
    required this.number,
    required this.label,
    required this.selected,
    required this.isToday,
    required this.onTap,
  });

  final int number;
  final String label;
  final bool selected;
  final bool isToday;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    const color = AppColors.projects;
    return Semantics(
      label: label,
      button: true,
      selected: selected,
      enabled: onTap != null,
      excludeSemantics: true,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.all(2),
        child: Material(
          color: selected ? color : Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
            side: isToday
                ? const BorderSide(color: color, width: 2)
                : BorderSide.none,
          ),
          child: InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: onTap,
            child: SizedBox(
              height: 40,
              child: Center(
                child: Text(
                  '$number',
                  textScaler: MediaQuery.textScalerOf(
                    context,
                  ).clamp(maxScaleFactor: 1.4),
                  style: AppTextStyles.bodyLarge.copyWith(
                    fontWeight: selected ? FontWeight.w800 : FontWeight.w500,
                    color: selected
                        ? AppColors.onColor(color)
                        : onTap == null
                        ? scheme.onSurface.withValues(alpha: 0.35)
                        : scheme.onSurface,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
