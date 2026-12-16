import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:jva_safety/core/errors/app_exception.dart';
import 'package:jva_safety/core/services/firestore_service.dart';
import 'package:jva_safety/core/services/session_controller.dart';
import 'package:jva_safety/features/authentication/domain/account_status.dart';
import 'package:jva_safety/features/authentication/domain/app_role.dart';
import 'package:jva_safety/features/authentication/domain/membership.dart';
import 'package:jva_safety/features/authentication/domain/user_profile.dart';
import 'package:jva_safety/features/organizations/data/site_repository.dart';
import 'package:jva_safety/features/work_schedule/data/schedule_service.dart';
import 'package:jva_safety/features/work_schedule/domain/schedule_models.dart';
import 'package:jva_safety/features/work_schedule/presentation/weekly_planner_screen.dart';

import '../../helpers/test_locale.dart';

/// UPGRADE PHASE 1 — the Site Manager's Weekly Planner. ALL MATERIAL IS
/// SYNTHETIC. The fake service stands in for the existing R3 schedule
/// callables plus the new crew callables. The planner holds no rules: these
/// tests check what it OFFERS and which callable each tap sends, with which
/// Foreman, crew and Gantt link. The server re-checks every write.

const _org = 'org-alpha';
const _week = '2026-11-30';

class _Session extends SessionController {
  @override
  UserProfile? get profile => const UserProfile(
    uid: 'sm-1',
    name: 'Site Manager',
    email: 'sm@example.com',
    accountStatus: AccountStatus.active,
  );

  @override
  String? get activeOrganizationId => _org;

  @override
  Membership? get activeMembership => const Membership(
    organizationId: _org,
    role: AppRole.siteManager,
    status: MembershipStatus.active,
    siteIds: ['site-1'],
    );
  }

Map<String, Object?> _entry({
  String id = 'e-1',
  String activityItemId = 'a-1',
  String name = 'SYNTHETIC formwork',
  String foreman = 'f-1',
  List<String> crew = const ['w-1'],
  String kind = 'normal',
  bool executable = true,
  Map<String, Object?>? safetyReview,
}) => {
  'entryId': id,
  'activityItemId': activityItemId,
  'activityName': name,
  'kind': kind,
  'days': ['2026-12-01'],
  'foremanUid': foreman,
  'crewUids': crew,
  'requirements': const <String, Object?>{},
  'status': 'scheduled',
  'safetyReview': ?safetyReview,
  'clearance': {
    'executable': executable,
    'reasons': const <String>[],
    'outstandingBriefings': const <String>[],
  },
};

Map<String, Object?> _view({
  bool hasWeek = true,
  bool issued = false,
  bool onCurrentBaseline = true,
  List<Map<String, Object?>> entries = const [],
}) => {
  'siteId': 'site-1',
  'weekStart': _week,
  'timeZone': 'Africa/Nairobi',
  'today': '2026-11-30',
  'days': ['2026-11-30', for (var d = 1; d <= 6; d++) '2026-12-0$d'],
  'canSchedule': true,
  'week': hasWeek
      ? {
          'scheduleId': 'site-1_$_week',
          'status': issued ? 'issued' : 'draft',
          'baselineVersionNumber': 1,
          'onCurrentBaseline': onCurrentBaseline,
        }
      : null,
  'currentBaseline': {'versionNumber': onCurrentBaseline ? 1 : 2},
  'entries': entries,
  'names': {
    'f-1': 'Faith Foreman',
    'f-2': 'Fred Foreman',
    'w-1': 'Wanjiru Worker',
    'w-2': 'Wekesa Worker',
  },
};

const _catalogue = <String, Object?>{
  'baseline': {'planId': 'plan-1', 'versionId': 'v-1', 'versionNumber': 1},
  'people': {
    'foremen': [
      {'uid': 'f-1', 'name': 'Faith Foreman'},
      {'uid': 'f-2', 'name': 'Fred Foreman'},
    ],
    'workers': [
      {'uid': 'w-1', 'name': 'Wanjiru Worker'},
      {'uid': 'w-2', 'name': 'Wekesa Worker'},
      {'uid': 'w-3', 'name': 'Wairimu Worker'},
    ],
  },
  'activities': [
    {
      'activityItemId': 'a-1',
      'name': 'SYNTHETIC formwork',
      'blockMessages': <String>[],
      'requirements': {'workPackageName': 'SYNTHETIC structure'},
    },
    {
      'activityItemId': 'a-2',
      'name': 'SYNTHETIC rebar',
      'blockMessages': <String>[],
      'requirements': {'workPackageName': 'SYNTHETIC structure'},
    },
    {
      'activityItemId': 'a-3',
      'name': 'SYNTHETIC excavation',
      'blockMessages': ['SYNTHETIC Stop Work in force'],
      'requirements': {'workPackageName': 'SYNTHETIC earthworks'},
    },
  ],
};

const _crews = <String, Object?>{
  'siteId': 'site-1',
  'projectId': 'p-1',
  'foremen': [
    {'uid': 'f-1', 'name': 'Faith Foreman'},
    {'uid': 'f-2', 'name': 'Fred Foreman'},
  ],
  'workers': [
    {'uid': 'w-1', 'name': 'Wanjiru Worker', 'primaryForemanUid': 'f-1'},
    {'uid': 'w-2', 'name': 'Wekesa Worker', 'primaryForemanUid': 'f-1'},
    {'uid': 'w-3', 'name': 'Wairimu Worker'},
  ],
};

Map<String, Object?> _gantt(String activity, {String? start, String? end}) => {
  'id': 'prop-$activity',
  'runId': 'run-1',
  'status': 'proposed',
  'activity': activity,
  'workPackage': activity.contains('excavation')
      ? 'SYNTHETIC earthworks'
      : 'SYNTHETIC structure',
  'startDate': ?start,
  'endDate': ?end,
};

class _FakeService extends ScheduleService {
  _FakeService(
    this.view, {
    this.catalogueData = _catalogue,
    this.gantt = const [],
    this.ganttStale = false,
    this.ganttFails = false,
  });
  Map<String, Object?> view;
  Map<String, Object?> catalogueData;
  final List<Map<String, Object?>> gantt;
  final bool ganttStale;
  final bool ganttFails;
  Map<String, Object?> crewsData = Map.of(_crews);
  final calls = <String>[];
  final viewed = <String>[];
  final overviewWeeks = <String>[];
  var ganttReads = 0;

  @override
  Future<ScheduleWeekView> weekView(String o, String s, String w) async {
    viewed.add('$s:$w');
    return ScheduleWeekView.fromMap(view);
  }

  @override
  Future<ScheduleCatalogue> catalogue(String o, String s) async =>
      ScheduleCatalogue.fromMap(catalogueData);

  @override
  Future<SiteCrews> siteCrews(String o, String s) async =>
      SiteCrews.fromMap(crewsData);

  @override
  Future<Map<Object?, Object?>> siteGantt(String o, String s) async {
    ganttReads++;
    if (ganttFails) throw const DataException('No Gantt');
    return {
      'run': {'id': 'run-1', 'stale': ganttStale},
      'activities': gantt,
    };
  }

  @override
  Future<void> openWeek(String org, String siteId, String weekStart) async {
    calls.add('open:$weekStart');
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
      'schedule:$scheduleId:$activityItemId:${days.join(",")}:$foremanUid:'
      '$ganttRunId:$ganttProposalId'
      '${makeSafe ? ":makeSafe" : ""}${reason == null ? "" : ":$reason"}',
    );
  }

  @override
  Future<PlannedWorkResult> scheduleWork({
    required String organizationId,
    required String siteId,
    required String submissionId,
    required List<PlannedWork> work,
    required List<String> days,
    required bool urgent,
  }) async {
    calls.add('work:$siteId:${work.single.activityItemId}:${days.join(",")}');
    return const PlannedWorkResult(
      created: 1,
      weeks: ['2026-12-07'],
      unpublished: ['2026-12-07'],
    );
  }

  @override
  Future<List<SiteWeekSummary>> overview(String org, String week) async {
    overviewWeeks.add(week);
    return const [
      SiteWeekSummary(
        siteId: 'site-1',
        status: 'issued',
        hasPlan: true,
        activities: 4,
        needForeman: 0,
        urgent: 1,
        work: [
          PlannedDayWork(
            name: 'SYNTHETIC calendar scaffold',
            days: ['2026-11-30', '2026-12-01'],
            urgent: true,
          ),
          PlannedDayWork(
            name: 'SYNTHETIC calendar paint',
            days: ['2026-12-01'],
            needsForeman: true,
          ),
        ],
      ),
      SiteWeekSummary(
        siteId: 'site-2',
        status: 'draft',
        hasPlan: true,
        activities: 2,
        needForeman: 2,
        urgent: 0,
      ),
    ];
  }

  @override
  Future<void> changeActivity({
    required String organizationId,
    required String scheduleId,
    required String entryId,
    List<String>? days,
    String? foremanUid,
    List<String>? crewUids,
    bool? urgent,
    List<String>? subActivities,
    String? reason,
  }) async {
    calls.add(
      'change:$entryId:$foremanUid:${crewUids?.join("+")}'
      '${days == null ? "" : ":days=${days.join(",")}"}'
      '${subActivities == null ? "" : ":sub=${subActivities.join(",")}"}'
      '${urgent == null ? "" : ":urgent=$urgent"}'
      '${reason == null ? "" : ":$reason"}',
    );
  }

  @override
  Future<void> issueWeek(String org, String scheduleId) async {
    calls.add('issue:$scheduleId');
  }

  @override
  Future<void> setForemanCrew({
    required String organizationId,
    required String siteId,
    required String foremanUid,
    required List<String> workerUids,
  }) async {
    calls.add('crew:$siteId:$foremanUid:${workerUids.join("+")}');
  }
}

Future<void> _pump(
  WidgetTester tester,
  _FakeService service, {
  bool narrow = false,
  List<String> otherSites = const [],
}) async {
  if (narrow) {
    TestLocale.narrowPhone(tester, height: 4000);
  } else {
    tester.view.physicalSize = const Size(1200, 3000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
  }
  final firestore = FakeFirebaseFirestore();
  await firestore.doc('organizations/$_org/sites/site-1').set({
    'organizationId': _org,
    'projectId': 'p-1',
    'name': 'SYNTHETIC Site One',
    'code': 'S1',
    'status': 'active',
  });
  for (final id in otherSites) {
    await firestore.doc('organizations/$_org/sites/$id').set({
      'organizationId': _org,
      'projectId': 'p-2',
      'name': 'SYNTHETIC $id',
      'code': id,
      'status': 'active',
    });
  }
  await tester.pumpWidget(
    ChangeNotifierProvider<SessionController>.value(
      value: _Session(),
      child: MaterialApp(
        locale: TestLocale.locale,
        supportedLocales: TestLocale.supported,
        localizationsDelegates: TestLocale.delegates,
        builder: TestLocale.builder,
        home: Scaffold(
          body: WeeklyPlannerScreen(
            service: service,
            siteRepository: SiteRepository(
              firestoreService: FirestoreService(firestore: firestore),
              organizationId: _org,
            ),
            initialWeekStart: _week,
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Finder _inSheet(String text) =>
    find.descendant(of: find.byType(BottomSheet), matching: find.text(text));

void main() {
  group('plannerGanttRows (display only)', () {
    final catalogue = ScheduleCatalogue.fromMap(_catalogue);

    test('lists this week\'s Gantt rows from today on, matched to the '
        'published activity, and skips what is already scheduled', () {
      final view = ScheduleWeekView.fromMap({
        ..._view(entries: [_entry(activityItemId: 'a-2')]),
        'today': '2026-12-01',
      });
      final result = plannerGanttRows(
        proposals: [
          _gantt('SYNTHETIC formwork', start: '2026-11-25', end: '2026-12-02'),
          _gantt('SYNTHETIC rebar', start: '2026-12-01', end: '2026-12-03'),
          _gantt(
            'SYNTHETIC excavation',
            start: '2026-12-03',
            end: '2026-12-09',
          ),
          _gantt('SYNTHETIC unknown', start: '2026-12-01', end: '2026-12-01'),
          _gantt('SYNTHETIC formwork', start: '2026-12-10', end: '2026-12-12'),
          _gantt('SYNTHETIC undated'),
        ],
        catalogue: catalogue,
        view: view,
      );
      expect(result.undated, 1);
      expect(
        [for (final r in result.rows) r.name],
        ['SYNTHETIC formwork', 'SYNTHETIC excavation', 'SYNTHETIC unknown'],
      );
      final formwork = result.rows[0];
      // 2026-11-30 is before today; 12-03 is after the Gantt end.
      expect(formwork.days, ['2026-12-01', '2026-12-02']);
      expect(formwork.status, GanttRowStatus.ready);
      expect(formwork.activity?.activityItemId, 'a-1');
      expect(formwork.linkable, isTrue);
      expect(formwork.runId, 'run-1');
      expect(formwork.proposalId, 'prop-SYNTHETIC formwork');
      expect(result.rows[1].status, GanttRowStatus.blocked);
      expect(result.rows[1].days, [
        '2026-12-03',
        '2026-12-04',
        '2026-12-05',
        '2026-12-06',
      ]);
      expect(result.rows[2].status, GanttRowStatus.noMatch);
      expect(result.rows[2].linkable, isFalse);
    });

    test('a subactivity row is matched by its own name but never linked; '
        'two same-named activities are "multiple matches"', () {
      final view = ScheduleWeekView.fromMap(_view());
      final twice = ScheduleCatalogue.fromMap({
        ..._catalogue,
        'activities': [
          ...(_catalogue['activities']! as List),
          {
            'activityItemId': 'a-9',
            'name': 'SYNTHETIC formwork',
            'blockMessages': <String>[],
            'requirements': {'workPackageName': 'SYNTHETIC structure'},
          },
        ],
      });
      final sub = plannerGanttRows(
        proposals: [
          {
            ..._gantt('SYNTHETIC structure works', start: _week, end: _week),
            'subactivity': 'SYNTHETIC rebar',
          },
        ],
        catalogue: catalogue,
        view: view,
      ).rows.single;
      expect(sub.status, GanttRowStatus.ready);
      expect(sub.activity?.activityItemId, 'a-2');
      expect(sub.linkable, isFalse);

      final both = plannerGanttRows(
        proposals: [_gantt('SYNTHETIC formwork', start: _week, end: _week)],
        catalogue: twice,
        view: view,
      ).rows.single;
      expect(both.status, GanttRowStatus.multipleMatches);
      expect(both.activity, isNull);
    });

    test('two Gantt rows for the same activity are flagged, never both '
        'offered as ready', () {
      final rows = plannerGanttRows(
        proposals: [
          _gantt('SYNTHETIC formwork', start: _week, end: '2026-12-01'),
          {
            ..._gantt(
              'SYNTHETIC formwork',
              start: '2026-12-03',
              end: '2026-12-04',
            ),
            'id': 'prop-formwork-2',
          },
          _gantt('SYNTHETIC rebar', start: _week, end: _week),
        ],
        catalogue: catalogue,
        view: ScheduleWeekView.fromMap(_view()),
      ).rows;
      expect(
        [for (final r in rows) r.status],
        [
          GanttRowStatus.duplicateRows,
          GanttRowStatus.duplicateRows,
          GanttRowStatus.ready,
        ],
      );
      expect(rows.first.linkable, isFalse);
    });

    test('an accepted (no longer proposed) row is planned without a link', () {
      final row = plannerGanttRows(
        proposals: [
          {
            ..._gantt('SYNTHETIC formwork', start: _week, end: _week),
            'status': 'accepted',
          },
        ],
        catalogue: catalogue,
        view: ScheduleWeekView.fromMap(_view()),
      ).rows.single;
      expect(row.status, GanttRowStatus.ready);
      expect(row.linkable, isFalse);
    });
  });

  testWidgets('the planner lists the week\'s Gantt activities, those that '
      'need attention, and one Publish week action', (tester) async {
    final service = _FakeService(
      _view(hasWeek: false),
      gantt: [
        _gantt('SYNTHETIC formwork', start: '2026-12-01', end: '2026-12-02'),
        _gantt('SYNTHETIC excavation', start: '2026-12-01', end: '2026-12-01'),
        _gantt('SYNTHETIC undated'),
      ],
    );
    await _pump(tester, service);
    expect(find.text('Weekly Planner'), findsOneWidget);
    expect(find.text('Not started'), findsOneWidget);
    expect(find.text('To plan (1)'), findsOneWidget);
    expect(find.byKey(const ValueKey('plan-a-1')), findsOneWidget);
    expect(find.text('Tue, Dec 1 · Wed, Dec 2'), findsOneWidget);
    expect(find.text('Planned (0)'), findsOneWidget);
    expect(find.text('Needs attention (2)'), findsOneWidget);
    expect(find.text('SYNTHETIC Stop Work in force'), findsOneWidget);
    expect(
      find.textContaining('1 Gantt row has no clear dates'),
      findsOneWidget,
    );
    expect(find.text('Schedule work'), findsOneWidget);
    expect(find.text('Crews'), findsOneWidget);
    // One primary action, disabled until something is planned.
    final publish = tester.widget<FilledButton>(
      find.byKey(const ValueKey('publish-week')),
    );
    expect(publish.onPressed, isNull);
    expect(
      find.text('Plan at least one activity to publish the week.'),
      findsOneWidget,
    );
    // Nothing is written by looking.
    expect(service.calls, isEmpty);
    expect(service.ganttReads, 1);
  });

  testWidgets('Assign Foreman opens the week, then schedules the Gantt '
      'activity with that Foreman\'s crew and the Gantt link', (tester) async {
    final service = _FakeService(
      _view(hasWeek: false),
      gantt: [
        _gantt('SYNTHETIC formwork', start: '2026-12-01', end: '2026-12-02'),
      ],
    );
    await _pump(tester, service);
    await _tap(tester, find.text('Assign Foreman'));
    expect(find.text('Choose the Foreman'), findsOneWidget);
    expect(_inSheet('Crew: 2 workers'), findsOneWidget);
    expect(_inSheet('No crew yet'), findsOneWidget);
    await _tap(tester, _inSheet('Faith Foreman'));
    expect(service.calls, [
      'open:$_week',
      'schedule:site-1_$_week:a-1:2026-12-01,2026-12-02:f-1:'
          'run-1:prop-SYNTHETIC formwork',
    ]);
    expect(find.text('Planned: SYNTHETIC formwork'), findsOneWidget);
  });

  testWidgets('duplicate Gantt rows for one activity need attention and '
      'offer no Assign Foreman', (tester) async {
    final service = _FakeService(
      _view(),
      gantt: [
        _gantt('SYNTHETIC formwork', start: _week, end: '2026-12-01'),
        {
          ..._gantt(
            'SYNTHETIC formwork',
            start: '2026-12-03',
            end: '2026-12-04',
          ),
          'id': 'prop-formwork-2',
        },
      ],
    );
    await _pump(tester, service);
    expect(tester.takeException(), isNull);
    expect(find.textContaining('To plan'), findsNothing);
    expect(find.text('Needs attention (2)'), findsOneWidget);
    expect(
      find.textContaining('appears in more than one Gantt row'),
      findsNWidgets(2),
    );
    expect(find.text('Assign Foreman'), findsNothing);
    expect(service.calls, isEmpty);
  });

  testWidgets('no Gantt for the site: activities are added by hand', (
    tester,
  ) async {
    final service = _FakeService(_view(), ganttFails: true);
    await _pump(tester, service);
    expect(find.textContaining('To plan'), findsNothing);
    expect(
      find.text(
        'Nothing planned yet. Tap "Schedule work" to start.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('Schedule work opens one page, then the week the work is in', (
    tester,
  ) async {
    final service = _FakeService(_view(), ganttFails: true);
    await _pump(tester, service);
    await _tap(tester, find.byKey(const ValueKey('schedule-work')));
    await _tap(tester, find.byKey(const ValueKey('work-a-2')));
    await _tap(tester, find.byKey(const ValueKey('day-2026-11-30')));
    await _tap(tester, find.byKey(const ValueKey('save-work')));
    expect(service.calls.single, 'work:site-1:a-2:2026-11-30');
    await _tap(tester, find.text('Done'));
    expect(service.viewed.last, 'site-1:2026-12-07');
    expect(find.text('Week of 2026-12-07'), findsOneWidget);
  });

  testWidgets('with several sites, every project\'s week is shown first', (
    tester,
  ) async {
    final service = _FakeService(_view());
    await _pump(tester, service, otherSites: ['site-2', 'site-3']);
    expect(service.viewed, isEmpty);
    expect(find.text('4 jobs planned'), findsOneWidget);
    expect(find.text('1 urgent'), findsOneWidget);
    expect(find.text('2 need a Foreman'), findsOneWidget);
    await _tap(tester, find.byTooltip('Next week'));
    expect(service.overviewWeeks, [_week, '2026-12-07']);
    // A site without a summary still opens.
    await _tap(tester, find.byKey(const ValueKey('site-site-3')));
    expect(service.viewed.single, 'site-3:2026-12-07');
    expect(find.text('SYNTHETIC site-3'), findsOneWidget);
    await _tap(tester, find.text('All projects'));
    expect(find.byKey(const ValueKey('site-site-2')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the calendar shows every project\'s work by day; tapping '
      'work opens its project', (tester) async {
    final service = _FakeService(_view());
    await _pump(tester, service, otherSites: ['site-2']);
    expect(find.byKey(const ValueKey('work-calendar-grid')), findsOneWidget);
    // One block per day it runs.
    expect(find.text('SYNTHETIC calendar scaffold'), findsNWidgets(2));
    expect(find.text('Needs a Foreman'), findsOneWidget);
    await _tap(tester, find.text('SYNTHETIC calendar paint'));
    expect(service.viewed.single, 'site-1:$_week');
    expect(tester.takeException(), isNull);
  });

  testWidgets('planned work shows what is urgent, its steps and the crew '
      'size; both can be changed', (tester) async {
    final service = _FakeService(
      _view(
        issued: true,
        entries: [
          {
            ..._entry(crew: [for (var i = 0; i < 20; i++) 'x-$i']),
            'urgent': true,
            'subActivities': ['SYNTHETIC base'],
          },
        ],
      ),
    );
    await _pump(tester, service);
    expect(find.text('Urgent'), findsNWidgets(2));
    expect(find.text('Sub-activities: SYNTHETIC base'), findsOneWidget);
    expect(find.text('Crew: 20 workers'), findsOneWidget);
    await _tap(tester, find.byTooltip('More'));
    // Urgency changes nothing that was published: no reason is asked.
    await _tap(tester, find.text('No longer urgent'));
    expect(service.calls.last, 'change:e-1:null:null:urgent=false');

    await _tap(tester, find.byTooltip('More'));
    await _tap(tester, find.text('Change days and sub-activities'));
    await _tap(tester, find.byKey(const ValueKey('schedule-day-2026-12-03')));
    await _tap(tester, find.text('SYNTHETIC base'));
    await _tap(tester, find.text('Save change'));
    await _tap(tester, _inSheet('Weather'));
    expect(
      service.calls.last,
      'change:e-1:null:null:days=2026-12-01,2026-12-03:sub=:Weather',
    );
  });

  testWidgets('a stale Gantt is not offered for planning', (tester) async {
    final service = _FakeService(
      _view(),
      ganttStale: true,
      gantt: [
        _gantt('SYNTHETIC formwork', start: '2026-12-01', end: '2026-12-02'),
      ],
    );
    await _pump(tester, service);
    expect(find.text('The Gantt has a newer revision'), findsOneWidget);
    expect(find.textContaining('To plan'), findsNothing);
    expect(find.text('Schedule work'), findsOneWidget);
  });

  testWidgets('no published Safety Plan: nothing can be planned', (
    tester,
  ) async {
    final service = _FakeService(
      _view(hasWeek: false),
      catalogueData: const {'activities': <Object>[]},
    );
    await _pump(tester, service);
    expect(find.text('No published Safety Plan for this site'), findsOneWidget);
    expect(
      tester
          .widget<FilledButton>(find.byKey(const ValueKey('schedule-work')))
          .onPressed,
      isNull,
    );
    // The Gantt is not even read without a baseline.
    expect(service.ganttReads, 0);
    expect(service.calls, isEmpty);
  });

  testWidgets('Change Foreman brings the new Foreman\'s crew; Adjust crew '
      'adds one individual for this activity only', (tester) async {
    final service = _FakeService(_view(entries: [_entry()]));
    await _pump(tester, service);
    expect(find.text('Planned (1)'), findsOneWidget);
    expect(find.text('Foreman: Faith Foreman'), findsOneWidget);

    await _tap(tester, find.text('Change Foreman'));
    await _tap(tester, _inSheet('Fred Foreman'));
    expect(service.calls.last, 'change:e-1:f-2:');

    await _tap(tester, find.text('Adjust crew'));
    expect(_inSheet('Crew for this activity'), findsOneWidget);
    await _tap(tester, _inSheet('Wairimu Worker'));
    await _tap(tester, _inSheet('Save crew'));
    expect(service.calls.last, 'change:e-1:null:w-1+w-3');
  });

  testWidgets('Change Foreman never silently drops a person added to this '
      'activity: the new crew is confirmed first', (tester) async {
    // w-3 was added to this activity on top of Faith's crew (w-1, w-2).
    final service = _FakeService(
      _view(
        entries: [
          _entry(crew: ['w-1', 'w-3']),
        ],
      ),
    );
    await _pump(tester, service);
    await _tap(tester, find.text('Change Foreman'));
    await _tap(tester, _inSheet('Fred Foreman'));
    // The crew sheet opens with the addition kept; nothing is saved yet.
    expect(_inSheet('Crew for this activity'), findsOneWidget);
    expect(service.calls, isEmpty);
    await _tap(tester, _inSheet('Save crew'));
    expect(service.calls.single, 'change:e-1:f-2:w-3');
  });

  testWidgets('cancelling the crew confirmation changes nothing', (
    tester,
  ) async {
    final service = _FakeService(
      _view(
        entries: [
          _entry(crew: ['w-1', 'w-3']),
        ],
      ),
    );
    await _pump(tester, service);
    await _tap(tester, find.text('Change Foreman'));
    await _tap(tester, _inSheet('Fred Foreman'));
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    expect(service.calls, isEmpty);
  });

  testWidgets('Publish week shows a summary, then issues the week', (
    tester,
  ) async {
    final service = _FakeService(
      _view(
        entries: [
          _entry(),
          _entry(id: 'e-2', activityItemId: 'a-2', crew: ['w-2']),
        ],
      ),
    );
    await _pump(tester, service);
    expect(find.text('2 activities planned'), findsOneWidget);
    await _tap(tester, find.byKey(const ValueKey('publish-week')));
    expect(find.text('Publish this week?'), findsOneWidget);
    expect(find.text('2 activities · 3 people'), findsOneWidget);
    // "Not yet" leaves the week as it is.
    await _tap(tester, _inSheet('Not yet'));
    expect(service.calls.where((c) => c.startsWith('issue')), isEmpty);

    await _tap(tester, find.byKey(const ValueKey('publish-week')));
    await _tap(
      tester,
      find.descendant(
        of: find.byType(BottomSheet),
        matching: find.widgetWithText(FilledButton, 'Publish week'),
      ),
    );
    expect(service.calls.last, 'issue:site-1_$_week');
    expect(find.text('Week published.'), findsOneWidget);
  });

  testWidgets('Publish week is blocked while an activity has no Foreman', (
    tester,
  ) async {
    final service = _FakeService(
      _view(
        entries: [
          _entry(),
          _entry(id: 'e-2', activityItemId: 'a-2', foreman: '', crew: []),
        ],
      ),
    );
    await _pump(tester, service);
    expect(find.text('Assign Foreman'), findsOneWidget);
    await _tap(tester, find.byKey(const ValueKey('publish-week')));
    expect(find.text('1 activity has no Foreman yet'), findsOneWidget);
    final confirm = tester.widget<FilledButton>(
      find.descendant(
        of: find.byType(BottomSheet),
        matching: find.widgetWithText(FilledButton, 'Publish week'),
      ),
    );
    expect(confirm.onPressed, isNull);
  });

  testWidgets('a published week asks for a reason before any change', (
    tester,
  ) async {
    final service = _FakeService(_view(issued: true, entries: [_entry()]));
    await _pump(tester, service);
    expect(find.text('This week is published'), findsOneWidget);
    expect(find.byKey(const ValueKey('publish-week')), findsNothing);
    await _tap(tester, find.text('Change Foreman'));
    await _tap(tester, _inSheet('Fred Foreman'));
    expect(find.text('Reason for changing a published week'), findsOneWidget);
    await tester.enterText(find.byType(TextField).last, 'SYNTHETIC rain');
    await tester.pumpAndSettle();
    await _tap(tester, find.text('Save change'));
    expect(service.calls.last, 'change:e-1:f-2::SYNTHETIC rain');
  });

  testWidgets('a stale week locks planning and offers the retry', (
    tester,
  ) async {
    final service = _FakeService(
      _view(onCurrentBaseline: false, entries: [_entry()]),
    );
    await _pump(tester, service);
    expect(
      find.text('This week was planned against a superseded baseline'),
      findsOneWidget,
    );
    expect(find.text('Change Foreman'), findsNothing);
    expect(find.text('Adjust crew'), findsNothing);
    expect(
      tester
          .widget<FilledButton>(find.byKey(const ValueKey('publish-week')))
          .onPressed,
      isNull,
    );
    expect(find.text('Retry switch-over'), findsOneWidget);
  });

  testWidgets('a make-safe entry is shown but not re-assigned from the '
      'planner', (tester) async {
    final service = _FakeService(
      _view(entries: [_entry(kind: 'urgentMakeSafe')]),
    );
    await _pump(tester, service);
    expect(find.text('Urgent make-safe'), findsOneWidget);
    expect(find.text('Change Foreman'), findsNothing);
    expect(find.text('Adjust crew'), findsNothing);
  });

  testWidgets('P1: the Site Manager sees the weekly safety review and can '
      'open it from the planner', (tester) async {
    final service = _FakeService(
      _view(
        entries: [
          _entry(
            executable: false,
            safetyReview: {'status': 'pending', 'openBlocking': 1},
          ),
        ],
      ),
    );
    await _pump(tester, service);
    expect(find.text('Awaiting safety review'), findsOneWidget);
    expect(find.text('1 blocking finding(s)'), findsOneWidget);
    expect(find.text('Safety review'), findsOneWidget);
    expect(find.text('Cleared for work'), findsNothing);
  });

  testWidgets('Crews: the Site Manager sets a Foreman\'s whole crew at once', (
    tester,
  ) async {
    final service = _FakeService(_view());
    await _pump(tester, service);
    await _tap(tester, find.text('Crews'));
    expect(find.text('1 worker has no Foreman'), findsOneWidget);
    await _tap(tester, find.byKey(const ValueKey('crew-f-2')));
    expect(find.text('Crew of Fred Foreman'), findsOneWidget);
    expect(find.text('Foreman: Faith Foreman'), findsNWidgets(2));
    await _tap(tester, find.text('Wairimu Worker'));
    await _tap(tester, find.text('Wanjiru Worker'));
    expect(service.calls, isEmpty);
    await _tap(tester, find.text('Save crew (2)'));
    expect(service.calls.single, 'crew:site-1:f-2:w-1+w-3');
  });

  group('Kiswahili', () {
    testWidgets('the planner works in Kiswahili at 320px, large text', (
      tester,
    ) async {
      TestLocale.use(const Locale('sw'), scale: 1.3);
      final service = _FakeService(
        _view(entries: [_entry()]),
        gantt: [
          _gantt('SYNTHETIC rebar', start: '2026-12-01', end: '2026-12-02'),
        ],
      );
      await _pump(tester, service, narrow: true);
      final sw = TestLocale.sw;
      for (final label in [
        sw.wpTitle,
        sw.wpDraft,
        sw.wpToPlan(1),
        sw.wpPlanned(1),
        sw.wpFromGantt,
        sw.wpAssignForeman,
        sw.wpChangeForeman,
        sw.wpAdjustCrew,
        sw.pwTitle,
        sw.wpCrews,
        sw.wpPublishWeek,
        sw.wpPublishReady(1),
      ]) {
        expect(find.text(label), findsWidgets, reason: label);
      }
      expect(find.text('Publish week'), findsNothing);
      expect(find.text('SYNTHETIC formwork'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await _tap(tester, find.byKey(const ValueKey('publish-week')));
      expect(find.text(sw.wpPublishTitle), findsOneWidget);
      expect(find.text(sw.wpPublishAfter), findsOneWidget);
      expect(tester.takeException(), isNull);
      await _tap(tester, _inSheet(sw.wpNotYet));

      await _tap(tester, find.text(sw.wpAssignForeman));
      expect(find.text(sw.wpChooseForeman), findsOneWidget);
      expect(_inSheet(sw.wpCrewCount(2)), findsOneWidget);
      expect(tester.takeException(), isNull);
      await _tap(tester, _inSheet('Faith Foreman'));
      expect(find.text(sw.wpPlannedDone('SYNTHETIC rebar')), findsOneWidget);
      expect(service.calls.single, startsWith('schedule:site-1_$_week:a-2:'));
    });
  });
}
