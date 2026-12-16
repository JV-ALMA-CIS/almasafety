import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jva_safety/core/theme/app_colors.dart';
import 'package:jva_safety/features/work_schedule/domain/schedule_models.dart';
import 'package:jva_safety/features/work_schedule/presentation/work_calendar.dart';

import '../../helpers/test_locale.dart';

const _monday = '2026-12-14';
const _scaffold = PlannedDayWork(
  name: 'SYNTHETIC scaffold',
  days: ['2026-12-14', '2026-12-15'],
);
const _wiring = PlannedDayWork(
  name: 'SYNTHETIC wiring',
  days: ['2026-12-16'],
  urgent: true,
  needsForeman: true,
);

Future<List<String>> _pump(WidgetTester tester, {required Size size}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final opened = <String>[];
  await tester.pumpWidget(
    MaterialApp(
      locale: TestLocale.locale,
      supportedLocales: TestLocale.supported,
      localizationsDelegates: TestLocale.delegates,
      builder: TestLocale.builder,
      home: Scaffold(
        body: SingleChildScrollView(
          child: WorkCalendar(
            weekStart: _monday,
            today: '2026-12-16',
            sites: const [
              (id: 'a', name: 'Site A', work: [_scaffold]),
              (id: 'b', name: 'Site B', work: [_wiring, _scaffold]),
            ],
            onOpenSite: opened.add,
          ),
        ),
      ),
    ),
  );
  return opened;
}

void main() {
  test('each activity has its own colour, the same on every project', () {
    final colors = workColors([
      for (final name in [
        'Scaffolding',
        'Painting',
        'Plumbing',
        'Roofing',
        'Excavation',
        'Electrical wiring',
        'scaffolding ',
      ])
        PlannedDayWork(name: name, days: const []),
    ]);
    expect(colors, hasLength(6));
    expect(colors.values.toSet(), hasLength(6));
    expect(colors.values, isNot(contains(AppColors.stop)));
    // More activities than colours still works.
    expect(
      workColors([
        for (var i = 0; i < 25; i++)
          PlannedDayWork(name: 'w$i', days: const []),
      ]),
      hasLength(25),
    );
  });

  testWidgets('wide screen: a row per project, a column per day', (
    tester,
  ) async {
    final opened = await _pump(tester, size: const Size(1100, 800));
    final urgent = tester.widget<Material>(
      find
          .ancestor(
            of: find.text('SYNTHETIC wiring'),
            matching: find.byType(Material),
          )
          .first,
    );
    expect(urgent.color, AppColors.stop);
    expect(find.text('SYNTHETIC scaffold'), findsNWidgets(4));
    expect(find.text('Urgent · Needs a Foreman'), findsOneWidget);
    await tester.tap(find.text('Site B'));
    expect(opened, ['b']);
  });

  testWidgets('phone: opens on today; tapping a day shows its work', (
    tester,
  ) async {
    final opened = await _pump(tester, size: const Size(320, 800));
    expect(find.text('SYNTHETIC wiring'), findsOneWidget);
    expect(find.text('SYNTHETIC scaffold'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('calendar-day-2026-12-14')));
    await tester.pump();
    expect(find.text('SYNTHETIC scaffold'), findsNWidgets(2));
    await tester.tap(find.text('SYNTHETIC scaffold').first);
    expect(opened, ['a']);
    await tester.tap(find.byKey(const ValueKey('calendar-day-2026-12-20')));
    await tester.pump();
    expect(find.text('No work planned'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
