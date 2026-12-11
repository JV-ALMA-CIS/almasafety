import 'package:intl/intl.dart';

import '../../../l10n/l10n.dart';
import '../../man_hours/domain/man_hours.dart';
import '../domain/whats_due.dart';

/// PHASE 3c: a "What's due" line worded in [l10n]'s language, from the
/// item's structured fields. Site names and incident reporting step labels
/// are shown as recorded — never translated.
({String title, String? detail}) localizedDueText(
  AppLocalizations l10n,
  DueItem item,
) {
  final sites = item.siteNames.join(', ');
  final steps = item.stepLabels.join('; ');
  String? dueText() {
    final due = item.dueDate;
    if (due == null) return null;
    final day = _format(l10n, DateFormat.MMMd, due) ?? shortDay(due);
    return item.overdue ? l10n.dueOverdueWasDue(day) : l10n.dueOn(day);
  }

  String monthText() {
    final month = item.month;
    if (month == null) return '';
    final parts = month.split('-');
    final year = int.tryParse(parts.first);
    final number = parts.length == 2 ? int.tryParse(parts[1]) : null;
    if (year == null || number == null) return monthLabel(month);
    return _format(l10n, DateFormat.yMMMM, DateTime(year, number)) ??
        monthLabel(month);
  }

  String? joined(List<String?> parts) {
    final present = [
      for (final p in parts)
        if (p != null && p.isNotEmpty) p,
    ];
    return present.isEmpty ? null : present.join(' · ');
  }

  return switch (item.kind) {
    DueKind.incidentReportsOverdue => (
      title: l10n.dueIncidentStepsOverdue(item.count),
      detail: steps.isEmpty ? null : steps,
    ),
    DueKind.incidentReportingNotSet => (
      title: l10n.dueIncidentLevelNotSet(item.count),
      detail: l10n.dueIncidentLevelNotSetDetail,
    ),
    DueKind.incidentReportsDueSoon => (
      title: l10n.dueIncidentStepsDueSoon(item.count),
      detail: steps.isEmpty ? null : steps,
    ),
    DueKind.manHoursNotEntered => (
      title: l10n.dueManHoursNotEntered(monthText()),
      detail: joined([sites, dueText()]),
    ),
    DueKind.manHoursNotReported => (
      title: l10n.dueManHoursNotReported(monthText()),
      detail: dueText(),
    ),
    DueKind.inspectionsToSignOff => (
      title: l10n.dueInspectionsToSignOff(item.count),
      detail: null,
    ),
    DueKind.inspectionsInProgress => (
      title: l10n.dueInspectionsInProgress(item.count),
      detail: null,
    ),
    DueKind.dailyInspectionNotDone => (
      title: l10n.dueDailyInspectionNotDone,
      detail: sites.isEmpty ? null : sites,
    ),
    DueKind.weeklyMeetingNotHeld => (
      title: l10n.dueWeeklyMeetingNotHeld,
      detail: joined([sites, l10n.dueWeeklySchedule]),
    ),
    DueKind.monthlyMeetingNotHeld => (
      title: l10n.dueMonthlyMeetingNotHeld,
      detail: l10n.dueMonthlySchedule,
    ),
    DueKind.ahasToAccept => (
      title: l10n.dueAhasToAccept(item.count),
      detail: null,
    ),
    DueKind.openDeficiencies => (
      title: l10n.dueOpenDeficiencies(item.count),
      detail: l10n.dueOpenDeficienciesDetail,
    ),
    // Not produced any more (see computeDueItems); kept as written.
    DueKind.noChecklists => (title: item.title, detail: item.detail),
  };
}

/// [date] formatted for [l10n]'s locale, or null when that locale's date
/// data is not loaded (a bare widget under test) — the caller then falls
/// back to the English wording.
String? _format(
  AppLocalizations l10n,
  DateFormat Function([String? locale]) pattern,
  DateTime date,
) {
  try {
    return pattern(l10n.localeName).format(date);
  } on Object {
    return null;
  }
}
