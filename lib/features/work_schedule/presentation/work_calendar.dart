import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../l10n/l10n.dart';
import '../domain/schedule_models.dart';
import 'work_days.dart';

/// One row of the calendar: a site and its week's work.
typedef CalendarSite = ({String id, String? name, List<PlannedDayWork> work});

/// Colours far enough apart to tell at a glance. Red is kept for urgent work.
const _palette = [
  AppColors.meetings,
  AppColors.hazards,
  AppColors.people,
  AppColors.learning,
  AppColors.reports,
  AppColors.correctiveActions,
  AppColors.warning,
  AppColors.projects,
  AppColors.requirements,
  AppColors.dashboard,
];

String _key(String name) => name.trim().toLowerCase();

/// A colour per activity name, the same on every project. Each name prefers
/// its own colour week after week, and moves to the next free one when two
/// share it; colours repeat only beyond [_palette]'s size.
Map<String, Color> workColors(Iterable<PlannedDayWork> work) {
  final names = {for (final w in work) _key(w.name)}.toList()..sort();
  final colors = <String, Color>{};
  final taken = <int>{};
  for (final name in names) {
    if (taken.length == _palette.length) taken.clear();
    var slot =
        name.codeUnits.fold(0, (h, unit) => (h * 33 + unit) & 0x3fffffff) %
        _palette.length;
    while (!taken.add(slot)) {
      slot = (slot + 1) % _palette.length;
    }
    colors[name] = _palette[slot];
  }
  return colors;
}

/// A week as a colour-coded calendar. On a wide screen: a column per day and
/// a row per site. On a phone: the seven days on top, coloured by their work,
/// and the chosen day's work below.
class WorkCalendar extends StatefulWidget {
  const WorkCalendar({
    super.key,
    required this.weekStart,
    required this.sites,
    this.today,
    this.onOpenSite,
  });

  /// The week's Monday, `YYYY-MM-DD`.
  final String weekStart;

  /// Marked on the calendar, and the day a phone opens on.
  final String? today;
  final List<CalendarSite> sites;
  final ValueChanged<String>? onOpenSite;

  @override
  State<WorkCalendar> createState() => _WorkCalendarState();
}

class _WorkCalendarState extends State<WorkCalendar> {
  /// The day tapped on a phone; ignored once another week is shown.
  String? _picked;

  Map<String, Color> _colors = const {};

  Color _colorOf(PlannedDayWork work) =>
      work.urgent ? AppColors.stop : _colors[_key(work.name)]!;

  List<String> get _days => [
    for (var i = 0; i < 7; i++) addDays(widget.weekStart, i),
  ];

  List<PlannedDayWork> _on(CalendarSite site, String day) => [
    for (final w in site.work)
      if (w.days.contains(day)) w,
  ];

  @override
  Widget build(BuildContext context) {
    _colors = workColors([for (final site in widget.sites) ...site.work]);
    return LayoutBuilder(
      builder: (context, box) =>
          box.maxWidth >= 720 ? _grid(context) : _dayView(context),
    );
  }

  String _weekday(BuildContext context, String day) => MaterialLocalizations.of(
    context,
  ).narrowWeekdays[DateTime.parse('${day}T00:00:00Z').weekday % 7];

  Widget _grid(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final named = widget.sites.any((s) => s.name != null);
    return Table(
      key: const ValueKey('work-calendar-grid'),
      border: TableBorder.all(
        color: scheme.outlineVariant,
        borderRadius: BorderRadius.circular(AppSpacing.sm),
      ),
      columnWidths: {if (named) 0: const FlexColumnWidth(1.3)},
      children: [
        TableRow(
          children: [
            if (named) const SizedBox.shrink(),
            for (final day in _days)
              Container(
                color: day == widget.today ? scheme.primaryContainer : null,
                padding: const EdgeInsets.all(AppSpacing.xs),
                child: Text(
                  dayLabel(context, day),
                  textAlign: TextAlign.center,
                  style: AppTextStyles.label,
                ),
              ),
          ],
        ),
        for (final site in widget.sites)
          TableRow(
            children: [
              if (named)
                InkWell(
                  onTap: _open(site),
                  child: Padding(
                    padding: const EdgeInsets.all(AppSpacing.sm),
                    child: Text(site.name ?? '', style: AppTextStyles.label),
                  ),
                ),
              for (final day in _days)
                Padding(
                  padding: const EdgeInsets.all(AppSpacing.xs),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final work in _on(site, day))
                        _Block(
                          work: work,
                          color: _colorOf(work),
                          onTap: _open(site),
                        ),
                    ],
                  ),
                ),
            ],
          ),
      ],
    );
  }

  VoidCallback? _open(CalendarSite site) {
    final open = widget.onOpenSite;
    return open == null ? null : () => open(site.id);
  }

  Widget _dayView(BuildContext context) {
    final l10n = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final days = _days;
    final byDay = {
      for (final day in days)
        day: [for (final site in widget.sites) ..._on(site, day)],
    };
    final selected = days.contains(_picked)
        ? _picked!
        : days.contains(widget.today)
        ? widget.today!
        : days.firstWhere((d) => byDay[d]!.isNotEmpty, orElse: () => days[0]);
    return Column(
      key: const ValueKey('work-calendar-days'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final day in days)
              Expanded(
                child: Semantics(
                  button: true,
                  selected: day == selected,
                  label:
                      '${dayLabel(context, day)}, '
                      '${l10n.pwActivitiesCount(byDay[day]!.length)}',
                  excludeSemantics: true,
                  onTap: () => setState(() => _picked = day),
                  child: InkWell(
                    key: ValueKey('calendar-day-$day'),
                    borderRadius: BorderRadius.circular(AppSpacing.sm),
                    onTap: () => setState(() => _picked = day),
                    child: Container(
                      constraints: const BoxConstraints(minHeight: 64),
                      padding: const EdgeInsets.symmetric(
                        vertical: AppSpacing.xs,
                      ),
                      decoration: BoxDecoration(
                        color: day == selected ? scheme.primaryContainer : null,
                        borderRadius: BorderRadius.circular(AppSpacing.sm),
                        border: day == widget.today
                            ? Border.all(color: scheme.primary, width: 2)
                            : null,
                      ),
                      child: Column(
                        children: [
                          Text(
                            _weekday(context, day),
                            style: AppTextStyles.label,
                          ),
                          Text(
                            '${int.parse(day.substring(8))}',
                            style: AppTextStyles.titleLarge,
                          ),
                          Wrap(
                            alignment: WrapAlignment.center,
                            spacing: 2,
                            runSpacing: 2,
                            children: [
                              for (final color in {
                                for (final w in byDay[day]!) _colorOf(w),
                              }.take(4))
                                Container(
                                  width: 8,
                                  height: 8,
                                  decoration: BoxDecoration(
                                    color: color,
                                    shape: BoxShape.circle,
                                  ),
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: AppSpacing.sm),
        Text(dayLabel(context, selected), style: AppTextStyles.titleLarge),
        const SizedBox(height: AppSpacing.xs),
        if (byDay[selected]!.isEmpty)
          Text(l10n.pwActivitiesCount(0), style: AppTextStyles.bodyMedium),
        for (final site in widget.sites)
          for (final work in _on(site, selected))
            _Block(
              work: work,
              color: _colorOf(work),
              siteName: site.name,
              large: true,
              onTap: _open(site),
            ),
      ],
    );
  }
}

/// One activity on one day. Its name is always written: the colour only
/// helps the eye.
class _Block extends StatelessWidget {
  const _Block({
    required this.work,
    required this.color,
    this.siteName,
    this.large = false,
    this.onTap,
  });

  final PlannedDayWork work;
  final Color color;
  final String? siteName;
  final bool large;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final ink = AppColors.onColor(color);
    final notes = [
      ?siteName,
      if (work.urgent) l10n.pwUrgent,
      if (work.needsForeman) l10n.pwNeedsForeman,
    ];
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.xs),
      child: Material(
        color: color,
        borderRadius: BorderRadius.circular(6),
        child: InkWell(
          borderRadius: BorderRadius.circular(6),
          onTap: onTap,
          child: Container(
            constraints: BoxConstraints(minHeight: large ? 48 : 28),
            padding: EdgeInsets.symmetric(
              horizontal: large ? AppSpacing.md : AppSpacing.xs,
              vertical: AppSpacing.xs,
            ),
            alignment: Alignment.centerLeft,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  work.name,
                  maxLines: large ? null : 2,
                  overflow: large ? null : TextOverflow.ellipsis,
                  style: AppTextStyles.label.copyWith(
                    color: ink,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (notes.isNotEmpty)
                  Text(
                    notes.join(' · '),
                    style: AppTextStyles.label.copyWith(color: ink),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
