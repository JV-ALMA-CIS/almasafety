import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jva_safety/core/errors/app_exception.dart';
import 'package:jva_safety/core/offline/outbox.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:jva_safety/features/daily_safety_meetings/domain/field_day.dart';
import 'package:jva_safety/features/pre_start_checks/data/pre_start_check_service.dart';
import 'package:jva_safety/features/pre_start_checks/domain/pre_start_answer.dart';
import 'package:jva_safety/features/pre_start_checks/domain/pre_start_check.dart';
import 'package:jva_safety/features/pre_start_checks/domain/pre_start_outcome.dart';
import 'package:jva_safety/features/pre_start_checks/presentation/crew_pre_start_card.dart';
import 'package:jva_safety/features/pre_start_checks/presentation/pre_start_check_screen.dart';
import 'package:jva_safety/features/pre_start_checks/presentation/worker_pre_start_card.dart';
import 'package:jva_safety/l10n/safety_labels.dart';

import '../../helpers/test_locale.dart';

const _questions = [
  PreStartQuestion(id: 'std-ppe', prompt: 'I am wearing PPE.', kind: 'std'),
  PreStartQuestion(
    id: 'req-height',
    prompt: 'Height controls are in place.',
    kind: 'requirement',
    risk: 'high',
  ),
];

class _FakeService extends PreStartCheckService {
  _FakeService({
    this.check,
    this.crew = const [],
    this.outcome = PreStartOutcome.go,
    this.submitError,
    this.loadError,
  });

  MyPreStartCheck? check;
  final List<CrewPreStartRow> crew;
  final PreStartOutcome outcome;
  final AppException? submitError;
  final AppException? loadError;
  Map<String, PreStartResponse>? submitted;
  String? submittedFor;

  @override
  Future<MyPreStartCheck> getMyPreStartCheck({
    required String organizationId,
  }) async {
    final error = loadError;
    if (error != null) throw error;
    return check!;
  }

  @override
  Future<PreStartOutcome> submitPreStartCheck({
    required String organizationId,
    required Map<String, PreStartResponse> answers,
    String? forDate,
  }) async {
    submittedFor = forDate;
    final error = submitError;
    if (error != null) throw error;
    submitted = answers;
    return outcome;
  }

  @override
  Future<List<CrewPreStartRow>> getSiteCrewPreStartChecks({
    required String organizationId,
    required String siteId,
  }) async => crew;
}

Widget _wrap(Widget child) => MaterialApp(
  locale: TestLocale.locale,
  supportedLocales: TestLocale.supported,
  localizationsDelegates: TestLocale.delegates,
  builder: TestLocale.builder,
  home: Scaffold(body: SingleChildScrollView(child: child)),
);

const _check = MyPreStartCheck(
  date: '2026-10-07',
  siteName: 'Rosslyn Site',
  questions: _questions,
);

Future<void> _pumpScreen(
  WidgetTester tester,
  _FakeService service, {
  MyPreStartCheck check = _check,
  bool narrow = false,
}) async {
  if (narrow) {
    TestLocale.narrowPhone(tester);
  } else {
    tester.view.physicalSize = const Size(600, 1400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
  }
  await tester.pumpWidget(
    MaterialApp(
      locale: TestLocale.locale,
      supportedLocales: TestLocale.supported,
      localizationsDelegates: TestLocale.delegates,
      builder: TestLocale.builder,
      home: PreStartCheckScreen(
        organizationId: 'org-1',
        check: check,
        service: service,
      ),
    ),
  );
}

Finder _yes(int index) => find.widgetWithText(OutlinedButton, 'Yes').at(index);
Finder _no(int index) => find.widgetWithText(OutlinedButton, 'No').at(index);

void main() {
  group('domain parsing', () {
    test('MyPreStartCheck parses questions and an existing submission', () {
      final check = MyPreStartCheck.fromMap({
        'date': '2026-10-07',
        'site': {'id': 'site-1', 'name': 'Rosslyn Site'},
        'questions': [
          {'id': 'q1', 'prompt': 'P', 'kind': 'standard', 'risk': null},
          {'prompt': 'missing id is skipped'},
        ],
        'submission': {
          'outcome': 'goCorrected',
          'answers': [
            {'prompt': 'P', 'answer': 'yes', 'note': null},
            {'prompt': 'Q', 'answer': 'fixed', 'note': 'Swapped gloves'},
          ],
        },
      });

      expect(check.siteName, 'Rosslyn Site');
      expect(check.questions.map((q) => q.id), ['q1']);
      expect(check.isDone, isTrue);
      expect(check.submission!.outcome, PreStartOutcome.goCorrected);
      expect(check.submission!.issues.single.note, 'Swapped gloves');
    });

    test('an unknown outcome is never coerced into one', () {
      expect(PreStartOutcome.tryFromId('maybe'), isNull);
      expect(
        CrewPreStartRow.fromMap({'workerId': 'w1', 'outcome': 'x'})!.outcome,
        isNull,
      );
    });
  });

  group('PreStartCheckScreen', () {
    testWidgets('Submit stays disabled until every question is answered', (
      tester,
    ) async {
      final service = _FakeService();
      await _pumpScreen(tester, service);

      ElevatedButton submit() => tester.widget<ElevatedButton>(
        find.widgetWithText(ElevatedButton, 'Submit Check'),
      );
      expect(submit().onPressed, isNull);
      expect(find.text('HIGH RISK'), findsOneWidget);

      await tester.tap(_yes(0));
      await tester.pump();
      expect(submit().onPressed, isNull);
      expect(find.text('1 of 2 answered'), findsOneWidget);

      await tester.tap(find.widgetWithText(OutlinedButton, 'Yes'));
      await tester.pump();
      expect(submit().onPressed, isNotNull);
    });

    testWidgets('all yes submits every answer and shows GO', (tester) async {
      final service = _FakeService();
      await _pumpScreen(tester, service);

      await tester.tap(_yes(0));
      await tester.pump();
      await tester.tap(find.widgetWithText(OutlinedButton, 'Yes'));
      await tester.pump();
      await tester.tap(find.widgetWithText(ElevatedButton, 'Submit Check'));
      await tester.pumpAndSettle();

      expect(service.submitted!.keys, ['std-ppe', 'req-height']);
      expect(
        service.submitted!.values.map((r) => r.answer),
        everyElement(PreStartAnswer.yes),
      );
      expect(find.text('GO'), findsOneWidget);
      expect(find.text('Safe to start work.'), findsOneWidget);
    });

    testWidgets('a No needs fixed / cannot fix and a note before submitting, '
        'and the server STOP is shown', (tester) async {
      final service = _FakeService(outcome: PreStartOutcome.stop);
      await _pumpScreen(tester, service);

      await tester.tap(_yes(0));
      await tester.pump();
      await tester.tap(_no(1));
      await tester.pump();
      ElevatedButton submit() => tester.widget<ElevatedButton>(
        find.widgetWithText(ElevatedButton, 'Submit Check'),
      );
      expect(submit().onPressed, isNull);

      await tester.tap(find.text("No — I can't fix it"));
      await tester.pump();
      expect(find.text('What is wrong?'), findsOneWidget);
      expect(submit().onPressed, isNull);

      await tester.enterText(find.byType(TextField), 'No harness anchor');
      await tester.pump();
      expect(find.text('So far: STOP'), findsOneWidget);
      await tester.tap(find.widgetWithText(ElevatedButton, 'Submit Check'));
      await tester.pumpAndSettle();

      final response = service.submitted!['req-height']!;
      expect(response.answer, PreStartAnswer.cannotFix);
      expect(response.note, 'No harness anchor');
      expect(find.text('STOP'), findsOneWidget);
      expect(find.textContaining('Your Foreman has been told'), findsOneWidget);
    });

    testWidgets('a server refusal is shown and the form stays open', (
      tester,
    ) async {
      final service = _FakeService(
        submitError: const DataException(
          "Today's questions have changed. Please reopen the check.",
        ),
      );
      await _pumpScreen(tester, service);

      await tester.tap(_yes(0));
      await tester.pump();
      await tester.tap(find.widgetWithText(OutlinedButton, 'Yes'));
      await tester.pump();
      await tester.tap(find.widgetWithText(ElevatedButton, 'Submit Check'));
      await tester.pumpAndSettle();

      expect(
        find.text("Today's questions have changed. Please reopen the check."),
        findsOneWidget,
      );
      expect(find.text('Submit Check'), findsOneWidget);
    });
  });

  group('no signal', () {
    testWidgets('a check made with no signal is saved on the phone; a STOP '
        'tells the worker to find their Foreman in person', (tester) async {
      final service = _FakeService(submitError: const SavedOfflineException());
      await _pumpScreen(tester, service);

      await tester.tap(_yes(0));
      await tester.pump();
      await tester.tap(_no(1));
      await tester.pump();
      await tester.tap(find.text("No — I can't fix it"));
      await tester.pump();
      await tester.enterText(find.byType(TextField), 'No harness anchor');
      await tester.pump();
      await tester.tap(find.widgetWithText(ElevatedButton, 'Submit Check'));
      await tester.pumpAndSettle();

      expect(service.submittedFor, '2026-10-07');
      expect(find.text('STOP'), findsOneWidget);
      expect(
        find.textContaining('your check is saved on this phone'),
        findsOneWidget,
      );
      expect(
        find.textContaining('your Foreman has NOT been told yet'),
        findsOneWidget,
      );
      expect(find.textContaining('Your Foreman has been told'), findsNothing);
    });

    testWidgets('the card shows a check waiting on this phone, then the '
        'result once it is sent', (tester) async {
      SharedPreferences.setMockInitialValues({});
      var online = false;
      final outbox = Outbox(
        caller: (name, data) async => {'outcome': 'go'},
        uploader: (path, bytes) async => '',
        currentUid: () => 'w1',
        isOnline: () => online,
        preferences: SharedPreferences.getInstance,
      );
      addTearDown(outbox.dispose);
      await tester.runAsync(() async {
        try {
          await outbox.send(
            callable: 'submitPreStartCheck',
            data: {'organizationId': 'org-1', 'forDate': '2026-10-07'},
            label: 'Daily Pre-Start Check',
          );
        } on SavedOfflineException {
          // Expected: no signal.
        }
      });
      final service = _FakeService(
        check: const MyPreStartCheck(
          date: '2026-10-07',
          siteName: 'Rosslyn Site',
          questions: _questions,
        ),
      );
      await tester.pumpWidget(
        _wrap(
          WorkerPreStartCard(
            organizationId: 'org-1',
            service: service,
            outbox: outbox,
          ),
        ),
      );
      await tester.pumpAndSettle();
      // UPGRADE PHASE 3b: a GO waiting to be sent is not shown as approved.
      expect(find.textContaining('Not confirmed yet'), findsOneWidget);
      expect(find.text('Start Check'), findsNothing);

      // Signal back: it is sent and the card asks the server again.
      service.check = const MyPreStartCheck(
        date: '2026-10-07',
        siteName: 'Rosslyn Site',
        questions: [],
        submission: PreStartSubmission(
          outcome: PreStartOutcome.go,
          answers: [],
        ),
      );
      online = true;
      await tester.runAsync(outbox.flush);
      await tester.pump();
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pumpAndSettle();
      expect(find.textContaining('saved on this phone'), findsNothing);
      expect(find.text('GO'), findsOneWidget);
    });
  });

  group('WorkerPreStartCard', () {
    testWidgets('prompts a worker who has not checked in yet', (tester) async {
      final service = _FakeService(
        check: const MyPreStartCheck(
          date: '2026-10-07',
          siteName: 'Rosslyn Site',
          questions: _questions,
        ),
      );
      await tester.pumpWidget(
        _wrap(WorkerPreStartCard(organizationId: 'org-1', service: service)),
      );
      await tester.pumpAndSettle();

      expect(find.text('Do your Pre-Start Check'), findsOneWidget);
      expect(
        find.text('2 quick questions before you start work at Rosslyn Site.'),
        findsOneWidget,
      );
      expect(find.text('Start Check'), findsOneWidget);
    });

    testWidgets("shows today's result and the worker's notes once done", (
      tester,
    ) async {
      final service = _FakeService(
        check: const MyPreStartCheck(
          date: '2026-10-07',
          siteName: 'Rosslyn Site',
          questions: [],
          submission: PreStartSubmission(
            outcome: PreStartOutcome.goCorrected,
            answers: [
              PreStartAnsweredQuestion(
                prompt: 'I am wearing PPE.',
                answer: PreStartAnswer.fixed,
                note: 'Collected a helmet',
              ),
            ],
          ),
        ),
      );
      await tester.pumpWidget(
        _wrap(WorkerPreStartCard(organizationId: 'org-1', service: service)),
      );
      await tester.pumpAndSettle();

      expect(find.text('GO corrected'), findsOneWidget);
      expect(
        find.text('Fixed: I am wearing PPE. — Collected a helmet'),
        findsOneWidget,
      );
      expect(find.text('Start Check'), findsNothing);
    });
  });

  group('CrewPreStartCard', () {
    testWidgets('counts each result and lists STOP first, then GO corrected, '
        'then not done — never a plain GO', (tester) async {
      final service = _FakeService(
        crew: const [
          CrewPreStartRow(
            workerId: 'w1',
            workerName: 'Amina',
            outcome: PreStartOutcome.go,
            issues: [],
          ),
          CrewPreStartRow(
            workerId: 'w2',
            workerName: 'Brian',
            outcome: null,
            issues: [],
          ),
          CrewPreStartRow(
            workerId: 'w3',
            workerName: 'Chebet',
            outcome: PreStartOutcome.stop,
            issues: [
              PreStartAnsweredQuestion(
                prompt: 'My tools are checked.',
                answer: PreStartAnswer.cannotFix,
                note: 'Grinder guard broken',
              ),
            ],
          ),
        ],
      );
      await tester.pumpWidget(
        _wrap(
          SingleChildScrollView(
            child: CrewPreStartCard(
              organizationId: 'org-1',
              siteId: 'site-1',
              service: service,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('2 of 3 checked in'), findsOneWidget);
      expect(find.text('1 GO'), findsOneWidget);
      expect(find.text('1 STOP'), findsOneWidget);
      expect(find.text('1 Not done'), findsOneWidget);
      expect(
        find.text('Not fixed: My tools are checked. — Grinder guard broken'),
        findsOneWidget,
      );
      expect(find.text('Amina — GO'), findsNothing);
      final stopY = tester.getTopLeft(find.text('Chebet — STOP')).dy;
      final notDoneY = tester.getTopLeft(find.text('Brian — Not done yet')).dy;
      expect(stopY, lessThan(notDoneY));
    });
  });

  group('Kiswahili (PHASE 3c)', () {
    final sw = TestLocale.sw;

    Finder swYes(int i) =>
        find.widgetWithText(OutlinedButton, sw.preStartYes).at(i);
    Finder swNo(int i) =>
        find.widgetWithText(OutlinedButton, sw.preStartNo).at(i);
    Finder swSubmit() => find.widgetWithText(ElevatedButton, sw.preStartSubmit);

    Future<void> scrollTo(WidgetTester tester, Finder f) =>
        tester.ensureVisible(f.first);

    testWidgets('the form, pictures, answers and online STOP read in '
        'Kiswahili at 320px and 1.3x text', (tester) async {
      TestLocale.use(const Locale('sw'), scale: 1.3);
      final service = _FakeService(outcome: PreStartOutcome.stop);
      await _pumpScreen(tester, service, narrow: true);
      await tester.pumpAndSettle();

      expect(find.text(sw.preStartTitle), findsOneWidget);
      expect(find.text(sw.preStartBeforeAtSite('Rosslyn Site')), findsOne);
      expect(find.text(sw.preStartIntro), findsOneWidget);
      expect(find.text(sw.preStartHighRisk), findsOneWidget);
      // Server questions are shown exactly as stored.
      expect(find.text('I am wearing PPE.'), findsOneWidget);
      expect(find.text('Height controls are in place.'), findsOneWidget);
      // App-written picture captions are translated.
      expect(find.text('Kofia ngumu'), findsOneWidget);
      expect(find.text('Kinga ya macho'), findsOneWidget);
      expect(find.text('Kazi za juu'), findsOneWidget);
      expect(find.text('Helmet'), findsNothing);
      expect(find.text('Submit Check'), findsNothing);
      expect(find.text(sw.preStartAnswered(0, 2)), findsOneWidget);
      expect(tester.takeException(), isNull);

      await scrollTo(tester, swYes(0));
      await tester.tap(swYes(0));
      await tester.pump();
      expect(find.text(sw.preStartAnswered(1, 2)), findsOneWidget);
      await scrollTo(tester, swNo(1));
      await tester.tap(swNo(1));
      await tester.pumpAndSettle();
      expect(find.text(sw.preStartAnswerFixed), findsOneWidget);
      expect(find.text(sw.preStartAnswerCannotFix), findsOneWidget);
      await scrollTo(tester, find.text(sw.preStartAnswerCannotFix));
      await tester.tap(find.text(sw.preStartAnswerCannotFix));
      await tester.pumpAndSettle();
      expect(find.text(sw.preStartWhatWrong), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'Hakuna nanga ya mkanda');
      await tester.pumpAndSettle();
      expect(find.text(sw.preStartSoFar(sw.preStartOutcomeStop)), findsOne);
      expect(tester.takeException(), isNull);

      await tester.tap(swSubmit());
      await tester.pumpAndSettle();
      // The worker's own note is sent exactly as typed.
      final response = service.submitted!['req-height']!;
      expect(response.answer, PreStartAnswer.cannotFix);
      expect(response.note, 'Hakuna nanga ya mkanda');
      expect(find.text(sw.preStartStopOnline), findsOneWidget);
      expect(find.text(sw.preStartStopOffline), findsNothing);
      expect(find.text(sw.commonDone), findsOneWidget);
      expect(find.textContaining('Foreman'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a STOP with no signal tells the worker in Kiswahili that '
        'their Foreman has NOT been told', (tester) async {
      TestLocale.use(const Locale('sw'), scale: 1.3);
      final service = _FakeService(submitError: const SavedOfflineException());
      await _pumpScreen(tester, service, narrow: true);
      await tester.pumpAndSettle();

      await scrollTo(tester, swYes(0));
      await tester.tap(swYes(0));
      await tester.pump();
      await scrollTo(tester, swNo(1));
      await tester.tap(swNo(1));
      await tester.pumpAndSettle();
      await scrollTo(tester, find.text(sw.preStartAnswerCannotFix));
      await tester.tap(find.text(sw.preStartAnswerCannotFix));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Hakuna nanga');
      await tester.pumpAndSettle();
      await tester.tap(swSubmit());
      await tester.pumpAndSettle();

      expect(service.submittedFor, '2026-10-07');
      expect(find.text('STOP'), findsOneWidget);
      expect(find.text(sw.preStartSavedNote), findsOneWidget);
      expect(find.text(sw.preStartStopOffline), findsOneWidget);
      expect(sw.preStartStopOffline, contains('HAJAAMBIWA'));
      expect(find.text(sw.preStartStopOnline), findsNothing);
      expect(find.textContaining('NOT been told'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a fixed answer reads in Kiswahili and the server GO '
        'corrected is shown', (tester) async {
      TestLocale.use(const Locale('sw'), scale: 1.3);
      final service = _FakeService(outcome: PreStartOutcome.goCorrected);
      await _pumpScreen(tester, service, narrow: true);
      await tester.pumpAndSettle();

      await scrollTo(tester, swNo(0));
      await tester.tap(swNo(0));
      await tester.pumpAndSettle();
      await tester.tap(find.text(sw.preStartAnswerFixed));
      await tester.pumpAndSettle();
      expect(find.text(sw.preStartWhatFixed), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'Nimebadilisha glavu');
      await tester.pumpAndSettle();
      await scrollTo(tester, swYes(1));
      await tester.tap(swYes(1));
      await tester.pumpAndSettle();
      expect(
        find.text(sw.preStartSoFar(sw.preStartOutcomeGoCorrected)),
        findsOneWidget,
      );
      await tester.tap(swSubmit());
      await tester.pumpAndSettle();

      expect(service.submitted!['std-ppe']!.answer, PreStartAnswer.fixed);
      expect(service.submitted!['std-ppe']!.note, 'Nimebadilisha glavu');
      expect(find.text(sw.preStartOutcomeGoCorrected), findsOneWidget);
      expect(find.text(sw.preStartStopOnline), findsNothing);
      expect(tester.takeException(), isNull);
    });

    for (final (error, expected) in [
      (
        const DataException(
          "You have already completed today's Pre-Start Check.",
        ),
        sw.preStartErrorAlreadyDone,
      ),
      (
        const DataException(
          "This Pre-Start Check was for 2026-10-06 and could not be sent "
          "that day. Please do today's check.",
        ),
        sw.preStartErrorOldCheck('2026-10-06'),
      ),
      (
        const DataException('Unexpected response from the safety service.'),
        sw.preStartErrorGeneric,
      ),
      (const NetworkException('Socket closed by peer.'), sw.errorNetwork),
    ]) {
      testWidgets('a refusal is shown in Kiswahili, never raw: '
          '${error.message}', (tester) async {
        TestLocale.use(const Locale('sw'), scale: 1.3);
        final service = _FakeService(submitError: error);
        await _pumpScreen(tester, service, narrow: true);
        await tester.pumpAndSettle();

        await scrollTo(tester, swYes(0));
        await tester.tap(swYes(0));
        await tester.pump();
        await scrollTo(tester, swYes(0));
        await tester.tap(swYes(0));
        await tester.pumpAndSettle();
        await tester.tap(swSubmit());
        await tester.pumpAndSettle();

        expect(find.text(expected), findsOneWidget);
        expect(find.text(error.message), findsNothing);
        expect(swSubmit(), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('scheduled work reads in Kiswahili; activity names and PPE '
        'stay as the plan has them', (tester) async {
      TestLocale.use(const Locale('sw'), scale: 1.3);
      TestLocale.narrowPhone(tester);
      await tester.pumpWidget(
        _wrap(
          const ScheduledWorkStatusCard(
            schedule: PreStartSchedule(
              entries: [
                PreStartScheduledEntry(
                  entryId: 'e-roof',
                  activityName: 'SYNTHETIC Roof sheets',
                  briefing: 'required',
                  ppe: ['Harness', 'Gloves'],
                  stopWorkActive: true,
                ),
              ],
              openHazardsAtSite: 1,
              myOpenCorrectiveActions: 2,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text(sw.preStartScheduleTitle), findsOneWidget);
      expect(find.text(sw.fdStopWorkActive), findsOneWidget);
      expect(
        find.text(
          'SYNTHETIC Roof sheets · '
          '${localizedBriefingLabel(sw, 'required')} · '
          '${sw.preStartStopWorkDoNotStart}',
        ),
        findsOneWidget,
      );
      expect(find.text('PPE: Harness, Gloves'), findsOneWidget);
      expect(find.text(sw.preStartOpenHazards(1)), findsOneWidget);
      expect(find.text(sw.preStartMyOpenActions(2)), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the worker card shows a load failure in Kiswahili, not the '
        'English service text', (tester) async {
      TestLocale.use(const Locale('sw'), scale: 1.3);
      TestLocale.narrowPhone(tester);
      const noSignal = NetworkException(
        'No signal. Open the app once with signal each morning so the '
        'Pre-Start questions are on your phone, then you can do today\'s '
        'check without signal.',
      );
      final service = _FakeService(loadError: noSignal);
      await tester.pumpWidget(
        _wrap(WorkerPreStartCard(organizationId: 'org-1', service: service)),
      );
      await tester.pumpAndSettle();

      expect(find.text(sw.preStartErrorNoSignalLoad), findsOneWidget);
      expect(find.text(noSignal.message), findsNothing);
      expect(find.text(sw.commonRetry), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('English at 320px and 1.3x text: the "So far" pill wraps '
        'instead of overflowing', (tester) async {
      TestLocale.use(const Locale('en'), scale: 1.3);
      await _pumpScreen(tester, _FakeService(), narrow: true);
      await tester.pumpAndSettle();
      expect(find.text('Daily Pre-Start Check'), findsOneWidget);
      expect(find.text('Before you start work at Rosslyn Site'), findsOne);
      expect(find.text('Helmet'), findsOneWidget);

      await tester.ensureVisible(_no(0));
      await tester.tap(_no(0));
      await tester.pumpAndSettle();
      await tester.tap(find.text('No — I fixed it'));
      await tester.pumpAndSettle();
      expect(find.text('What did you fix?'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'Swapped gloves');
      await tester.pumpAndSettle();
      await tester.ensureVisible(_yes(1));
      await tester.tap(_yes(1));
      await tester.pumpAndSettle();
      expect(find.text('2 of 2 answered'), findsOneWidget);
      expect(find.text('So far: GO corrected'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('English is unchanged, including the worker card load error', (
      tester,
    ) async {
      const error = DataException('Could not reach the Pre-Start service.');
      final service = _FakeService(loadError: error);
      await tester.pumpWidget(
        _wrap(WorkerPreStartCard(organizationId: 'org-1', service: service)),
      );
      await tester.pumpAndSettle();
      expect(find.text(error.message), findsOneWidget);
    });
  });
}
