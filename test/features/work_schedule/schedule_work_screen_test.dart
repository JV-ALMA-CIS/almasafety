import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jva_safety/core/errors/app_exception.dart';
import 'package:jva_safety/features/work_schedule/data/schedule_service.dart';
import 'package:jva_safety/features/work_schedule/domain/schedule_models.dart';
import 'package:jva_safety/features/work_schedule/presentation/schedule_work_screen.dart';
import 'package:jva_safety/features/work_schedule/presentation/work_days.dart';

import '../../helpers/test_locale.dart';

/// Planning work on one page. ALL MATERIAL IS SYNTHETIC. The page holds no
/// rules: these tests check what it offers and exactly what it sends.

/// A Wednesday.
const _today = '2026-12-16';

CatalogueActivity _activity(
  String id,
  String name, {
  String package = 'SYNTHETIC structure',
  List<String> blocks = const [],
  List<String> subs = const [],
}) => CatalogueActivity(
  activityItemId: id,
  name: name,
  blockMessages: blocks,
  requirements: ActivityRequirements(workPackageName: package),
  subActivities: subs,
);

final _catalogue = ScheduleCatalogue(
  activities: [
    _activity('a-1', 'SYNTHETIC scaffolding', subs: ['SYNTHETIC base']),
    _activity('a-2', 'SYNTHETIC wiring'),
    _activity('a-3', 'SYNTHETIC digging', blocks: ['SYNTHETIC stop']),
  ],
  foremen: const [],
  workers: const [],
);

const _crews = SiteCrews(
  siteId: 'site-1',
  projectId: 'p-1',
  foremen: [
    SchedulePerson(uid: 'f-1', name: 'Faith Foreman'),
    SchedulePerson(uid: 'f-2', name: 'Fred Foreman'),
  ],
  workers: [
    CrewWorker(uid: 'w-1', name: 'Wanjiru', primaryForemanUid: 'f-1'),
    CrewWorker(uid: 'w-2', name: 'Wekesa', primaryForemanUid: 'f-1'),
  ],
);

class _FakeService extends ScheduleService {
  _FakeService([
    this.result = const PlannedWorkResult(
      created: 2,
      weeks: ['2026-12-14'],
      unpublished: ['2026-12-14'],
    ),
  ]);

  PlannedWorkResult result;
  bool offline = false;
  final sent = <Map<String, Object?>>[];
  final submissions = <String>[];
  final calls = <String>[];

  @override
  Future<PlannedWorkResult> scheduleWork({
    required String organizationId,
    required String siteId,
    required String submissionId,
    required List<PlannedWork> work,
    required List<String> days,
    required bool urgent,
  }) async {
    submissions.add(submissionId);
    if (offline) throw const DataException('SYNTHETIC offline');
    sent.add({
      'work': [for (final w in work) w.toMap()],
      'days': days,
      'urgent': urgent,
    });
    return result;
  }

  @override
  Future<void> issueWeek(String org, String scheduleId) async {
    calls.add('issue:$scheduleId');
  }

  @override
  Future<void> openWeek(String org, String siteId, String weekStart) async {
    calls.add('open:$weekStart');
    throw const DataException('That week is already open.');
  }

  @override
  Future<void> scheduleActivity({
    required String organizationId,
    required String scheduleId,
    required String activityItemId,
    required List<String> days,
    String? foremanUid,
    String? ganttRunId,
    String? ganttProposalId,
    bool makeSafe = false,
    String? reason,
  }) async {
    calls.add(
      'single:$scheduleId:$activityItemId:${days.join(",")}:$foremanUid:'
      '$makeSafe:$reason',
    );
  }
}

/// What the page returned when it closed: 'open' while it is still shown.
String? _popped = 'open';

Future<void> _pump(
  WidgetTester tester,
  _FakeService service, {
  ScheduleCatalogue? catalogue,
  bool narrow = false,
}) async {
  _popped = 'open';
  if (narrow) {
    TestLocale.narrowPhone(tester, height: 5000);
  } else {
    tester.view.physicalSize = const Size(1000, 3000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
  }
  await tester.pumpWidget(
    MaterialApp(
      locale: TestLocale.locale,
      supportedLocales: TestLocale.supported,
      localizationsDelegates: TestLocale.delegates,
      builder: TestLocale.builder,
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () async {
              _popped = await Navigator.of(context).push<String>(
                MaterialPageRoute(
                  builder: (_) => ScheduleWorkScreen(
                    organizationId: 'org',
                    siteId: 'site-1',
                    siteName: 'SYNTHETIC site',
                    today: _today,
                    catalogue: catalogue ?? _catalogue,
                    crews: _crews,
                    service: service,
                  ),
                ),
              );
            },
            child: const Text('go'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('go'));
  await tester.pumpAndSettle();
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Future<void> _tapKey(WidgetTester tester, String key) =>
    _tap(tester, find.byKey(ValueKey(key)));

bool _canSave(WidgetTester tester) =>
    tester
        .widget<FilledButton>(find.byKey(const ValueKey('save-work')))
        .onPressed !=
    null;

void main() {
  test('week arithmetic stays on calendar days', () {
    expect(mondayOfDay('2026-12-16'), '2026-12-14');
    expect(mondayOfDay('2026-12-20'), '2026-12-14');
    expect(addDays('2026-12-31', 1), '2027-01-01');
  });

  testWidgets('several activities, days and Foremen go in one submission, '
      'with no worker picked', (tester) async {
    final service = _FakeService();
    await _pump(tester, service);
    expect(_canSave(tester), isFalse);
    expect(find.text('Choose the work'), findsOneWidget);

    await _tapKey(tester, 'work-a-1');
    await _tapKey(tester, 'work-a-2');
    expect(find.text('Choose the days'), findsOneWidget);
    // A saved sub-activity is one tap; a new one is typed and added.
    await _tap(tester, find.widgetWithText(FilterChip, 'SYNTHETIC base'));
    final scaffold = find.byKey(const ValueKey('chosen-a-1'));
    await tester.enterText(
      find.descendant(of: scaffold, matching: find.byType(TextField)),
      'SYNTHETIC lift one',
    );
    await _tap(
      tester,
      find.descendant(of: scaffold, matching: find.text('Add')),
    );

    await _tap(tester, find.text('Tomorrow'));
    await _tapKey(tester, 'day-2026-12-22');
    expect(find.text('Crew: 2 workers'), findsOneWidget);
    await _tap(tester, find.text('Faith Foreman'));
    await _tap(tester, find.text('Fred Foreman'));
    await _tapKey(tester, 'urgent');
    expect(find.text('2 activities · 2 days · 2 Foremen'), findsOneWidget);

    await _tapKey(tester, 'save-work');
    expect(service.sent.single, {
      'work': [
        {
          'activityItemId': 'a-1',
          'subActivities': ['SYNTHETIC base', 'SYNTHETIC lift one'],
          'foremanUids': ['f-1', 'f-2'],
        },
        {
          'activityItemId': 'a-2',
          'subActivities': <String>[],
          'foremanUids': ['f-1', 'f-2'],
        },
      ],
      'days': ['2026-12-17', '2026-12-22'],
      'urgent': true,
    });
    // The crews cannot see a draft: publishing is one tap from here.
    expect(find.text('2 jobs added to the schedule'), findsOneWidget);
    await _tap(tester, find.text('Publish and tell the crews'));
    expect(service.calls, ['issue:site-1_2026-12-14']);
    expect(_popped, '2026-12-14');
  });

  testWidgets('each activity can have its own Foremen', (tester) async {
    final service = _FakeService();
    await _pump(tester, service);
    await _tapKey(tester, 'work-a-1');
    expect(find.byKey(const ValueKey('each-own')), findsNothing);
    await _tapKey(tester, 'work-a-2');
    await _tap(tester, find.text('Today'));
    await _tapKey(tester, 'each-own');
    for (final (list, name) in [
      ('foremen-a-1', 'Faith Foreman'),
      ('foremen-a-2', 'Fred Foreman'),
    ]) {
      await _tap(
        tester,
        find.descendant(
          of: find.byKey(ValueKey(list)),
          matching: find.text(name),
        ),
      );
    }
    await _tapKey(tester, 'save-work');
    expect(
      [
        for (final w in service.sent.single['work']! as List)
          (w as Map)['foremanUids'],
      ],
      [
        ['f-1'],
        ['f-2'],
      ],
    );
  });

  testWidgets('work that is not in the list is typed in; a name the plan '
      'has uses the plan', (tester) async {
    final service = _FakeService();
    await _pump(tester, service);
    for (final name in ['Clear the yard', 'synthetic WIRING']) {
      final field = find.byKey(const ValueKey('own-work'));
      await tester.enterText(
        find.descendant(of: field, matching: find.byType(TextField)),
        name,
      );
      await _tap(
        tester,
        find.descendant(of: field, matching: find.text('Add')),
      );
    }
    expect(find.text('Chosen: 2 activities'), findsOneWidget);
    expect(find.textContaining('goes to the Safety Officer'), findsOneWidget);
    await _tap(tester, find.text('Today'));
    await _tapKey(tester, 'save-work');
    final work = service.sent.single['work']! as List;
    expect((work[0] as Map)['name'], 'Clear the yard');
    expect((work[1] as Map)['activityItemId'], 'a-2');
    // Without a Foreman it is saved, but cannot be published from here.
    expect(find.text('Publish and tell the crews'), findsNothing);
    await _tap(tester, find.text('Done'));
    expect(_popped, '2026-12-14');
  });

  testWidgets('the calendar takes any day from today on, in any month', (
    tester,
  ) async {
    await _pump(tester, _FakeService());
    InkWell day(String d) => tester.widget<InkWell>(
      find.descendant(
        of: find.byKey(ValueKey('day-$d')),
        matching: find.byType(InkWell),
      ),
    );
    expect(day('2026-12-15').onTap, isNull);
    expect(day('2026-12-16').onTap, isNotNull);
    expect(day('2026-12-27').onTap, isNotNull);
    await _tap(tester, find.byTooltip('Next month'));
    expect(find.text('January 2027'), findsOneWidget);
    expect(day('2027-01-01').onTap, isNotNull);

    await _tap(tester, find.text('Rest of this week'));
    await _tap(tester, find.text('Next week (Mon–Sat)'));
    expect(
      tester.widget<WorkDaysPicker>(find.byType(WorkDaysPicker)).selected,
      {
        for (final d in [16, 17, 18, 19, 21, 22, 23, 24, 25, 26]) '2026-12-$d',
      },
    );
    await _tap(tester, find.text('Clear days'));
    expect(
      tester.widget<WorkDaysPicker>(find.byType(WorkDaysPicker)).selected,
      isEmpty,
    );
  });

  testWidgets('what was not saved is named with its reason, and the page '
      'stays open to correct it', (tester) async {
    final service = _FakeService(
      const PlannedWorkResult(
        created: 0,
        skipped: [
          (
            activity: 'SYNTHETIC wiring',
            foreman: 'Faith Foreman',
            reason: 'SYNTHETIC reason',
          ),
        ],
        leftOut: ['Wekesa'],
      ),
    );
    await _pump(tester, service);
    await _tapKey(tester, 'work-a-2');
    await _tap(tester, find.text('Today'));
    await _tapKey(tester, 'save-work');
    expect(find.text('Nothing was added'), findsOneWidget);
    expect(
      find.text('SYNTHETIC wiring · Faith Foreman: SYNTHETIC reason'),
      findsOneWidget,
    );
    expect(find.textContaining('Wekesa'), findsOneWidget);
    await _tap(tester, find.text('Done'));
    expect(_popped, 'open');
    expect(find.text('Chosen: 1 activity'), findsOneWidget);
  });

  testWidgets('a retry after a lost connection is the same submission; a '
      'changed form is a new one', (tester) async {
    final service = _FakeService()..offline = true;
    await _pump(tester, service);
    await _tapKey(tester, 'work-a-2');
    await _tap(tester, find.text('Today'));
    await _tapKey(tester, 'save-work');
    await _tapKey(tester, 'save-work');
    await _tap(tester, find.text('Tomorrow'));
    await _tapKey(tester, 'save-work');
    expect(service.submissions[1], service.submissions[0]);
    expect(service.submissions[2], isNot(service.submissions[0]));
    expect(_popped, 'open');
  });

  testWidgets('blocked work cannot be chosen; make-safe starts from it', (
    tester,
  ) async {
    final service = _FakeService();
    await _pump(tester, service);
    await _tapKey(tester, 'work-a-3');
    expect(find.textContaining('Chosen'), findsNothing);
    await _tap(tester, find.text('Urgent make-safe work'));
    final dialog = find.byType(AlertDialog);
    await tester.enterText(
      find.descendant(of: dialog, matching: find.byType(TextField)),
      'SYNTHETIC loose panel',
    );
    await _tap(
      tester,
      find.descendant(of: dialog, matching: find.text('Faith Foreman')),
    );
    await _tap(
      tester,
      find.descendant(of: dialog, matching: find.text('Schedule')),
    );
    expect(
      service.calls.last,
      'single:site-1_2026-12-14:a-3:$_today:f-1:true:SYNTHETIC loose panel',
    );
  });

  testWidgets('a long list opens by work package and can be searched', (
    tester,
  ) async {
    await _pump(
      tester,
      _FakeService(),
      catalogue: ScheduleCatalogue(
        activities: [
          for (var i = 0; i < 40; i++)
            _activity('a-$i', 'SYNTHETIC work $i', package: 'WP ${i % 4}'),
        ],
        foremen: const [],
        workers: const [],
      ),
    );
    expect(find.byKey(const ValueKey('work-a-0')), findsNothing);
    await _tap(tester, find.text('WP 0'));
    await _tapKey(tester, 'work-a-0');
    expect(find.text('1 / 10'), findsOneWidget);
    await tester.enterText(
      find.byKey(const ValueKey('search-work')),
      'work 33',
    );
    await tester.pumpAndSettle();
    await _tapKey(tester, 'work-a-33');
    expect(find.text('Chosen: 2 activities'), findsOneWidget);
  });

  testWidgets('leaving with work chosen asks first', (tester) async {
    await _pump(tester, _FakeService());
    await _tapKey(tester, 'work-a-1');
    await _tap(tester, find.byType(BackButton));
    await _tap(tester, find.text('Stay'));
    expect(_popped, 'open');
    await _tap(tester, find.byType(BackButton));
    await _tap(tester, find.text('Leave'));
    expect(_popped, isNull);
  });

  testWidgets('works in Kiswahili at 320px with large text', (tester) async {
    TestLocale.use(const Locale('sw'), scale: 1.3);
    final service = _FakeService();
    await _pump(tester, service, narrow: true);
    final sw = TestLocale.sw;
    await _tapKey(tester, 'work-a-1');
    await _tapKey(tester, 'work-a-2');
    await _tap(tester, find.text(sw.pwNextWeek));
    await _tapKey(tester, 'each-own');
    for (final label in [
      sw.pwWhat,
      sw.pwWhen,
      sw.pwWho,
      sw.pwUrgent,
      sw.pwSummary(2, 6, 0),
    ]) {
      expect(find.text(label), findsWidgets, reason: label);
    }
    expect(tester.takeException(), isNull);
    await _tapKey(tester, 'save-work');
    expect(find.text(sw.pwSavedTitle(2)), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
