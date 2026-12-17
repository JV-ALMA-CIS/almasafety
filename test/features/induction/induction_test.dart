// UPGRADE PHASE 3b — project induction in the app: role actions, the
// register, a worker's own acknowledgement, the 2-second video rule, and
// Pre-Start GO/STOP with induction (docs/ALMASAFETY_UPGRADE_PLAN.md).
//
// FIXTURES ARE SYNTHETIC.

import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jva_safety/features/authentication/presentation/pin_widgets.dart';
import 'package:jva_safety/core/services/pin_login_service.dart';
import 'package:jva_safety/core/errors/app_exception.dart';
import 'package:jva_safety/core/offline/outbox.dart';
import 'package:jva_safety/features/authentication/domain/app_role.dart';
import 'package:jva_safety/features/induction/data/induction_service.dart';
import 'package:jva_safety/features/induction/domain/induction_models.dart';
import 'package:jva_safety/features/induction/presentation/induction_content_panel.dart';
import 'package:jva_safety/features/induction/presentation/induction_labels.dart';
import 'package:jva_safety/features/induction/presentation/induction_register_panel.dart';
import 'package:jva_safety/features/induction/presentation/my_induction_panel.dart';
import 'package:jva_safety/features/learning_videos/data/video_service.dart';
import 'package:jva_safety/features/learning_videos/presentation/learning_player_screen.dart';
import 'package:jva_safety/features/pre_start_checks/data/pre_start_check_service.dart';
import 'package:jva_safety/features/pre_start_checks/domain/pre_start_check.dart';
import 'package:jva_safety/features/pre_start_checks/domain/pre_start_outcome.dart';
import 'package:jva_safety/features/pre_start_checks/presentation/pre_start_check_screen.dart';
import 'package:jva_safety/features/pre_start_checks/presentation/worker_pre_start_card.dart';
import 'package:jva_safety/l10n/generated/app_localizations_en.dart';
import 'package:jva_safety/l10n/generated/app_localizations_sw.dart';
import 'package:jva_safety/routing/app_router.dart';
import 'package:jva_safety/routing/app_routes.dart';
import 'package:jva_safety/routing/app_shell.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/test_locale.dart';

const _content = InductionContent(
  en: InductionLanguageContent(
    title: 'SYNTHETIC Project induction',
    sections: [InductionSection(heading: 'Site rules', body: 'Sign in.')],
  ),
  sw: InductionLanguageContent(
    title: 'SYNTHETIC Utangulizi wa mradi',
    sections: [InductionSection(heading: 'Kanuni', body: 'Jisajili.')],
  ),
);

InductionVersion _version(
  InductionVersionStatus status, {
  List<String> editedBy = const [],
  String? adoptedBy,
  bool checked = true,
}) => InductionVersion(
  versionId: 'v-1',
  versionNumber: 1,
  status: status,
  content: _content,
  complete: true,
  contentHash: 'a' * 64,
  languageChecked: checked,
  kiswahiliEditedBy: editedBy,
  adoptedBy: adoptedBy,
);

class _FakeInduction extends InductionService {
  _FakeInduction({this.programme, this.register, this.mine = const []});

  InductionProgramme? programme;
  InductionRegister? register;
  List<MyProjectInduction> mine;
  List<InductionSessionSummary> assisted = const [];
  final calls = <String>[];
  InductionAckMethod? ackMethod;
  int registerCalls = 0;
  int assistedCalls = 0;
  bool hasPin = true;
  AppException? assistedFailure;

  /// Hooks letting a test change what the "server" returns next, as a
  /// reload after that action would see.
  void Function()? onStartSession;
  void Function()? onCloseSession;
  void Function()? onAcknowledgeAssisted;

  @override
  Future<InductionProgramme> getProgramme({
    required String organizationId,
    required String projectId,
  }) async => programme!;

  @override
  Future<InductionRegister> getRegister({
    required String organizationId,
    required String projectId,
  }) async {
    registerCalls++;
    return register!;
  }

  @override
  Future<List<InductionSessionSummary>> getAssistedSessions({
    required String organizationId,
  }) async {
    assistedCalls++;
    return assisted;
  }

  @override
  Future<String> startSession({
    required String organizationId,
    required String projectId,
    required List<String> workerUids,
    String? assistingForemanUid,
  }) async {
    calls.add('startSession ${workerUids.join(',')}');
    onStartSession?.call();
    return 's-new';
  }

  @override
  Future<void> closeSession({
    required String organizationId,
    required String sessionId,
  }) async {
    calls.add('closeSession $sessionId');
    onCloseSession?.call();
  }

  @override
  Future<void> acknowledgeAssisted({
    required String organizationId,
    required String sessionId,
    required String workerUid,
    required String workerPin,
  }) async {
    if (workerPin == '5555') {
      throw const PinLoginException(PinProblem.wrongPin);
    }
    if (assistedFailure case final failure?) throw failure;
    if (!hasPin) throw const PinLoginException(PinProblem.passwordNeeded);
    calls.add('acknowledgeAssisted $sessionId $workerUid');
    onAcknowledgeAssisted?.call();
  }

  @override
  Future<List<MyProjectInduction>> getMine({
    required String organizationId,
  }) async => mine;

  @override
  Future<void> verify({
    required String organizationId,
    required String projectId,
    required String versionId,
  }) async {
    calls.add('verify');
  }

  @override
  Future<void> signOff({
    required String organizationId,
    required String projectId,
    required List<String> workerUids,
  }) async => calls.add('signOff ${workerUids.join(',')}');

  @override
  Future<void> acknowledge({
    required String organizationId,
    required String sessionId,
    required InductionAckMethod method,
  }) async {
    calls.add('acknowledge $sessionId');
    ackMethod = method;
  }
}

/// Stands in for the invitee choosing a PIN on the assisting device.
class _FakeConfirmer extends WorkerCredentialConfirmer {
  const _FakeConfirmer([this.onChosen]);

  final void Function(String workerUid, String pin)? onChosen;

  @override
  Future<void> choosePin({
    required String workerUid,
    required String email,
    required String password,
    required String pin,
  }) async => onChosen?.call(workerUid, pin);
}

Widget _wrap(Widget child) => MaterialApp(
  locale: TestLocale.locale,
  supportedLocales: TestLocale.supported,
  localizationsDelegates: TestLocale.delegates,
  builder: TestLocale.builder,
  home: Scaffold(body: SingleChildScrollView(child: child)),
);

Future<void> _content_(
  WidgetTester tester,
  _FakeInduction service,
  AppRole role, {
  String uid = 'me',
}) async {
  await tester.pumpWidget(
    _wrap(
      InductionContentPanel(
        organizationId: 'org-1',
        projectId: 'p-1',
        role: role,
        uid: uid,
        service: service,
      ),
    ),
  );
  await tester.pumpAndSettle();
}

ButtonStyleButton _button(WidgetTester tester, String key) =>
    tester.widget<ButtonStyleButton>(
      find.descendant(
        of: find.byKey(ValueKey(key)),
        matching: find.byWidgetPredicate((w) => w is ButtonStyleButton),
      ),
    );

void _tall(WidgetTester tester) {
  tester.view.physicalSize = const Size(600, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

InductionProgramme _programme(InductionVersion v, {bool applies = false}) =>
    InductionProgramme(
      projectId: 'p-1',
      currentVersionNumber: null,
      applies: applies,
      versions: [v],
    );

void main() {
  setUp(() => TestLocale.use(const Locale('en')));

  group('statuses and the 2-second video rule', () {
    test('Awaiting sign-off never blocks; the other blocks do', () {
      expect(InductionStatus.awaitingSignOff.cleared, isTrue);
      expect(InductionStatus.grandfathered.cleared, isTrue);
      expect(InductionStatus.inducted.cleared, isTrue);
      expect(InductionStatus.notInducted.cleared, isFalse);
      expect(InductionStatus.reAcknowledgementDue.cleared, isFalse);
      expect(InductionStatus.expired.cleared, isFalse);
      expect(InductionStatus.parse('nonsense'), InductionStatus.notInducted);
    });

    test('every status has its own words in English and Kiswahili', () {
      for (final l10n in [AppLocalizationsEn(), AppLocalizationsSw()]) {
        final labels = {
          for (final s in InductionStatus.values) inductionStatusLabel(l10n, s),
        };
        expect(labels, hasLength(InductionStatus.values.length));
      }
    });

    test('at most 2 seconds unplayed, measured from actual playback', () {
      PlaybackTracker play(List<List<double>> ranges) {
        final t = PlaybackTracker();
        for (final r in ranges) {
          t.onPosition(r[0], playing: false);
          for (var s = r[0]; s <= r[1] + 1e-9; s += 0.5) {
            t.onPosition(s, playing: true);
          }
        }
        return t;
      }

      expect(
        play([
          [0, 98],
        ]).isFullyWatched(100),
        isTrue,
      );
      expect(
        play([
          [0, 97.5],
        ]).isFullyWatched(100),
        isFalse,
      );
      // 90 % played is no longer enough (the old app threshold).
      expect(
        play([
          [0, 90],
        ]).isFullyWatched(100),
        isFalse,
      );
      // Gaps of at most 1 second are joined, exactly as the server does.
      expect(
        play([
          [0, 50],
          [51, 99],
        ]).isFullyWatched(100),
        isTrue,
      );
      expect(
        play([
          [0, 50],
          [52.5, 100],
        ]).isFullyWatched(100),
        isFalse,
      );
      // Seeking to the end plays nothing.
      final seek = PlaybackTracker()
        ..onPosition(0, playing: true)
        ..onPosition(99.5, playing: true)
        ..onPosition(100, playing: true);
      expect(seek.isFullyWatched(100), isFalse);
      expect(PlaybackTracker().isFullyWatched(0), isFalse);
      // A coverage the server already recorded is judged the same way.
      expect(coverageMeetsWatchRule(0.98, 100), isTrue);
      expect(coverageMeetsWatchRule(0.97, 100), isFalse);
      expect(coverageMeetsWatchRule(0.99, 300), isFalse);
    });
  });

  group('content: each role sees only its own actions', () {
    testWidgets('Admin adopts only a checked draft; no verify or publish', (
      tester,
    ) async {
      final service = _FakeInduction(
        programme: _programme(
          _version(InductionVersionStatus.draft, checked: false),
        ),
      );
      await _content_(tester, service, AppRole.admin);
      expect(find.byKey(const ValueKey('induction-edit-draft')), findsOne);
      expect(find.byKey(const ValueKey('induction-record-check')), findsOne);
      expect(_button(tester, 'induction-adopt').onPressed, isNull);
      expect(find.byKey(const ValueKey('induction-verify')), findsNothing);
      expect(find.byKey(const ValueKey('induction-publish')), findsNothing);
      expect(
        find.byKey(const ValueKey('induction-edit-kiswahili')),
        findsNothing,
      );
    });

    testWidgets('the Safety Officer who edited the Kiswahili cannot verify; '
        'another Safety Officer can', (tester) async {
      final service = _FakeInduction(
        programme: _programme(
          _version(InductionVersionStatus.adopted, editedBy: ['so-editor']),
        ),
      );
      await _content_(tester, service, AppRole.safetyOfficer, uid: 'so-editor');
      expect(_button(tester, 'induction-verify').onPressed, isNull);
      expect(
        find.text(
          'You worked on this version, so another Safety Officer '
          'must verify it.',
        ),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('induction-adopt')), findsNothing);

      await _content_(tester, service, AppRole.safetyOfficer, uid: 'so-other');
      expect(_button(tester, 'induction-verify').onPressed, isNotNull);
      await tester.tap(find.byKey(const ValueKey('induction-verify')));
      await tester.pumpAndSettle();
      // The safety meaning must be confirmed before verifying.
      final confirm = find.byKey(const ValueKey('induction-verify-confirm'));
      expect(tester.widget<FilledButton>(confirm).onPressed, isNull);
      await tester.tap(
        find.text(
          'I have checked that the Kiswahili keeps the safety meaning '
          'of the English.',
        ),
      );
      await tester.pump();
      await tester.tap(confirm);
      await tester.pumpAndSettle();
      expect(service.calls, ['verify']);
    });

    testWidgets('the Site Manager publishes a verified version only', (
      tester,
    ) async {
      final service = _FakeInduction(
        programme: _programme(_version(InductionVersionStatus.verified)),
      );
      await _content_(tester, service, AppRole.siteManager);
      expect(find.byKey(const ValueKey('induction-publish')), findsOne);
      for (final key in [
        'induction-adopt',
        'induction-verify',
        'induction-edit-draft',
        'induction-edit-kiswahili',
        'induction-record-check',
      ]) {
        expect(find.byKey(ValueKey(key)), findsNothing, reason: key);
      }
    });

    testWidgets('the AI check carries its notice and never reads as an '
        'approval', (tester) async {
      final service = _FakeInduction(
        programme: _programme(
          InductionVersion(
            versionId: 'v-1',
            versionNumber: 1,
            status: InductionVersionStatus.draft,
            content: _content,
            complete: true,
            contentHash: 'a' * 64,
            languageChecked: true,
            languageCheck: const LanguageCheck(
              issuesFlagged: true,
              findings: [
                LanguageCheckFinding(
                  area: 'naturalPhrasing',
                  concern: 'SYNTHETIC: may sound unnatural',
                  uncertain: true,
                ),
              ],
              checkedOn: '2026-12-11',
            ),
          ),
        ),
      );
      await _content_(tester, service, AppRole.admin);
      expect(
        find.textContaining(
          'not a substitute for review by a qualified '
          'native Kiswahili speaker',
        ),
        findsOneWidget,
      );
      expect(find.text('1 items flagged by the AI check'), findsOneWidget);
    });

    testWidgets('the content shows in Kiswahili for a Kiswahili user and '
        'switches to English', (tester) async {
      TestLocale.use(const Locale('sw'));
      final service = _FakeInduction(
        programme: _programme(_version(InductionVersionStatus.draft)),
      );
      await _content_(tester, service, AppRole.admin);
      expect(find.text('SYNTHETIC Utangulizi wa mradi'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('induction-switch-language')));
      await tester.pump();
      expect(find.text('SYNTHETIC Project induction'), findsOneWidget);
    });
  });

  group('register', () {
    const register = InductionRegister(
      applies: true,
      currentVersionNumber: 1,
      people: [
        RegisterPerson(
          uid: 'w-1',
          name: 'SYNTHETIC Asha',
          role: 'worker',
          status: InductionStatus.awaitingSignOff,
        ),
        RegisterPerson(
          uid: 'w-2',
          name: 'SYNTHETIC Baraka',
          role: 'worker',
          status: InductionStatus.notInducted,
        ),
        RegisterPerson(
          uid: 'f-1',
          name: 'SYNTHETIC Chege',
          role: 'foreman',
          status: InductionStatus.reAcknowledgementDue,
        ),
        RegisterPerson(
          uid: 'w-3',
          name: 'SYNTHETIC Dalia',
          role: 'worker',
          status: InductionStatus.inducted,
        ),
      ],
    );

    Future<_FakeInduction> pump(WidgetTester tester, AppRole role) async {
      _tall(tester);
      final service = _FakeInduction(register: register);
      await tester.pumpWidget(
        _wrap(
          InductionRegisterPanel(
            organizationId: 'org-1',
            projectId: 'p-1',
            role: role,
            service: service,
          ),
        ),
      );
      await tester.pumpAndSettle();
      return service;
    }

    testWidgets('shows each person\'s status in words, pre-filled', (
      tester,
    ) async {
      await pump(tester, AppRole.siteManager);
      for (final text in [
        'Awaiting sign-off',
        'Not inducted – Not cleared',
        'Re-acknowledgement due',
        'Inducted',
      ]) {
        expect(find.text(text), findsWidgets, reason: text);
      }
      expect(find.text('SYNTHETIC Asha'), findsOneWidget);
    });

    testWidgets('only the Site Manager signs off, and only people Awaiting '
        'sign-off', (tester) async {
      final service = await pump(tester, AppRole.siteManager);
      await tester.tap(find.text('SYNTHETIC Baraka'));
      await tester.pump();
      expect(_button(tester, 'induction-sign-off').onPressed, isNull);
      await tester.tap(find.text('SYNTHETIC Baraka'));
      await tester.pump();
      await tester.tap(find.text('SYNTHETIC Asha'));
      await tester.pump();
      expect(_button(tester, 'induction-sign-off').onPressed, isNotNull);
      await tester.tap(find.byKey(const ValueKey('induction-sign-off')));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('induction-sign-off-confirm')),
      );
      await tester.pumpAndSettle();
      expect(service.calls, ['signOff w-1']);

      await pump(tester, AppRole.safetyOfficer);
      expect(find.byKey(const ValueKey('induction-sign-off')), findsNothing);
      expect(find.byKey(const ValueKey('induction-start-session')), findsOne);
    });
  });

  group('a worker acknowledges only their own induction', () {
    Future<_FakeInduction> pump(
      WidgetTester tester,
      MyProjectInduction project,
    ) async {
      final service = _FakeInduction(mine: [project]);
      await tester.pumpWidget(
        _wrap(
          MyInductionPanel(
            organizationId: 'org-1',
            service: service,
            projectNames: const {'p-1': 'SYNTHETIC Project'},
          ),
        ),
      );
      await tester.pumpAndSettle();
      return service;
    }

    testWidgets('every statement and the phone must be chosen first', (
      tester,
    ) async {
      final service = await pump(
        tester,
        const MyProjectInduction(
          projectId: 'p-1',
          status: InductionStatus.notInducted,
          currentVersionNumber: 1,
          content: _content,
          openSessions: ['s-1'],
        ),
      );
      expect(find.text('SYNTHETIC Project'), findsOneWidget);
      expect(find.textContaining('your Pre-Start GO is refused'), findsOne);
      final ack = find.byKey(const ValueKey('my-induction-acknowledge'));
      expect(tester.widget<FilledButton>(ack).onPressed, isNull);
      for (final text in [
        'I received this project induction myself.',
        'I understand the site rules, hazards and emergency arrangements '
            'explained to me.',
        'I had the chance to ask questions.',
      ]) {
        await tester.ensureVisible(find.text(text));
        await tester.tap(find.text(text));
        await tester.pump();
      }
      expect(tester.widget<FilledButton>(ack).onPressed, isNull);
      await tester.ensureVisible(find.text('My own phone'));
      await tester.tap(find.text('My own phone'));
      await tester.pump();
      await tester.ensureVisible(ack);
      await tester.tap(ack);
      await tester.pumpAndSettle();
      expect(service.calls, ['acknowledge s-1']);
      expect(service.ackMethod, InductionAckMethod.ownDevice);
    });

    testWidgets('with no open session there is nothing to acknowledge', (
      tester,
    ) async {
      await pump(
        tester,
        const MyProjectInduction(
          projectId: 'p-1',
          status: InductionStatus.reAcknowledgementDue,
          currentVersionNumber: 2,
          content: _content,
          openSessions: [],
        ),
      );
      expect(find.text('Re-acknowledgement due'), findsOneWidget);
      expect(
        find.text(
          'Ask your Site Manager or Safety Officer to start your '
          'induction.',
        ),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('my-induction-acknowledge')),
        findsNothing,
      );
    });

    testWidgets('Awaiting sign-off is shown as not blocked', (tester) async {
      await pump(
        tester,
        const MyProjectInduction(
          projectId: 'p-1',
          status: InductionStatus.awaitingSignOff,
          currentVersionNumber: 1,
          content: _content,
          openSessions: [],
        ),
      );
      expect(find.textContaining('You are not blocked'), findsOneWidget);
    });
  });

  group(
    'open sessions: listed from the server, refreshed, Foreman-only assist',
    () {
      const people = [
        RegisterPerson(
          uid: 'w-1',
          name: 'SYNTHETIC Asha',
          role: 'worker',
          status: InductionStatus.notInducted,
        ),
        RegisterPerson(
          uid: 'w-2',
          name: 'SYNTHETIC Baraka',
          role: 'worker',
          status: InductionStatus.awaitingSignOff,
        ),
      ];
      const sessionS1 = InductionSessionSummary(
        sessionId: 's-1',
        projectId: 'p-1',
        versionNumber: 1,
        conductedBy: 'so-1',
        assistingForemanUid: 'f-1',
        invitees: [
          InductionSessionInvitee(uid: 'w-1', name: 'SYNTHETIC Asha'),
          InductionSessionInvitee(
            uid: 'w-2',
            name: 'SYNTHETIC Baraka',
            acknowledged: true,
          ),
        ],
        acknowledgedUids: ['w-2'],
      );

      InductionRegister registerWith(List<InductionSessionSummary> sessions) =>
          InductionRegister(
            applies: true,
            currentVersionNumber: 1,
            people: people,
            openSessions: sessions,
          );

      test('the register parses open sessions; an absent list is empty', () {
        final reg = InductionRegister.fromMap({
          'applies': true,
          'people': <Object?>[],
          'openSessions': [
            {
              'sessionId': 's-1',
              'projectId': 'p-1',
              'versionNumber': 2,
              'assistingForemanUid': 'f-1',
              'acknowledgedUids': ['w-2'],
              'invitees': [
                {'uid': 'w-1', 'name': 'SYNTHETIC Asha', 'acknowledged': false},
                {
                  'uid': 'w-2',
                  'name': 'SYNTHETIC Baraka',
                  'acknowledged': true,
                },
              ],
            },
          ],
        });
        expect(reg.openSessions.single.sessionId, 's-1');
        expect(reg.openSessions.single.invitees[1].acknowledged, isTrue);
        expect(reg.openSessions.single.acknowledgedUids, ['w-2']);
        expect(
          InductionRegister.fromMap({'people': <Object?>[]}).openSessions,
          isEmpty,
        );
      });

      Future<_FakeInduction> pumpRegister(
        WidgetTester tester,
        _FakeInduction service,
        AppRole role,
      ) async {
        _tall(tester);
        await tester.pumpWidget(
          _wrap(
            InductionRegisterPanel(
              organizationId: 'org-1',
              projectId: 'p-1',
              role: role,
              service: service,
            ),
          ),
        );
        await tester.pumpAndSettle();
        return service;
      }

      Future<_FakeInduction> pumpMine(
        WidgetTester tester,
        _FakeInduction service, {
        required bool isForeman,
        String currentUid = 'f-1',
        WorkerCredentialConfirmer confirmer = const _FakeConfirmer(),
      }) async {
        _tall(tester);
        await tester.pumpWidget(
          _wrap(
            MyInductionPanel(
              organizationId: 'org-1',
              service: service,
              projectNames: const {'p-1': 'SYNTHETIC Project'},
              isForeman: isForeman,
              currentUid: currentUid,
              confirmer: confirmer,
            ),
          ),
        );
        await tester.pumpAndSettle();
        return service;
      }

      _FakeInduction mineService() => _FakeInduction(
        mine: const [
          MyProjectInduction(
            projectId: 'p-1',
            status: InductionStatus.awaitingSignOff,
            currentVersionNumber: 1,
            content: null,
            openSessions: [],
          ),
        ],
      );

      Future<void> completeAssistedDialog(WidgetTester tester) async {
        for (final text in [
          'I received this project induction myself.',
          'I understand the site rules, hazards and emergency arrangements '
              'explained to me.',
          'I had the chance to ask questions.',
        ]) {
          await tester.ensureVisible(find.text(text));
          await tester.tap(find.text(text));
          await tester.pump();
        }
        await tester.tap(find.byKey(const ValueKey('assisted-submit')));
        await tester.pumpAndSettle();
      }

      Future<void> enterPin(WidgetTester tester, String pin) async {
        await tester.enterText(find.byType(PinEntryField), pin);
        await tester.pumpAndSettle();
      }

      testWidgets('an open session from the server is shown on entry, with '
          'who has acknowledged', (tester) async {
        final service = _FakeInduction(register: registerWith([sessionS1]));
        await pumpRegister(tester, service, AppRole.safetyOfficer);
        expect(find.text('Session open for 2 people'), findsOneWidget);
        expect(
          find.byKey(const ValueKey('induction-ack-here-w-1')),
          findsOneWidget,
        );
        expect(find.text('SYNTHETIC Baraka · Acknowledged'), findsOneWidget);
        expect(
          find.byKey(const ValueKey('induction-close-s-1')),
          findsOneWidget,
        );
        expect(service.registerCalls, 1);
      });

      testWidgets('closing a session reloads the register from the server', (
        tester,
      ) async {
        final service = _FakeInduction(register: registerWith([sessionS1]));
        service.onCloseSession = () => service.register = registerWith([]);
        await pumpRegister(tester, service, AppRole.siteManager);
        await tester.tap(find.byKey(const ValueKey('induction-close-s-1')));
        await tester.pumpAndSettle();
        expect(service.calls, contains('closeSession s-1'));
        expect(service.registerCalls, greaterThan(1));
        expect(find.text('Session open for 2 people'), findsNothing);
      });

      testWidgets('starting a session reloads the register from the server', (
        tester,
      ) async {
        final service = _FakeInduction(register: registerWith([]));
        service.onStartSession = () =>
            service.register = registerWith([sessionS1]);
        await pumpRegister(tester, service, AppRole.siteManager);
        expect(find.text('Session open for 2 people'), findsNothing);
        await tester.tap(find.text('SYNTHETIC Asha'));
        await tester.pump();
        await tester.tap(find.byKey(const ValueKey('induction-start-session')));
        await tester.pumpAndSettle();
        expect(service.calls, contains('startSession w-1'));
        expect(service.registerCalls, greaterThan(1));
        expect(find.text('Session open for 2 people'), findsOneWidget);
      });

      testWidgets('a Foreman sees only their assisted sessions: no close, '
          'no assisted button for themselves', (tester) async {
        final service = mineService();
        service.assisted = const [
          InductionSessionSummary(
            sessionId: 's-9',
            projectId: 'p-1',
            versionNumber: 1,
            conductedBy: 'so-1',
            assistingForemanUid: 'f-1',
            invitees: [
              InductionSessionInvitee(uid: 'f-1', name: 'SYNTHETIC Chege'),
              InductionSessionInvitee(uid: 'w-1', name: 'SYNTHETIC Asha'),
              InductionSessionInvitee(
                uid: 'w-2',
                name: 'SYNTHETIC Baraka',
                acknowledged: true,
              ),
            ],
          ),
        ];
        await pumpMine(tester, service, isForeman: true);
        expect(
          find.text('Induction sessions you are assisting'),
          findsOneWidget,
        );
        expect(find.text('Session open for 3 people'), findsOneWidget);
        expect(
          find.byKey(const ValueKey('induction-ack-here-w-1')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('induction-ack-here-f-1')),
          findsNothing,
        );
        expect(find.text('SYNTHETIC Baraka · Acknowledged'), findsOneWidget);
        expect(find.byKey(const ValueKey('induction-close-s-9')), findsNothing);
        expect(service.assistedCalls, 1);
      });

      testWidgets('a Worker is never offered assisted sessions', (
        tester,
      ) async {
        final service = mineService();
        service.assisted = const [sessionS1];
        await pumpMine(tester, service, isForeman: false, currentUid: 'w-1');
        expect(find.text('Induction sessions you are assisting'), findsNothing);
        expect(service.assistedCalls, 0);
      });

      testWidgets('assisted acknowledgement needs the invitee\'s own PIN: '
          'a wrong one is refused', (tester) async {
        final service = mineService();
        service.assisted = const [sessionS1];
        await pumpMine(tester, service, isForeman: true);
        await tester.tap(find.byKey(const ValueKey('induction-ack-here-w-1')));
        await tester.pumpAndSettle();
        expect(find.text('SYNTHETIC Asha acknowledges'), findsOneWidget);
        expect(
          tester
              .widget<FilledButton>(
                find.byKey(const ValueKey('assisted-submit')),
              )
              .onPressed,
          isNull,
        );
        await completeAssistedDialog(tester);
        expect(find.text('SYNTHETIC Asha, enter your PIN'), findsOneWidget);
        await enterPin(tester, '5555');
        expect(find.text('That PIN is not right. Try again.'), findsOneWidget);
        // Giving up leaves nothing recorded and the statements in place.
        await tester.tap(find.text('Cancel').last);
        await tester.pumpAndSettle();
        expect(find.text('SYNTHETIC Asha acknowledges'), findsOneWidget);
        expect(
          service.calls.where((c) => c.startsWith('acknowledgeAssisted')),
          isEmpty,
        );
      });

      testWidgets('without a PIN yet, the invitee chooses one and goes on', (
        tester,
      ) async {
        final service = mineService()..hasPin = false;
        service.assisted = const [sessionS1];
        final chosen = <String>[];
        await pumpMine(
          tester,
          service,
          isForeman: true,
          confirmer: _FakeConfirmer((uid, pin) {
            chosen.add('$uid:$pin');
            service.hasPin = true;
          }),
        );
        await tester.tap(find.byKey(const ValueKey('induction-ack-here-w-1')));
        await tester.pumpAndSettle();
        await completeAssistedDialog(tester);
        await enterPin(tester, '1987');
        expect(find.text('SYNTHETIC Asha, choose your PIN'), findsOneWidget);
        final fields = find.descendant(
          of: find.byType(Form),
          matching: find.byType(TextFormField),
        );
        await tester.enterText(fields.at(0), 'asha@example.com');
        await tester.enterText(fields.at(1), 'synthetic-password');
        await tester.enterText(fields.at(2), '1987');
        await tester.tap(find.text('Save'));
        await tester.pumpAndSettle();
        expect(chosen, ['w-1:1987']);
        await enterPin(tester, '1987');
        expect(service.calls, contains('acknowledgeAssisted s-1 w-1'));
      });

      testWidgets('a closed session is explained, not blamed on the PIN', (
        tester,
      ) async {
        final service = mineService()
          ..assistedFailure = const DataException(
            'This induction session has closed.',
          );
        service.assisted = const [sessionS1];
        await pumpMine(tester, service, isForeman: true);
        await tester.tap(find.byKey(const ValueKey('induction-ack-here-w-1')));
        await tester.pumpAndSettle();
        await completeAssistedDialog(tester);
        await enterPin(tester, '1987');
        expect(find.byType(PinEntryField), findsNothing);
        expect(find.text('This induction session has closed.'), findsOneWidget);
      });

      testWidgets('a successful assisted acknowledgement reloads the '
          'Foreman\'s sessions from the server', (tester) async {
        final service = mineService();
        service.assisted = const [sessionS1];
        service.onAcknowledgeAssisted = () => service.assisted = const [
          InductionSessionSummary(
            sessionId: 's-1',
            projectId: 'p-1',
            versionNumber: 1,
            conductedBy: 'so-1',
            assistingForemanUid: 'f-1',
            invitees: [
              InductionSessionInvitee(
                uid: 'w-1',
                name: 'SYNTHETIC Asha',
                acknowledged: true,
              ),
              InductionSessionInvitee(
                uid: 'w-2',
                name: 'SYNTHETIC Baraka',
                acknowledged: true,
              ),
            ],
            acknowledgedUids: ['w-1', 'w-2'],
          ),
        ];
        await pumpMine(tester, service, isForeman: true);
        await tester.tap(find.byKey(const ValueKey('induction-ack-here-w-1')));
        await tester.pumpAndSettle();
        await completeAssistedDialog(tester);
        await enterPin(tester, '1987');
        expect(service.calls, contains('acknowledgeAssisted s-1 w-1'));
        expect(service.assistedCalls, greaterThan(1));
        expect(find.text('SYNTHETIC Asha · Acknowledged'), findsOneWidget);
      });
    },
  );

  group('errors in Kiswahili never show raw English', () {
    test('known and unknown server messages', () {
      final sw = AppLocalizationsSw();
      expect(
        localizedInductionError(
          sw,
          const DataException(
            "You can't verify work you carried out — another reviewer must "
            'check it.',
          ),
        ),
        sw.indErrNotIndependent,
      );
      expect(
        localizedInductionError(
          sw,
          const DataException('Some new English sentence from the server.'),
        ),
        sw.indErrGeneric,
      );
      expect(
        localizedInductionError(
          AppLocalizationsEn(),
          const DataException('Some new English sentence from the server.'),
        ),
        'Some new English sentence from the server.',
      );
    });
  });

  group('Pre-Start with induction', () {
    const questions = [
      PreStartQuestion(id: 'std-ppe', prompt: 'I am wearing PPE.', kind: 'std'),
    ];
    const blocked = MyPreStartCheck(
      date: '2026-12-11',
      siteName: 'SYNTHETIC Site',
      questions: questions,
      induction: PreStartInduction(status: 'notInducted', goAllowed: false),
    );

    testWidgets('a worker not cleared is told before answering, and a STOP '
        'can still be submitted', (tester) async {
      _tall(tester);
      final service = _PreStart(outcome: PreStartOutcome.stop);
      await tester.pumpWidget(
        MaterialApp(
          home: PreStartCheckScreen(
            organizationId: 'org-1',
            check: blocked,
            service: service,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('pre-start-induction-card')), findsOne);
      expect(find.text('You can still report a STOP at any time.'), findsOne);
      await tester.tap(find.widgetWithText(OutlinedButton, 'No'));
      await tester.pump();
      await tester.tap(find.text("No — I can't fix it"));
      await tester.pump();
      await tester.enterText(find.byType(TextField), 'SYNTHETIC: no harness');
      await tester.pump();
      await tester.tap(find.widgetWithText(ElevatedButton, 'Submit Check'));
      await tester.pumpAndSettle();
      expect(service.submitted, isTrue);
      expect(find.text('STOP'), findsOneWidget);
    });

    testWidgets('an offline GO is never shown as approved', (tester) async {
      _tall(tester);
      final service = _PreStart(offline: true);
      await tester.pumpWidget(
        MaterialApp(
          home: PreStartCheckScreen(
            organizationId: 'org-1',
            check: blocked,
            service: service,
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(OutlinedButton, 'Yes'));
      await tester.pump();
      await tester.tap(find.widgetWithText(ElevatedButton, 'Submit Check'));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('pre-start-go-not-confirmed')),
        findsOne,
      );
      expect(find.textContaining('Not confirmed yet'), findsOneWidget);
      expect(find.textContaining('will be refused when it is sent'), findsOne);
      expect(find.text('Safe to start work.'), findsNothing);
    });

    testWidgets('an offline GO refused after sync says why, in Kiswahili', (
      tester,
    ) async {
      TestLocale.use(const Locale('sw'));
      SharedPreferences.setMockInitialValues({});
      var online = false;
      final outbox = Outbox(
        caller: (name, data) async => throw FirebaseFunctionsException(
          code: 'failed-precondition',
          message:
              "You have not completed this project's induction yet. You "
              "can't record a GO until then. You can still report a STOP if "
              'something is unsafe.',
        ),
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
            data: {
              'organizationId': 'org-1',
              'answers': [
                {'questionId': 'std-ppe', 'answer': 'yes'},
              ],
            },
            label: 'Daily Pre-Start Check',
          );
        } on SavedOfflineException {
          // Expected: no signal.
        }
      });
      final service = _PreStart(check: blocked);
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
      final sw = AppLocalizationsSw();
      // Waiting to send: not approved.
      expect(find.text(sw.preStartGoNotConfirmed), findsOneWidget);
      online = true;
      await tester.runAsync(outbox.flush);
      await tester.pump();
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('pre-start-go-rejected-induction')),
        findsOneWidget,
      );
      expect(find.text(sw.preStartGoRejectedInduction), findsOneWidget);
      expect(find.textContaining("can't record a GO"), findsNothing);
    });
  });

  group('routes', () {
    test('every role reaches Project Induction', () {
      expect(safetyOfficerRoutes, contains(AppRoutes.projectInduction));
      expect(systemAdministratorRoutes, contains(AppRoutes.projectInduction));
      expect(
        AppShell.titleFor(AppRoutes.projectInduction),
        'Project Induction',
      );
    });
  });
}

class _PreStart extends PreStartCheckService {
  _PreStart({
    this.check,
    this.outcome = PreStartOutcome.go,
    this.offline = false,
  });

  final MyPreStartCheck? check;
  final PreStartOutcome outcome;
  final bool offline;
  bool submitted = false;

  @override
  Future<MyPreStartCheck> getMyPreStartCheck({
    required String organizationId,
  }) async => check!;

  @override
  Future<PreStartOutcome> submitPreStartCheck({
    required String organizationId,
    required Map<String, PreStartResponse> answers,
    String? forDate,
  }) async {
    if (offline) throw const SavedOfflineException();
    submitted = true;
    return outcome;
  }
}
