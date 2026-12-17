import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jva_safety/core/errors/app_exception.dart';
import 'package:jva_safety/core/offline/outbox.dart';
import 'package:jva_safety/core/services/firestore_service.dart';
import 'package:jva_safety/core/services/session_controller.dart';
import 'package:jva_safety/features/authentication/domain/account_status.dart';
import 'package:jva_safety/features/authentication/domain/app_role.dart';
import 'package:jva_safety/features/authentication/domain/membership.dart';
import 'package:jva_safety/features/authentication/domain/user_profile.dart';
import 'package:jva_safety/features/corrective_actions/data/corrective_action_repository.dart';
import 'package:jva_safety/features/organizations/data/site_repository.dart';
import 'package:jva_safety/features/stop_work/data/stop_work_repository.dart';
import 'package:jva_safety/features/stop_work/data/stop_work_service.dart';
import 'package:jva_safety/features/stop_work/domain/stop_work_event.dart';
import 'package:jva_safety/features/stop_work/presentation/raise_emergency_screen.dart';
import 'package:jva_safety/features/stop_work/presentation/stop_work_screen.dart';
import 'package:jva_safety/features/work_schedule/data/schedule_service.dart';
import 'package:jva_safety/features/work_schedule/domain/schedule_models.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/test_locale.dart';

class _Session extends SessionController {
  _Session(this.role);

  final AppRole role;

  @override
  UserProfile? get profile => const UserProfile(
    uid: 'me',
    name: 'SYNTHETIC Me',
    email: 'me@example.com',
    accountStatus: AccountStatus.active,
  );

  @override
  String? get activeOrganizationId => 'alpha';

  @override
  Membership? get activeMembership => Membership(
    organizationId: 'alpha',
    role: role,
    siteIds: role == AppRole.foreman || role == AppRole.worker
        ? const ['site-1']
        : const [],
    status: MembershipStatus.active,
  );
}

class _Service extends StopWorkService {
  _Service({this.failWith});

  AppException? failWith;
  final List<Map<String, Object?>> calls = [];

  Future<void> _log(Map<String, Object?> call) async {
    calls.add(call);
    final failure = failWith;
    if (failure != null) throw failure;
  }

  @override
  Future<void> record({
    required String organizationId,
    required String siteId,
    required String submissionId,
    required String description,
    required StopWorkSeverity severity,
    String? baselineActivityItemId,
    String? location,
    String? calledByName,
    StopWorkCaller? calledBy,
    String? calledByOrganization,
  }) => _log({
    'siteId': siteId,
    'submissionId': submissionId,
    'description': description,
    'severity': severity,
    'activity': baselineActivityItemId,
    'calledBy': calledBy,
    'calledByName': calledByName,
  });

  @override
  Future<void> raiseEmergency({
    required String organizationId,
    required String siteId,
    required String submissionId,
    required EmergencyKind kind,
    required DateTime raisedAt,
    String? details,
  }) => _log({
    'raise': kind,
    'siteId': siteId,
    'submissionId': submissionId,
    'details': details,
  });

  @override
  Future<void> linkAction({
    required String organizationId,
    required String stopWorkId,
    required String correctiveActionId,
  }) => _log({'link': correctiveActionId});

  @override
  Future<void> unlinkAction({
    required String organizationId,
    required String stopWorkId,
    required String correctiveActionId,
    required String reason,
  }) => _log({'unlink': correctiveActionId, 'reason': reason});

  @override
  Future<void> recordEmergency({
    required String organizationId,
    required String stopWorkId,
    required StopWorkEmergency emergency,
  }) => _log({
    'danger': emergency.danger,
    'actions': emergency.actions,
    'hurt': emergency.hurtCount,
    'taken': emergency.hospitalCount,
    'hospital': emergency.hospital,
  });

  @override
  Future<void> recordHeadcount({
    required String organizationId,
    required String stopWorkId,
    required int expected,
    required int accounted,
    String? note,
  }) => _log({'expected': expected, 'accounted': accounted});

  @override
  Future<void> authorizeResumption({
    required String organizationId,
    required String stopWorkId,
    required String note,
  }) => _log({'resume': stopWorkId, 'note': note});
}

class _Schedule extends ScheduleService {
  @override
  Future<SiteCrews> siteCrews(String organizationId, String siteId) async =>
      SiteCrews(
        siteId: siteId,
        projectId: 'project-1',
        foremen: const [SchedulePerson(uid: 'me', name: 'SYNTHETIC Me')],
        workers: [
          for (var i = 0; i < 20; i++)
            CrewWorker(uid: 'w-$i', name: 'W $i', primaryForemanUid: 'me'),
        ],
      );

  @override
  Future<ScheduleCatalogue> catalogue(
    String organizationId,
    String siteId,
  ) async => ScheduleCatalogue.fromMap({
    'activities': [
      {'activityItemId': 'act-1', 'name': 'SYNTHETIC roofing'},
    ],
  });
}

void main() {
  late FakeFirebaseFirestore firestore;

  setUp(() async {
    firestore = FakeFirebaseFirestore();
    for (final id in ['site-1', 'site-2']) {
      await firestore.doc('organizations/alpha/sites/$id').set({
        'organizationId': 'alpha',
        'projectId': 'project-1',
        'name': 'SYNTHETIC $id',
        'code': id,
        'status': 'active',
      });
    }
  });

  Future<void> seedStop(
    String id, {
    String siteId = 'site-1',
    String status = 'stopped',
    List<String> actions = const [],
    Map<String, Object?>? emergency = const {'danger': false},
    Map<String, Object?> headcounts = const {},
  }) => firestore.doc('organizations/alpha/stop_work_events/$id').set({
    'organizationId': 'alpha',
    'siteId': siteId,
    'siteName': 'SYNTHETIC $siteId',
    'description': 'SYNTHETIC edge $id',
    'severity': 'high',
    'status': status,
    'baselineActivityItemId': 'act-1',
    'recordedByName': 'SYNTHETIC Foreman',
    'recordedAt': Timestamp.fromDate(DateTime(2026, 12, 1, 8)),
    'reportedBy': {'name': 'SYNTHETIC Visitor', 'relationship': 'visitor'},
    'blockingCorrectiveActionIds': actions,
    'emergency': ?emergency,
    'headcounts': headcounts,
    if (status == 'resumed') 'resumptionNote': 'SYNTHETIC checked',
  });

  Future<void> seedAction(
    String id, {
    String status = 'open',
    String siteId = 'site-1',
  }) => firestore.doc('organizations/alpha/corrective_actions/$id').set({
    'organizationId': 'alpha',
    'projectId': 'project-1',
    'siteId': siteId,
    'hazardId': 'hazard-1',
    'title': 'SYNTHETIC fix $id',
    'description': 'SYNTHETIC',
    'assignedTo': 'worker-1',
    'assignedBy': 'manager-1',
    'dueDate': Timestamp.fromDate(DateTime(2026, 12, 2)),
    'status': status,
    'evidenceRequired': false,
    'createdAt': Timestamp.fromDate(DateTime(2026, 12, 1)),
  });

  Future<_Service> open(
    WidgetTester tester,
    AppRole role, {
    _Service? service,
    bool narrow = false,
  }) async {
    if (narrow) {
      TestLocale.narrowPhone(tester, height: 4200);
    } else {
      tester.view.physicalSize = const Size(800, 4200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
    }
    final used = service ?? _Service();
    final store = FirestoreService(firestore: firestore);
    await tester.pumpWidget(
      ChangeNotifierProvider<SessionController>(
        create: (_) => _Session(role),
        child: MaterialApp(
          locale: TestLocale.locale,
          supportedLocales: TestLocale.supported,
          localizationsDelegates: TestLocale.delegates,
          builder: TestLocale.builder,
          home: StopWorkScreen(
            repository: StopWorkRepository(
              firestoreService: store,
              organizationId: 'alpha',
            ),
            service: used,
            correctiveActionRepository: CorrectiveActionRepository(
              firestoreService: store,
              organizationId: 'alpha',
            ),
            siteRepository: SiteRepository(
              firestoreService: store,
              organizationId: 'alpha',
            ),
            scheduleService: _Schedule(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return used;
  }

  FilledButton resumeButton(WidgetTester tester) => tester.widget<FilledButton>(
    find.widgetWithText(FilledButton, 'Authorise work to resume'),
  );

  group('the list', () {
    testWidgets('crew see their own sites; overseers see every site', (
      tester,
    ) async {
      await seedStop('one');
      await seedStop('two', siteId: 'site-2', status: 'resumed');
      for (final role in [AppRole.worker, AppRole.foreman]) {
        await open(tester, role);
        expect(find.text('SYNTHETIC edge one'), findsOneWidget);
        expect(find.text('SYNTHETIC edge two'), findsNothing);
        await tester.pumpWidget(const SizedBox());
      }
      for (final role in [AppRole.siteManager, AppRole.safetyOfficer]) {
        await open(tester, role);
        expect(find.text('SYNTHETIC edge one'), findsOneWidget);
        expect(find.text('SYNTHETIC edge two'), findsOneWidget);
        expect(find.text('1 stopped now'), findsOneWidget);
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('everyone on site may record a stop', (tester) async {
      for (final role in [
        AppRole.worker,
        AppRole.foreman,
        AppRole.siteManager,
        AppRole.safetyOfficer,
      ]) {
        await open(tester, role);
        expect(
          find.text('Record a Stop Work'),
          findsOneWidget,
          reason: role.name,
        );
        await tester.pumpWidget(const SizedBox());
      }
    });
  });

  group('recording', () {
    Future<void> fill(WidgetTester tester) async {
      await tester.tap(find.text('Record a Stop Work'));
      await tester.pumpAndSettle();
      // The Foreman's only site is chosen already.
      await tester.enterText(
        find.byType(TextFormField).first,
        'SYNTHETIC open edge',
      );
      await tester.tap(find.text('High'));
      await tester.pumpAndSettle();
    }

    Finder submit() => find.widgetWithText(FilledButton, 'Record a Stop Work');

    testWidgets('a Foreman records a stop for one activity, called by a '
        'visitor', (tester) async {
      final service = await open(tester, AppRole.foreman);
      await fill(tester);
      await tester.tap(find.text('SYNTHETIC roofing'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('A visitor'));
      await tester.pumpAndSettle();
      await tester.tap(submit());
      await tester.pumpAndSettle();
      expect(service.calls, isEmpty, reason: 'the name is required');
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Their name'),
        'SYNTHETIC Visitor',
      );
      await tester.tap(submit());
      await tester.pumpAndSettle();
      expect(service.calls.single, {
        'siteId': 'site-1',
        'submissionId': isA<String>(),
        'description': 'SYNTHETIC open edge',
        'severity': StopWorkSeverity.high,
        'activity': 'act-1',
        'calledBy': StopWorkCaller.visitor,
        'calledByName': 'SYNTHETIC Visitor',
      });
      expect(find.textContaining('Stop Work recorded.'), findsOneWidget);
    });

    testWidgets('nothing is sent until the required fields are filled', (
      tester,
    ) async {
      final service = await open(tester, AppRole.foreman);
      await tester.tap(find.text('Record a Stop Work'));
      await tester.pumpAndSettle();
      await tester.tap(submit());
      await tester.pumpAndSettle();
      expect(service.calls, isEmpty);
      expect(find.text('Describe why work is stopped.'), findsOneWidget);
    });

    testWidgets('a retry after a failure keeps the same submission id', (
      tester,
    ) async {
      final service = await open(
        tester,
        AppRole.foreman,
        service: _Service(failWith: const DataException('SYNTHETIC failure')),
      );
      await fill(tester);
      await tester.tap(submit());
      await tester.pumpAndSettle();
      expect(find.text('SYNTHETIC failure'), findsOneWidget);
      service.failWith = null;
      await tester.tap(submit());
      await tester.pumpAndSettle();
      expect(service.calls, hasLength(2));
      expect(
        service.calls.last['submissionId'],
        service.calls.first['submissionId'],
      );
    });

    testWidgets('with no signal it says nobody has been told yet', (
      tester,
    ) async {
      await open(
        tester,
        AppRole.foreman,
        service: _Service(failWith: const SavedOfflineException()),
      );
      await fill(tester);
      await tester.tap(submit());
      await tester.pumpAndSettle();
      expect(find.textContaining('Nobody has been told yet'), findsOneWidget);
      expect(find.textContaining('Stop Work recorded.'), findsNothing);
    });
  });

  group('one stop', () {
    Future<_Service> openStop(
      WidgetTester tester,
      AppRole role, {
      _Service? service,
    }) async {
      final used = await open(tester, role, service: service);
      await tester.tap(find.text('SYNTHETIC edge one'));
      await tester.pumpAndSettle();
      return used;
    }

    testWidgets('a Safety Officer resumes work, only with a note', (
      tester,
    ) async {
      await seedStop('one', actions: ['a-1']);
      await seedAction('a-1', status: 'completed');
      final service = await openStop(tester, AppRole.safetyOfficer);
      expect(find.text('SYNTHETIC roofing'), findsOneWidget);
      expect(
        find.text('Called by SYNTHETIC Visitor (A visitor)'),
        findsOneWidget,
      );
      await tester.tap(find.text('Authorise work to resume'));
      await tester.pumpAndSettle();
      final confirm = find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(FilledButton),
      );
      expect(tester.widget<FilledButton>(confirm).onPressed, isNull);
      await tester.enterText(find.byType(TextField), 'SYNTHETIC rail fitted');
      await tester.pump();
      await tester.tap(confirm);
      await tester.pumpAndSettle();
      expect(service.calls, [
        {'resume': 'one', 'note': 'SYNTHETIC rail fitted'},
      ]);
    });

    testWidgets('a Foreman records what happened and counts their crew', (
      tester,
    ) async {
      await seedStop('one', emergency: null);
      final service = await openStop(tester, AppRole.foreman);
      expect(find.text('Not recorded yet'), findsOneWidget);
      await tester.tap(find.text('Record what happened'));
      await tester.pumpAndSettle();
      final save = find.byKey(const ValueKey('save-response'));
      expect(tester.widget<FilledButton>(save).onPressed, isNull);
      expect(find.text('What was done?'), findsNothing);
      await tester.tap(find.text('Yes'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('An ambulance was called'));
      await tester.pumpAndSettle();
      Finder more(String key) => find.descendant(
        of: find.byKey(ValueKey(key)),
        matching: find.byTooltip('+1'),
      );
      expect(more('hospital'), findsNothing);
      for (final key in ['hurt', 'hurt', 'hospital']) {
        await tester.tap(more(key));
        await tester.pumpAndSettle();
      }
      await tester.enterText(
        find.widgetWithText(TextField, 'Which hospital?'),
        'SYNTHETIC hospital',
      );
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(service.calls.single, {
        'danger': true,
        'actions': [EmergencyAction.ambulance],
        'hurt': 2,
        'taken': 1,
        'hospital': 'SYNTHETIC hospital',
      });

      await tester.tap(find.text('Count my crew'));
      await tester.pumpAndSettle();
      // Their usual crew is the starting number.
      expect(find.text('20'), findsOneWidget);
      await tester.enterText(find.byKey(const ValueKey('accounted')), '19');
      await tester.pumpAndSettle();
      expect(find.textContaining('1 person is missing'), findsOneWidget);
      await tester.enterText(find.byKey(const ValueKey('accounted')), '');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Everyone is here'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save headcount'));
      await tester.pumpAndSettle();
      expect(service.calls.last, {'expected': 20, 'accounted': 20});
    });

    testWidgets('resuming waits for the record and for everyone to be '
        'accounted for', (tester) async {
      Future<void> check(String? reason) async {
        await openStop(tester, AppRole.safetyOfficer);
        expect(
          resumeButton(tester).onPressed,
          reason == null ? isNotNull : isNull,
        );
        if (reason != null) expect(find.text(reason), findsOneWidget);
        await tester.pumpWidget(const SizedBox());
      }

      await seedStop('one', emergency: null);
      await check('First record what happened.');
      const danger = {
        'danger': true,
        'actions': ['evacuated'],
        'hurtCount': 0,
        'hospitalCount': 0,
      };
      await seedStop('one', emergency: danger);
      await check('First confirm that everyone is accounted for.');
      Map<String, Object?> count(int here) => {
        'me': {
          'name': 'SYNTHETIC Foreman',
          'wholeSite': false,
          'expected': 20,
          'accounted': here,
        },
      };
      await seedStop('one', emergency: danger, headcounts: count(19));
      await check('First confirm that everyone is accounted for.');
      await seedStop('one', emergency: danger, headcounts: count(20));
      await check(null);
      await openStop(tester, AppRole.worker);
      expect(find.text('20 of 20 accounted for'), findsOneWidget);
      expect(find.text('Everyone was moved to safety'), findsOneWidget);
      expect(find.text('Nobody was hurt'), findsOneWidget);
      // A Worker reads it but does not change it.
      expect(find.text('Update what happened'), findsNothing);
      expect(find.text('Count the whole site'), findsNothing);
    });

    testWidgets('an unfinished or unreadable action blocks resuming', (
      tester,
    ) async {
      await seedStop('one', actions: ['a-1']);
      await seedAction('a-1', status: 'submittedForReview');
      await openStop(tester, AppRole.safetyOfficer);
      expect(resumeButton(tester).onPressed, isNull);
      expect(find.textContaining('Every linked corrective'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());

      await seedStop('one', actions: ['missing']);
      await openStop(tester, AppRole.safetyOfficer);
      expect(resumeButton(tester).onPressed, isNull);
    });

    testWidgets('the Site Manager and Foreman link open actions at the site '
        'but never unlink or resume', (tester) async {
      await seedStop('one', actions: ['a-1']);
      await seedAction('a-1');
      await seedAction('a-2');
      await seedAction('a-done', status: 'completed');
      await seedAction('a-elsewhere', siteId: 'site-2');
      for (final role in [AppRole.siteManager, AppRole.foreman]) {
        final service = await openStop(tester, role);
        expect(find.text('Authorise work to resume'), findsNothing);
        expect(find.text('Unlink'), findsNothing);
        await tester.tap(find.text('Link a corrective action'));
        await tester.pumpAndSettle();
        expect(find.text('SYNTHETIC fix a-1'), findsNothing);
        expect(find.text('SYNTHETIC fix a-done'), findsNothing);
        expect(find.text('SYNTHETIC fix a-elsewhere'), findsNothing);
        await tester.tap(find.text('SYNTHETIC fix a-2'));
        await tester.pumpAndSettle();
        await tester.tap(
          find.widgetWithText(FilledButton, 'Link a corrective action'),
        );
        await tester.pumpAndSettle();
        expect(service.calls, [
          {'link': 'a-2'},
        ]);
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('a Safety Officer unlinks with a reason', (tester) async {
      await seedStop('one', actions: ['a-1']);
      await seedAction('a-1');
      final service = await openStop(tester, AppRole.safetyOfficer);
      await tester.tap(find.text('Unlink'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'SYNTHETIC wrong one');
      await tester.pump();
      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.byType(FilledButton),
        ),
      );
      await tester.pumpAndSettle();
      expect(service.calls, [
        {'unlink': 'a-1', 'reason': 'SYNTHETIC wrong one'},
      ]);
    });

    testWidgets('a Worker only reads it', (tester) async {
      await seedStop('one', actions: ['a-1']);
      await openStop(tester, AppRole.worker);
      expect(
        find.textContaining('1 corrective action(s) must be'),
        findsOneWidget,
      );
      expect(find.text('Link a corrective action'), findsNothing);
      expect(find.text('Authorise work to resume'), findsNothing);
    });

    testWidgets('a refusal from the server is shown', (tester) async {
      await seedStop('one');
      await openStop(
        tester,
        AppRole.safetyOfficer,
        service: _Service(failWith: const DataException('SYNTHETIC refused')),
      );
      await tester.tap(find.text('Authorise work to resume'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'SYNTHETIC');
      await tester.pump();
      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.byType(FilledButton),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('SYNTHETIC refused'), findsOneWidget);
    });

    testWidgets('a resumed stop is history: nothing left to do', (
      tester,
    ) async {
      await seedStop('one', status: 'resumed');
      await openStop(tester, AppRole.safetyOfficer);
      expect(find.text('SYNTHETIC checked'), findsOneWidget);
      expect(find.text('Link a corrective action'), findsNothing);
      expect(find.text('Authorise work to resume'), findsNothing);
    });
  });

  testWidgets('fits a narrow phone in Kiswahili with larger text', (
    tester,
  ) async {
    TestLocale.use(const Locale('sw'), scale: 1.3);
    final sw = TestLocale.sw;
    await seedStop('one', actions: ['a-1']);
    await seedAction('a-1');
    await open(tester, AppRole.safetyOfficer, narrow: true);
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('SYNTHETIC edge one'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text(sw.stopWorkResume), findsOneWidget);
    await tester.tap(find.text(sw.stopWorkUpdateResponse));
    await tester.pumpAndSettle();
    await tester.tap(find.text(sw.stopWorkYes));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text(sw.stopWorkWhatWasDone), findsOneWidget);
    await tester.tap(find.byType(CloseButton));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    await tester.tap(find.text(sw.stopWorkRecord));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text(sw.stopWorkWhoCalled), findsOneWidget);
  });

  group('EMERGENCY', () {
    Future<void> open(
      WidgetTester tester,
      _Service service, {
      Size size = const Size(390, 844),
      double textScale = 1,
    }) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ChangeNotifierProvider<SessionController>(
          create: (_) => _Session(AppRole.worker),
          child: MaterialApp(
            locale: TestLocale.locale,
            supportedLocales: TestLocale.supported,
            localizationsDelegates: TestLocale.delegates,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: TextScaler.linear(textScale)),
              child: TestLocale.builder(context, child),
            ),
            home: RaiseEmergencyScreen(
              service: service,
              siteRepository: SiteRepository(
                firestoreService: FirestoreService(firestore: firestore),
                organizationId: 'alpha',
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('a Worker alerts everyone with two taps', (tester) async {
      final service = _Service();
      await open(tester, service);
      await tester.tap(find.text('ALERT EVERYONE NOW'));
      await tester.pumpAndSettle();
      expect(service.calls, isEmpty);
      expect(
        find.text('Choose what is happening and the site.'),
        findsOneWidget,
      );
      await tester.tap(find.text('Fire'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('ALERT EVERYONE NOW'));
      await tester.pumpAndSettle();
      expect(service.calls.single['raise'], EmergencyKind.fire);
      expect(service.calls.single['siteId'], 'site-1');
      expect(service.calls.single['details'], isNull);
      expect(
        find.text('Everyone on the site is being alerted'),
        findsOneWidget,
      );
    });

    testWidgets('with no signal it never claims anyone was alerted', (
      tester,
    ) async {
      await open(tester, _Service(failWith: const SavedOfflineException()));
      await tester.tap(find.text('Storm or hail'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('ALERT EVERYONE NOW'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('nobody has been alerted yet'),
        findsOneWidget,
      );
      expect(find.text('Everyone on the site is being alerted'), findsNothing);
    });

    testWidgets('a refused alert says so and can be sent again', (
      tester,
    ) async {
      final service = _Service(failWith: const DataException('SYNTHETIC'));
      await open(tester, service);
      await tester.tap(find.text('Fire'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('ALERT EVERYONE NOW'));
      await tester.pumpAndSettle();
      expect(find.textContaining('The alert was NOT sent'), findsOneWidget);
      service.failWith = null;
      await tester.tap(find.text('ALERT EVERYONE NOW'));
      await tester.pumpAndSettle();
      expect(service.calls.map((c) => c['submissionId']).toSet(), hasLength(1));
      expect(
        find.text('Everyone on the site is being alerted'),
        findsOneWidget,
      );
    });

    testWidgets('fits a small phone with large text', (tester) async {
      await open(
        tester,
        _Service(),
        size: const Size(320, 568),
        textScale: 1.6,
      );
      expect(tester.takeException(), isNull);
    });

    test('a stored emergency is read back, with who else raised it', () async {
      await seedStop('fire');
      final ref = firestore.doc('organizations/alpha/stop_work_events/fire');
      await ref.update({
        'emergencyKind': 'fire',
        'alsoRaisedBy': [
          {'name': 'SYNTHETIC B', 'details': 'Two on the roof'},
        ],
      });
      final event = StopWorkEvent.fromFirestore(await ref.get());
      expect(event.emergencyKind, EmergencyKind.fire);
      expect(event.alsoRaisedBy.single.details, 'Two on the roof');
    });
  });

  test('the service sends what the callable accepts, through the '
      'outbox', () async {
    SharedPreferences.setMockInitialValues({});
    final sent = <(String, Map<String, Object?>)>[];
    final service = StopWorkService(
      outbox: Outbox(
        caller: (name, data) async {
          sent.add((name, data));
          return null;
        },
        currentUid: () => 'me',
        isOnline: () => true,
      ),
    );
    final id = StopWorkService.newSubmissionId();
    expect(id, matches(RegExp(r'^[A-Za-z0-9_-]{8,64}$')));
    await service.record(
      organizationId: 'alpha',
      siteId: 'site-1',
      submissionId: id,
      description: 'SYNTHETIC',
      severity: StopWorkSeverity.critical,
      calledBy: StopWorkCaller.client,
      calledByName: 'SYNTHETIC Client',
    );
    expect(sent.single.$1, 'recordStopWork');
    expect(sent.single.$2, {
      'organizationId': 'alpha',
      'siteId': 'site-1',
      'clientSubmissionId': id,
      'description': 'SYNTHETIC',
      'severity': 'critical',
      'reportedBy': {'name': 'SYNTHETIC Client', 'relationship': 'client'},
    });
    await service.raiseEmergency(
      organizationId: 'alpha',
      siteId: 'site-1',
      submissionId: 'abcdefgh',
      kind: EmergencyKind.water,
      raisedAt: DateTime.utc(2026, 12, 16, 9),
    );
    expect(sent.last.$1, 'recordStopWork');
    expect(sent.last.$2, {
      'organizationId': 'alpha',
      'siteId': 'site-1',
      'clientSubmissionId': 'abcdefgh',
      'emergencyKind': 'water',
      'raisedAt': '2026-12-16T09:00:00.000Z',
    });
  });

  test('a status this app does not know still counts as stopped', () async {
    await seedStop('odd', status: 'SYNTHETIC');
    final doc = await firestore
        .doc('organizations/alpha/stop_work_events/odd')
        .get();
    expect(StopWorkEvent.fromFirestore(doc).isStopped, isTrue);
  });
}
