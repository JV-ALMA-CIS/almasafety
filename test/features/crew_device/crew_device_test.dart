import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jva_safety/core/errors/app_exception.dart';
import 'package:jva_safety/core/offline/outbox.dart';
import 'package:jva_safety/core/services/pin_login_service.dart';
import 'package:jva_safety/core/utils/meeting_date.dart';
import 'package:jva_safety/features/authentication/domain/app_role.dart';
import 'package:jva_safety/features/crew_device/data/crew_device_service.dart';
import 'package:jva_safety/features/crew_device/presentation/crew_member_screen.dart';
import 'package:jva_safety/features/crew_device/presentation/crew_today_screen.dart';
import 'package:jva_safety/features/incidents/data/incident_service.dart';
import 'package:jva_safety/features/incidents/domain/incident.dart';
import 'package:jva_safety/features/incidents/domain/incident_enums.dart';
import 'package:jva_safety/features/incidents/domain/incident_handover.dart';
import 'package:jva_safety/features/incidents/presentation/incident_handover_section.dart';
import 'package:jva_safety/features/learning_videos/data/daily_briefing_service.dart';
import 'package:jva_safety/features/pre_start_checks/data/pre_start_check_service.dart';
import 'package:jva_safety/features/pre_start_checks/domain/pre_start_check.dart';
import 'package:jva_safety/features/pre_start_checks/domain/pre_start_outcome.dart';

import '../../helpers/test_locale.dart';

const _session = CrewSession(
  id: 's-1',
  secret: 'secret',
  workerUid: 'wk',
  name: 'Otieno',
);

class _CrewService implements CrewDeviceService {
  List<CrewMember> crew = const [
    CrewMember(uid: 'wk', name: 'Otieno', hasPin: true, briefingsToConfirm: 1),
    CrewMember(
      uid: 'np',
      name: 'Wanjiru',
      hasPin: false,
      briefingsToConfirm: 0,
    ),
    CrewMember(
      uid: 'ok',
      name: 'Achieng',
      hasPin: true,
      briefingsToConfirm: 0,
      preStartOutcome: PreStartOutcome.go,
    ),
  ];
  final pins = <String>[];
  final chosen = <String>[];
  var closed = 0;

  @override
  Future<List<CrewMember>> today(String organizationId, String siteId) async =>
      crew;

  @override
  Future<CrewSession> open({
    required String organizationId,
    required String siteId,
    required String workerUid,
    required String pin,
  }) async {
    pins.add('$workerUid:$pin');
    if (pin == '5555') throw const PinLoginException(PinProblem.wrongPin);
    if (pin == '6666') throw const PinLoginException(PinProblem.passwordNeeded);
    return _session;
  }

  @override
  Future<void> close(String organizationId, CrewSession session) async =>
      closed++;

  @override
  Future<void> choosePin({
    required String workerUid,
    required String email,
    required String password,
    required String pin,
  }) async => chosen.add('$workerUid:$email:$pin');
}

class _Briefings implements DailyBriefingService {
  var acknowledged = false;
  AppException? failure;

  @override
  Future<List<DailyBriefing>> list(String _, String _) async => [
    for (final (id, day) in [('b-1', meetingDate()), ('b-2', '2000-01-01')])
      DailyBriefing(
        id: id,
        day: day,
        activityName: 'SYNTHETIC $id',
        status: 'published',
        english: 'E',
        kiswahili: 'K',
        visualMappings: const [],
        acknowledged: acknowledged,
        acknowledgedCount: 0,
        recipientCount: 0,
        recipientStatus: const [],
      ),
  ];

  @override
  Future<void> acknowledge({
    required String organizationId,
    required String siteId,
    required String briefingId,
  }) async {
    if (failure case final failure?) throw failure;
    acknowledged = true;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _PreStart implements PreStartCheckService {
  @override
  Future<MyPreStartCheck> getMyPreStartCheck({
    required String organizationId,
  }) async =>
      const MyPreStartCheck(date: '2026-12-17', siteName: 'S', questions: []);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Incidents implements IncidentService {
  final calls = <String>[];
  AppException? failure;

  @override
  Future<void> setOwnSafetyOfficerName({
    required String organizationId,
    required String name,
  }) async => calls.add('officer:$name');

  @override
  Future<void> recordActionsTaken({
    required String organizationId,
    required String incidentId,
    required String text,
  }) async {
    if (failure case final failure?) throw failure;
    calls.add('actions:$text');
  }

  @override
  Future<void> saveReview({
    required String organizationId,
    required String incidentId,
    required String text,
    required bool send,
  }) async => calls.add('review:$send:$text');

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Incident _incident({
  IncidentStatus status = IncidentStatus.reported,
  List<IncidentActionTaken> actions = const [],
  List<IncidentAttachment> attachments = const [],
  DateTime? sentAt,
}) => Incident(
  id: 'inc-1',
  organizationId: 'org',
  projectId: 'p',
  siteId: 's',
  reportedByUid: 'wk',
  type: IncidentType.injury,
  description: 'What the worker saw',
  occurredAt: DateTime(2026, 12, 17),
  status: status,
  actionsTaken: actions,
  attachments: attachments,
  sentToSiteManagerAt: sentAt,
);

Widget _app({required Widget home}) => MaterialApp(
  localizationsDelegates: TestLocale.delegates,
  supportedLocales: TestLocale.supported,
  home: home,
);

void main() {
  void tall(WidgetTester tester) {
    tester.view.physicalSize = const Size(800, 2600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  group('the crew list', () {
    late _CrewService service;

    Future<void> show(WidgetTester tester) async {
      tall(tester);
      service = _CrewService();
      await tester.pumpWidget(
        _app(
          home: CrewTodayScreen(
            organizationId: 'org',
            siteIds: const ['s'],
            service: service,
            memberScreen: (session) => Scaffold(
              appBar: AppBar(),
              body: Text('page of ${session.name}'),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    Future<void> enter(WidgetTester tester, String pin) async {
      await tester.enterText(find.byType(TextField).last, pin);
      await tester.pumpAndSettle();
    }

    testWidgets('shows who is done, those with something to do first', (
      tester,
    ) async {
      await show(tester);
      expect(find.text('1 of 3 are done for today'), findsOneWidget);
      double y(String name) => tester.getTopLeft(find.text(name)).dy;
      expect(y('Otieno'), lessThan(y('Achieng')));
      expect(y('Wanjiru'), lessThan(y('Achieng')));
    });

    testWidgets('four digits open the worker\'s own page, closed on return', (
      tester,
    ) async {
      await show(tester);
      await tester.tap(find.text('Otieno'));
      await tester.pumpAndSettle();
      await enter(tester, '1987');
      expect(service.pins, ['wk:1987']);
      expect(find.text('page of Otieno'), findsOneWidget);
      expect(service.closed, 0);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(service.closed, 1);
    });

    testWidgets('a wrong PIN says so and opens nothing', (tester) async {
      await show(tester);
      await tester.tap(find.text('Otieno'));
      await tester.pumpAndSettle();
      await enter(tester, '5555');
      expect(find.text('That PIN is not right. Try again.'), findsOneWidget);
      expect(find.text('page of Otieno'), findsNothing);
    });

    testWidgets('no PIN yet: chosen with the worker\'s own password, then '
        'entered', (tester) async {
      await show(tester);
      await tester.tap(find.text('Wanjiru'));
      await tester.pumpAndSettle();
      expect(find.text('Wanjiru, choose your PIN'), findsOneWidget);
      final fields = find.byType(TextFormField);
      await tester.enterText(fields.at(0), 'w@example.com');
      await tester.enterText(fields.at(1), 'password');
      await tester.enterText(fields.at(2), '1990');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(service.chosen, ['np:w@example.com:1990']);
      await enter(tester, '1990');
      expect(service.pins, ['np:1990']);
      expect(find.text('page of Otieno'), findsOneWidget);
    });

    testWidgets('a PIN that no longer works leads to choosing a new one', (
      tester,
    ) async {
      await show(tester);
      await tester.tap(find.text('Otieno'));
      await tester.pumpAndSettle();
      await enter(tester, '6666');
      expect(find.text('Otieno, choose your PIN'), findsOneWidget);
    });
  });

  group("a worker's own page", () {
    Future<_Briefings> show(WidgetTester tester, {AppException? fail}) async {
      tall(tester);
      final briefings = _Briefings()..failure = fail;
      await tester.pumpWidget(
        _app(
          home: CrewMemberScreen(
            organizationId: 'org',
            siteId: 's',
            session: _session,
            briefingService: briefings,
            preStartService: _PreStart(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      return briefings;
    }

    testWidgets("confirms today's briefing in one tap", (tester) async {
      final briefings = await show(tester);
      expect(find.text('SYNTHETIC b-1'), findsOneWidget);
      expect(find.text('SYNTHETIC b-2'), findsNothing);
      await tester.tap(find.text("I was briefed. I'm ready"));
      await tester.pumpAndSettle();
      expect(briefings.acknowledged, isTrue);
      expect(find.text("I was briefed. I'm ready"), findsNothing);
    });

    testWidgets('says when the time is up', (tester) async {
      await show(tester, fail: const DataException('Enter your PIN again.'));
      await tester.tap(find.text("I was briefed. I'm ready"));
      await tester.pumpAndSettle();
      expect(
        find.text('Time is up. Press Done, then enter your PIN again.'),
        findsOneWidget,
      );
    });
  });

  group('what a crew member sends', () {
    test('carries who they are, and the photo', () async {
      Map<String, Object?>? sent;
      final outbox = CrewOutbox(
        _session.payload,
        uploader: (path, bytes) async => 'https://$path',
        caller: (name, data) async {
          sent = data;
          return {'id': 'x'};
        },
      );
      await outbox.send(
        callable: 'createIncident',
        data: {'a': 1},
        label: 'l',
        photo: OutboxPhoto(storagePath: 'p', bytes: Uint8List(1)),
      );
      expect(sent, {
        'a': 1,
        'photoUrl': 'https://p',
        'crewSession': {'id': 's-1', 'secret': 'secret'},
      });
    });

    test('is never saved on the device for later', () async {
      final outbox = CrewOutbox(
        _session.payload,
        caller: (_, _) async => throw FirebaseFunctionsException(
          code: 'unavailable',
          message: 'offline',
        ),
      );
      await expectLater(
        outbox.send(callable: 'createIncident', data: {}, label: 'l'),
        throwsA(
          isA<NetworkException>().having(
            (e) => e is SavedOfflineException,
            'saved',
            isFalse,
          ),
        ),
      );
      expect(outbox.entries, isEmpty);
    });
  });

  testWidgets('fits a narrow phone in Kiswahili', (tester) async {
    TestLocale.use(const Locale('sw'), scale: 1.3);
    TestLocale.narrowPhone(tester);
    for (final page in [
      CrewTodayScreen(
        organizationId: 'org',
        siteIds: const ['s'],
        service: _CrewService(),
      ),
      CrewMemberScreen(
        organizationId: 'org',
        siteId: 's',
        session: _session,
        briefingService: _Briefings(),
        preStartService: _PreStart(),
      ),
      Scaffold(
        body: ListView(
          children: [
            IncidentHandoverSection(
              incident: _incident(),
              role: AppRole.foreman,
              uid: 'me',
              service: _Incidents(),
            ),
          ],
        ),
      ),
    ]) {
      await tester.pumpWidget(_app(home: page));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }
  });

  test('an incident reads what the server stores', () {
    final at = Timestamp.fromDate(DateTime(2026, 12, 17, 9));
    final incident = Incident.fromMap('i', {
      'organizationId': 'org',
      'projectId': 'p',
      'siteId': 's',
      'reportedByUid': 'wk',
      'type': 'injury',
      'description': 'd',
      'occurredAt': at,
      'status': 'reported',
      'onForemanDevice': {'foremanName': 'Juma'},
      'actionsTaken': [
        {'text': 't', 'byName': 'Juma', 'safetyOfficerName': 'Asha', 'at': at},
        'damaged',
      ],
      'attachments': [
        {'id': 'f', 'name': 'a.pdf', 'fileType': 'application/pdf'},
      ],
      'officerReport': {'text': 'r', 'byName': 'A', 'officerTitle': 'ssho'},
      'sentToSiteManagerAt': at,
    });
    expect(incident.onDeviceOf, 'Juma');
    expect(incident.actionsTaken.single.safetyOfficerName, 'Asha');
    expect(incident.attachments.single.name, 'a.pdf');
    expect(incident.officerReport!.text, 'r');
    expect(incident.sentToSiteManagerAt, at.toDate());
  });

  group('from the report to the Site Manager', () {
    late _Incidents service;

    Future<void> show(
      WidgetTester tester,
      AppRole role, {
      Incident? incident,
      String? ownOfficer,
    }) async {
      tall(tester);
      service = _Incidents();
      await tester.pumpWidget(
        _app(
          home: Scaffold(
            body: SingleChildScrollView(
              child: IncidentHandoverSection(
                incident: incident ?? _incident(),
                role: role,
                uid: 'me',
                service: service,
                ownSafetyOfficerName: ownOfficer,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('the Foreman writes what was done, with both names', (
      tester,
    ) async {
      await show(tester, AppRole.foreman);
      expect(find.text('Review and send'), findsNothing);
      await tester.tap(find.text('Write what was done'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('actions-taken')),
        'Area closed',
      );
      await tester.enterText(
        find.byKey(const ValueKey('own-safety-officer')),
        'Asha',
      );
      await tester.pump();
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(service.calls, ['officer:Asha', 'actions:Area closed']);
    });

    testWidgets('what the Foreman typed is kept when it does not send', (
      tester,
    ) async {
      await show(tester, AppRole.foreman, ownOfficer: 'Asha');
      service.failure = const NetworkException('Network error.');
      await tester.tap(find.text('Write what was done'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('actions-taken')),
        'Area closed',
      );
      await tester.pump();
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(find.text('Network error.'), findsOneWidget);
      await tester.tap(find.text('Write what was done'));
      await tester.pumpAndSettle();
      expect(find.text('Area closed'), findsOneWidget);
    });

    testWidgets('the Safety Officer edits from what was reported, and sends', (
      tester,
    ) async {
      await show(
        tester,
        AppRole.safetyOfficer,
        incident: _incident(
          actions: const [
            IncidentActionTaken(
              text: 'Area closed',
              byName: 'Juma',
              safetyOfficerName: 'Asha',
            ),
          ],
        ),
      );
      expect(find.text('Juma · Safety Officer: Asha'), findsOneWidget);
      expect(find.text('Write what was done'), findsNothing);
      await tester.tap(find.text('Review and send'));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<TextField>(find.byKey(const ValueKey('officer-report')))
            .controller!
            .text,
        'What the worker saw\n\nArea closed',
      );
      await tester.tap(find.text('Send to Site Manager'));
      await tester.pumpAndSettle();
      expect(service.calls.single, startsWith('review:true:What the worker'));
    });

    testWidgets('the Site Manager only reads, and a closed one is fixed', (
      tester,
    ) async {
      final incident = _incident(
        status: IncidentStatus.closed,
        sentAt: DateTime(2026, 12, 17, 9),
        attachments: const [
          IncidentAttachment(
            id: 'f',
            name: 'photo.jpg',
            downloadUrl: 'https://x',
            fileType: 'image/jpeg',
            uploadedBy: 'me',
          ),
        ],
      );
      for (final role in [
        AppRole.siteManager,
        AppRole.safetyOfficer,
        AppRole.foreman,
      ]) {
        await show(tester, role, incident: incident);
        expect(find.text('photo.jpg'), findsOneWidget);
        for (final action in [
          'Write what was done',
          'Review and send',
          'Change and send again',
          'Add attachment',
        ]) {
          expect(find.text(action), findsNothing);
        }
        expect(find.byIcon(Icons.delete_outline), findsNothing);
      }
    });
  });
}
