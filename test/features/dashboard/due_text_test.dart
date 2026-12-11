import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:jva_safety/features/dashboard/domain/whats_due.dart';
import 'package:jva_safety/features/dashboard/presentation/due_text.dart';
import 'package:jva_safety/l10n/generated/app_localizations.dart';

/// PHASE 3c: "What's due" lines are worded in the user's language from the
/// item's structured fields, while site names and incident reporting step
/// labels — operational records — are shown exactly as recorded.
void main() {
  final en = lookupAppLocalizations(const Locale('en'));
  final sw = lookupAppLocalizations(const Locale('sw'));

  setUpAll(() async {
    await initializeDateFormatting('en');
    await initializeDateFormatting('sw');
  });

  DueItem item(
    DueKind kind, {
    int count = 0,
    String? month,
    DateTime? dueDate,
    bool overdue = false,
    List<String> siteNames = const [],
    List<String> stepLabels = const [],
  }) => DueItem(
    kind: kind,
    title: 'English title',
    count: count,
    month: month,
    dueDate: dueDate,
    overdue: overdue,
    siteNames: siteNames,
    stepLabels: stepLabels,
  );

  test('every current kind has its own wording in each language', () {
    for (final kind in DueKind.values) {
      if (kind == DueKind.noChecklists) continue; // no longer produced
      final due = item(
        kind,
        count: 2,
        month: '2026-11',
        dueDate: DateTime(2026, 12, 10),
        siteNames: const ['Ruiru Yard'],
        stepLabels: const ['Notify the client'],
      );
      final english = localizedDueText(en, due);
      final kiswahili = localizedDueText(sw, due);
      expect(english.title, isNot('English title'), reason: '$kind');
      expect(kiswahili.title, isNot(english.title), reason: '$kind');
      expect(kiswahili.title, isNot(contains('{')), reason: '$kind');
    }
  });

  test('counts use each language\'s plural forms', () {
    expect(
      localizedDueText(en, item(DueKind.inspectionsToSignOff, count: 1)).title,
      isNot(
        localizedDueText(
          en,
          item(DueKind.inspectionsToSignOff, count: 3),
        ).title,
      ),
    );
    final sw3 = localizedDueText(
      sw,
      item(DueKind.inspectionsToSignOff, count: 3),
    ).title;
    expect(sw3, contains('3'));
  });

  test('site names and step labels are shown as recorded', () {
    final daily = localizedDueText(
      sw,
      item(DueKind.dailyInspectionNotDone, siteNames: const ['Ruiru Yard']),
    );
    expect(daily.detail, 'Ruiru Yard');

    final steps = localizedDueText(
      sw,
      item(
        DueKind.incidentReportsOverdue,
        count: 2,
        stepLabels: const ['Notify the client', 'File the DOSHS form'],
      ),
    );
    expect(steps.detail, 'Notify the client; File the DOSHS form');
  });

  test('the man-hours month and due date are written in the language', () {
    final due = item(
      DueKind.manHoursNotEntered,
      month: '2026-11',
      dueDate: DateTime(2026, 12, 10),
      siteNames: const ['Ruiru Yard'],
    );
    final english = localizedDueText(en, due);
    final kiswahili = localizedDueText(sw, due);
    expect(english.title, contains('November 2026'));
    expect(kiswahili.title, isNot(contains('November')));
    expect(kiswahili.title, contains('2026'));
    expect(kiswahili.detail, startsWith('Ruiru Yard · '));
  });
}
