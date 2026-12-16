import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:jva_safety/core/errors/app_exception.dart';
import 'package:jva_safety/core/services/firestore_service.dart';
import 'package:jva_safety/core/services/session_controller.dart';
import 'package:jva_safety/features/authentication/data/people_directory.dart';
import 'package:jva_safety/features/authentication/domain/account_status.dart';
import 'package:jva_safety/features/authentication/domain/app_role.dart';
import 'package:jva_safety/features/authentication/domain/membership.dart';
import 'package:jva_safety/features/authentication/domain/user_profile.dart';
import 'package:jva_safety/features/corrective_actions/data/corrective_action_repository.dart';
import 'package:jva_safety/features/hazards/data/hazard_repository.dart';
import 'package:jva_safety/features/inspections/data/inspection_repository.dart';
import 'package:jva_safety/features/inspections/data/inspection_service.dart';
import 'package:jva_safety/features/inspections/domain/inspection.dart';
import 'package:jva_safety/features/inspections/presentation/deficiency_log_screen.dart';
import 'package:jva_safety/features/inspections/presentation/inspection_run_screen.dart';
import 'package:jva_safety/features/inspections/presentation/inspections_screen.dart';
import 'package:jva_safety/features/organizations/data/site_repository.dart';
import 'package:jva_safety/l10n/l10n.dart';
import 'package:jva_safety/l10n/safety_labels.dart';

import '../../helpers/test_locale.dart';

/// PHASE 3c — Inspections and the Deficiency Log in Kiswahili (and
/// English unchanged), at 320px with larger text.
class _Session extends SessionController {
  _Session(this.role, {this.uid = 'manager-1'});

  final AppRole role;
  final String uid;

  @override
  UserProfile? get profile => UserProfile(
    uid: uid,
    name: 'Test',
    email: 't@example.com',
    accountStatus: AccountStatus.active,
  );

  @override
  String? get activeOrganizationId => 'org';

  @override
  Membership? get activeMembership => Membership(
    organizationId: 'org',
    role: role,
    siteIds: const ['site-1'],
    status: MembershipStatus.active,
  );
}

/// Mirrors answers into the fake database, like the callables would.
class _FakeService extends InspectionService {
  _FakeService(this.firestore);

  final FakeFirebaseFirestore firestore;
  final recorded = <String, String?>{};
  final signOffs = <String?>[];
  int submits = 0;
  AppException? startError;

  @override
  Future<String> startFromPlan({
    required String organizationId,
    required String siteId,
  }) async {
    final error = startError;
    if (error != null) throw error;
    return 'i1';
  }

  @override
  String allocateInspectionId(String organizationId) => 'free-1';

  @override
  Future<String> createFreeformInspection({
    required String organizationId,
    required String siteId,
    required String title,
    required List<({String title, List<String> points})> sections,
    String? inspectionId,
    List<InspectionAttachment> attachments = const [],
  }) async {
    final error = startError;
    if (error != null) throw error;
    return 'free-1';
  }

  @override
  Future<void> recordItem({
    required String organizationId,
    required String inspectionId,
    required String itemId,
    required InspectionResult? result,
    String? note,
    String? photoUrl,
  }) async {
    recorded[itemId] = result?.id;
    final ref = firestore.doc('organizations/org/inspections/$inspectionId');
    final items = [
      for (final raw in ((await ref.get()).data()!['items'] as List))
        Map<String, dynamic>.from(raw as Map),
    ];
    for (final item in items) {
      if (item['id'] == itemId) {
        item['result'] = result?.id;
        item['note'] = note;
      }
    }
    await ref.update({'items': items});
  }

  @override
  Future<int> submit({
    required String organizationId,
    required String inspectionId,
  }) async {
    submits++;
    return 1;
  }

  @override
  Future<void> signOff({
    required String organizationId,
    required String inspectionId,
    String? note,
  }) async => signOffs.add(note);
}

class _People extends PeopleDirectory {
  @override
  Future<Map<String, String>> namesFor(String organizationId) async => {
    'fred': 'Fred Foreman',
  };
}

void main() {
  final sw = TestLocale.sw;
  late FakeFirebaseFirestore firestore;
  late InspectionRepository repository;

  setUp(() {
    firestore = FakeFirebaseFirestore();
    repository = InspectionRepository(
      firestoreService: FirestoreService(firestore: firestore),
      organizationId: 'org',
    );
  });

  void kiswahili(WidgetTester tester, {double height = 2400}) {
    TestLocale.use(const Locale('sw'), scale: 1.3);
    TestLocale.narrowPhone(tester, height: height);
  }

  Future<void> seedInspection({
    String id = 'i1',
    String status = 'inProgress',
    String inspector = 'manager-1',
    String siteId = 'site-1',
    String templateName = 'Daily site inspection',
    List<Map<String, Object?>>? items,
    int ok = 0,
    int notOk = 0,
    int na = 0,
    String? signedOffBy,
    String? signOffNote,
  }) async {
    await firestore.doc('organizations/org/inspections/$id').set({
      'organizationId': 'org',
      'siteId': siteId,
      'siteName': 'Rosslyn Ridge',
      'templateId': 't1',
      'templateName': templateName,
      'kind': 'daily',
      'items':
          items ??
          [
            {
              'id': 'd1',
              'section': 'Daily checks',
              'text': 'Everyone wears PPE',
              'result': null,
            },
            {
              'id': 'd2',
              'section': 'Daily checks',
              'text': 'Fall protection',
              'result': null,
            },
            {
              'id': 'd3',
              'section': 'Welfare',
              'text': 'Drinking water available',
              'result': null,
            },
          ],
      'status': status,
      'inspectorUid': inspector,
      'inspectorName': 'Fred Foreman',
      'okCount': ok,
      'notOkCount': notOk,
      'naCount': na,
      'startedAt': Timestamp.fromDate(DateTime(2026, 12, 8, 7, 30)),
      'submittedAt': status == 'inProgress'
          ? null
          : Timestamp.fromDate(DateTime(2026, 12, 8, 9)),
      'signedOffByName': ?signedOffBy,
      'signOffNote': ?signOffNote,
    });
  }

  Widget app(Widget home, {AppRole role = AppRole.siteManager, String? uid}) =>
      ChangeNotifierProvider<SessionController>(
        create: (_) => _Session(role, uid: uid ?? 'manager-1'),
        child: MaterialApp(
          locale: TestLocale.locale,
          supportedLocales: TestLocale.supported,
          localizationsDelegates: TestLocale.delegates,
          builder: TestLocale.builder,
          home: Scaffold(body: home),
        ),
      );

  Widget page(_FakeService service, {AppRole role = AppRole.siteManager}) =>
      app(
        InspectionsScreen(
          repository: repository,
          service: service,
          siteRepository: SiteRepository(
            firestoreService: FirestoreService(firestore: firestore),
            organizationId: 'org',
          ),
        ),
        role: role,
      );

  Widget run(_FakeService service) => app(
    InspectionRunScreen(
      organizationId: 'org',
      inspectionId: 'i1',
      repository: repository,
      service: service,
    ),
  );

  group('labels', () {
    test('every kind, answer and status has a distinct label in both '
        'languages; English matches the stored model labels', () {
      final en = lookupAppLocalizations(const Locale('en'));
      for (final l10n in [en, sw]) {
        for (final (values, label) in <(List<Object>, String Function(Object))>[
          (
            InspectionKind.values,
            (v) => localizedInspectionKind(l10n, v as InspectionKind),
          ),
          (
            InspectionResult.values,
            (v) => localizedInspectionResult(l10n, v as InspectionResult),
          ),
          (
            InspectionStatus.values,
            (v) => localizedInspectionStatus(l10n, v as InspectionStatus),
          ),
        ]) {
          final labels = values.map(label).toList();
          expect(labels.toSet(), hasLength(values.length), reason: '$labels');
          expect(labels.where((l) => l.trim().isEmpty), isEmpty);
        }
      }
      for (final k in InspectionKind.values) {
        expect(localizedInspectionKind(en, k), k.label);
      }
      for (final r in InspectionResult.values) {
        expect(localizedInspectionResult(en, r), r.label);
      }
      for (final s in InspectionStatus.values) {
        expect(localizedInspectionStatus(en, s), s.label);
      }
    });
  });

  group('carrying out an inspection in Kiswahili', () {
    testWidgets('OK, Not OK and N/A are offered in Kiswahili and stored by '
        'their ids; the checklist wording stays as written', (tester) async {
      kiswahili(tester, height: 3200);
      await seedInspection();
      final service = _FakeService(firestore);
      await tester.pumpWidget(run(service));
      await tester.pumpAndSettle();

      expect(find.text(sw.inspectionKindDaily.toUpperCase()), findsOneWidget);
      expect(find.text('Daily site inspection'), findsOneWidget);
      expect(find.text('Everyone wears PPE'), findsOneWidget);
      expect(find.text('Daily checks'), findsOneWidget);
      expect(find.text(sw.inspAnswered(0, 3)), findsOneWidget);
      expect(find.text('✅ ${sw.inspectionResultOk}'), findsNWidgets(3));
      expect(find.text('✅ OK'), findsNothing);
      expect(tester.takeException(), isNull);

      await tester.tap(find.text('✅ ${sw.inspectionResultOk}').at(0));
      await tester.pumpAndSettle();
      await tester.tap(find.text('❌ ${sw.inspectionResultNotOk}').at(1));
      await tester.pumpAndSettle();
      await tester.tap(find.text('➖ ${sw.inspectionResultNa}').at(2));
      await tester.pumpAndSettle();

      expect(service.recorded, {'d1': 'ok', 'd2': 'notOk', 'd3': 'na'});
      expect(find.text(sw.inspAnswered(3, 3)), findsOneWidget);
      expect(find.text(sw.inspNotesNeeded(1)), findsOneWidget);
      expect(find.text(sw.inspWhatIsWrong), findsOneWidget);
      expect(find.text(sw.inspNeededToSubmit), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('submit is locked until the Not OK has a note, then the '
        'confirmation counts the deficiency in Kiswahili', (tester) async {
      kiswahili(tester, height: 3200);
      await seedInspection(
        items: [
          {'id': 'd1', 'section': 'S', 'text': 'Guardrail', 'result': null},
        ],
      );
      final service = _FakeService(firestore);
      await tester.pumpWidget(run(service));
      await tester.pumpAndSettle();

      FilledButton submit() => tester.widget<FilledButton>(
        find.ancestor(
          of: find.text(sw.inspSubmit),
          matching: find.byWidgetPredicate((w) => w is FilledButton),
        ),
      );
      expect(submit().onPressed, isNull);

      await tester.tap(find.text('❌ ${sw.inspectionResultNotOk}'));
      await tester.pumpAndSettle();
      expect(submit().onPressed, isNull);

      await tester.enterText(
        find.widgetWithText(TextField, sw.inspWhatIsWrong),
        'Reli ya ulinzi haipo',
      );
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(submit().onPressed, isNotNull);

      await tester.tap(find.text(sw.inspSubmit));
      await tester.pumpAndSettle();
      expect(find.text(sw.inspSubmitTitle), findsOneWidget);
      expect(find.text(sw.inspSubmitWithDeficiencies(1)), findsOneWidget);
      expect(find.text(sw.inspKeepChecking), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.tap(find.widgetWithText(FilledButton, sw.inspSubmit).last);
      await tester.pumpAndSettle();
      expect(service.submits, 1);
    });

    testWidgets('a submitted inspection cannot be run again', (tester) async {
      kiswahili(tester);
      await seedInspection(status: 'submitted', ok: 3);
      await tester.pumpWidget(run(_FakeService(firestore)));
      await tester.pumpAndSettle();

      expect(find.text(sw.inspAlreadySubmitted), findsOneWidget);
    });

    test('English plural fixed: two deficiencies, not "deficiencyies"', () {
      final en = lookupAppLocalizations(const Locale('en'));
      expect(
        en.inspSubmitWithDeficiencies(2),
        startsWith('2 deficiencies will be recorded'),
      );
      expect(
        en.inspSubmitWithDeficiencies(1),
        startsWith('1 deficiency will be recorded'),
      );
    });
  });

  group('Inspections page in Kiswahili', () {
    testWidgets('a Site Manager sees sections, scores and statuses in '
        'Kiswahili, and can sign off another inspector\'s work', (
      tester,
    ) async {
      kiswahili(tester, height: 3200);
      await seedInspection(
        status: 'submitted',
        inspector: 'foreman-1',
        ok: 2,
        notOk: 1,
        na: 0,
        items: [
          {
            'id': 'd1',
            'section': 'Daily checks',
            'text': 'Everyone wears PPE',
            'result': 'ok',
          },
          {
            'id': 'd2',
            'section': 'Daily checks',
            'text': 'Fall protection',
            'result': 'notOk',
            'note': 'Two roofers not tied off',
            'hazardId': 'h1',
          },
        ],
      );
      final service = _FakeService(firestore);
      await tester.pumpWidget(page(service));
      await tester.pumpAndSettle();

      expect(find.text(sw.inspectionStatusSubmitted), findsWidgets);
      // Listed under both "awaiting sign-off" and "recent".
      expect(find.text(sw.inspScore(2, 1, 0)), findsNWidgets(2));
      expect(find.text(sw.inspDeficiencyCount(1)), findsNWidgets(2));
      expect(find.text(sw.inspStartInspection), findsOneWidget);
      expect(find.text(sw.inspDeficiencyLog), findsOneWidget);
      expect(find.text('Awaiting sign-off'), findsNothing);
      expect(tester.takeException(), isNull);

      await tester.tap(find.text(sw.inspReviewSignOff).first);
      await tester.pumpAndSettle();
      expect(find.text(sw.inspDetailsTitle), findsWidgets);
      expect(find.text(sw.inspOkCount(2)), findsOneWidget);
      expect(find.text(sw.inspNotOkCount(1)), findsOneWidget);
      expect(find.text(sw.inspNaCount(0)), findsOneWidget);
      expect(find.text(sw.inspDeficiencies), findsOneWidget);
      // What the inspector wrote is shown as written.
      expect(find.text('Two roofers not tied off'), findsOneWidget);
      expect(find.text(sw.inspTrackedInHazards), findsOneWidget);
      expect(find.text(sw.inspOpenHazards), findsOneWidget);
      expect(find.text(sw.commonPrintPdf), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.tap(find.text(sw.inspSignOff).first);
      await tester.pumpAndSettle();
      expect(find.text(sw.inspSignOffTitle), findsOneWidget);
      expect(find.text(sw.inspCommentOptional), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.enterText(find.byType(TextField), 'Nimekagua');
      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.widgetWithText(FilledButton, sw.inspSignOff),
        ),
      );
      await tester.pumpAndSettle();
      expect(service.signOffs, ['Nimekagua']);
    });

    testWidgets('a signed-off inspection shows who signed and their note as '
        'written; nothing failed reads "none" in Kiswahili', (tester) async {
      kiswahili(tester);
      await seedInspection(
        status: 'signedOff',
        inspector: 'foreman-1',
        ok: 3,
        signedOffBy: 'Grace Achieng',
        signOffNote: 'Reviewed — all good',
      );
      await tester.pumpWidget(page(_FakeService(firestore)));
      await tester.pumpAndSettle();

      expect(find.text(sw.inspSignedOffBy('Grace Achieng')), findsOneWidget);
      await tester.tap(find.text('Daily site inspection'));
      await tester.pumpAndSettle();
      expect(find.text('Reviewed — all good'), findsOneWidget);
      expect(find.text(sw.inspNoDeficiencies), findsOneWidget);
      expect(find.text(sw.inspSignOff), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the inspector cannot sign off their own inspection', (
      tester,
    ) async {
      kiswahili(tester);
      await seedInspection(status: 'submitted', inspector: 'manager-1');
      await tester.pumpWidget(page(_FakeService(firestore)));
      await tester.pumpAndSettle();

      expect(find.text(sw.inspectionStatusSubmitted), findsWidgets);
      expect(find.text(sw.inspReviewSignOff), findsNothing);
    });

    testWidgets('a Foreman sees only their own sites, with their work in '
        'progress, and no Deficiency Log', (tester) async {
      kiswahili(tester);
      await seedInspection(
        id: 'mine',
        inspector: 'manager-1',
        templateName: 'On my site',
      );
      await seedInspection(
        id: 'other',
        status: 'submitted',
        siteId: 'site-2',
        templateName: 'On another site',
      );
      await tester.pumpWidget(
        page(_FakeService(firestore), role: AppRole.foreman),
      );
      await tester.pumpAndSettle();

      expect(find.text(sw.inspYourInProgress), findsOneWidget);
      expect(find.text('On my site'), findsOneWidget);
      expect(find.text(sw.inspContinue), findsOneWidget);
      expect(find.text(sw.inspAnswered(0, 3)), findsOneWidget);
      expect(find.text('On another site'), findsNothing);
      expect(find.text(sw.inspDeficiencyLog), findsNothing);
      expect(find.text(sw.inspReviewSignOff), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the Safety Officer can start their own inspection and '
        'sign off a Foreman\'s', (tester) async {
      kiswahili(tester);
      await seedInspection(status: 'submitted', inspector: 'foreman-1');
      await tester.pumpWidget(
        page(_FakeService(firestore), role: AppRole.safetyOfficer),
      );
      await tester.pumpAndSettle();

      expect(find.text('Daily site inspection'), findsWidgets);
      expect(find.text(sw.inspStartInspection), findsOneWidget);
      expect(find.text(sw.inspReviewSignOff), findsOneWidget);
      expect(find.text(sw.inspDeficiencyLog), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a Worker is refused in Kiswahili', (tester) async {
      kiswahili(tester);
      await tester.pumpWidget(
        page(_FakeService(firestore), role: AppRole.worker),
      );
      await tester.pumpAndSettle();

      expect(find.text(sw.inspUnavailable), findsOneWidget);
      expect(find.text(sw.inspStartInspection), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the empty state is in Kiswahili', (tester) async {
      kiswahili(tester);
      await tester.pumpWidget(page(_FakeService(firestore)));
      await tester.pumpAndSettle();

      expect(find.text(sw.inspNoneYet), findsOneWidget);
      expect(find.text(sw.inspPlanNote), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('starting: the site page is in Kiswahili and a refusal '
        'shows the Kiswahili permission message', (tester) async {
      kiswahili(tester);
      await firestore.doc('organizations/org/sites/site-1').set({
        'organizationId': 'org',
        'projectId': 'project-1',
        'name': 'Italian Embassy',
        'code': 'EMB',
        'status': 'active',
      });
      final service = _FakeService(firestore)
        ..startError = const PermissionDeniedException('Not allowed.');
      await tester.pumpWidget(page(service, role: AppRole.foreman));
      await tester.pumpAndSettle();

      await tester.tap(find.text(sw.inspStartInspection));
      await tester.pumpAndSettle();
      expect(find.text(sw.inspStartHeader), findsWidgets);
      expect(find.text(sw.inspStartSubtitle), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.tap(find.widgetWithText(FilledButton, sw.inspStart));
      await tester.pumpAndSettle();
      // The free-form builder opens in Kiswahili; the refusal happens on
      // create and shows the translated permission message.
      expect(find.text(sw.inspFreeformTitle), findsOneWidget);
      await tester.enterText(
        find.widgetWithText(TextField, sw.inspFreeformTitle),
        'Ukaguzi wa kiunzi',
      );
      await tester.enterText(
        find.widgetWithText(TextField, '${sw.inspSection} 1'),
        'Kiunzi',
      );
      await tester.enterText(
        find.byWidgetPredicate(
          (w) =>
              w is TextField &&
              (w.decoration?.labelText?.startsWith('Andika sehemu ndogo') ??
                  false),
        ),
        'Vifungo vimefungwa',
      );
      await tester.tap(find.text(sw.fdAddSubsection));
      await tester.pumpAndSettle();
      await tester.tap(find.text(sw.inspCreateFreeform));
      await tester.pumpAndSettle();
      expect(find.text(sw.errorPermissionDenied), findsOneWidget);
      expect(find.text('Not allowed.'), findsNothing);
    });
  });

  group('Deficiency Log in Kiswahili', () {
    Widget log() => app(
      DeficiencyLogScreen(
        organizationId: 'org',
        hazardRepository: HazardRepository(
          firestoreService: FirestoreService(firestore: firestore),
          organizationId: 'org',
        ),
        correctiveActionRepository: CorrectiveActionRepository(
          firestoreService: FirestoreService(firestore: firestore),
          organizationId: 'org',
        ),
        peopleDirectory: _People(),
        siteRepository: SiteRepository(
          firestoreService: FirestoreService(firestore: firestore),
          organizationId: 'org',
        ),
        printReport: ({required name, required build}) async {},
      ),
    );

    Future<void> seedDeficiency(
      String id,
      String description, {
      String status = 'reported',
      String? actionId,
    }) => firestore.doc('organizations/org/hazards/$id').set({
      'organizationId': 'org',
      'projectId': 'p',
      'siteId': 'site-1',
      'reportedByUid': 'fred',
      'category': 'workingAtHeight',
      'description': description,
      'status': status,
      'inspectionId': 'i1',
      'inspectionName': 'Daily site inspection',
      'correctiveActionId': actionId,
      'createdAt': Timestamp.fromDate(DateTime(2026, 12, 8)),
    });

    testWidgets('each line shows the plan\'s columns in Kiswahili with the '
        'linked corrective action\'s person and date', (tester) async {
      kiswahili(tester);
      await seedDeficiency('h1', 'Guardrail missing', actionId: 'ca-1');
      await seedDeficiency('h2', 'No drinking water');
      await firestore.doc('organizations/org/corrective_actions/ca-1').set({
        'organizationId': 'org',
        'projectId': 'p',
        'siteId': 'site-1',
        'hazardId': 'h1',
        'title': 'Fit guardrail',
        'description': 'Level 3 edge',
        'assignedTo': 'fred',
        'assignedBy': 'manager-1',
        'dueDate': Timestamp.fromDate(DateTime(2026, 12, 12)),
        'status': 'open',
        'evidenceRequired': false,
      });

      await tester.pumpWidget(log());
      await tester.pumpAndSettle();

      expect(find.text(sw.inspDeficiencyLog), findsWidgets);
      expect(find.text(sw.defOpenCount(2)), findsOneWidget);
      expect(find.text('Guardrail missing'), findsOneWidget);
      expect(find.text(sw.defIdentified('2026-12-08')), findsNWidgets(2));
      expect(find.text(sw.defResponsible('Fred Foreman')), findsOneWidget);
      expect(find.text(sw.defTargetDate('2026-12-12')), findsOneWidget);
      expect(find.text(sw.defResponsible(sw.defNotAssigned)), findsOneWidget);
      expect(find.text(sw.defResolved(sw.defNotYet)), findsNWidgets(2));
      expect(
        find.text(sw.hzFoundIn('Daily site inspection')),
        findsNWidgets(2),
      );
      expect(find.text(sw.progressBeingFixed), findsOneWidget);
      expect(find.text(sw.commonPrintPdf), findsOneWidget);
      expect(find.text('Identified: 2026-12-08'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the Open / All filter and the empty state are in '
        'Kiswahili', (tester) async {
      kiswahili(tester);
      await seedDeficiency('h1', 'Old finding', status: 'closed');

      await tester.pumpWidget(log());
      await tester.pumpAndSettle();
      expect(find.text(sw.defNone), findsOneWidget);
      expect(find.text(sw.defCorrectedCount(1)), findsOneWidget);

      await tester.tap(find.text(sw.hzFilterAll));
      await tester.pumpAndSettle();
      expect(find.text('Old finding'), findsOneWidget);
      expect(find.text(sw.progressClosed), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
