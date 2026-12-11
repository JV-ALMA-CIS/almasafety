import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:jva_safety/core/services/firestore_service.dart';
import 'package:jva_safety/features/activities/domain/activity.dart';
import 'package:jva_safety/features/organizations/domain/organization_record_status.dart';
import 'package:jva_safety/core/services/session_controller.dart';
import 'package:jva_safety/features/authentication/domain/account_status.dart';
import 'package:jva_safety/features/authentication/domain/app_role.dart';
import 'package:jva_safety/features/authentication/domain/membership.dart';
import 'package:jva_safety/features/authentication/domain/user_profile.dart';
import 'package:jva_safety/features/organizations/data/site_repository.dart';
import 'package:jva_safety/features/risk_assessments/data/risk_assessment_repository.dart';
import 'package:jva_safety/features/risk_assessments/data/risk_assessment_service.dart';
import 'package:jva_safety/features/risk_assessments/domain/aha_text.dart';
import 'package:jva_safety/features/risk_assessments/domain/risk_assessment.dart';
import 'package:jva_safety/features/risk_assessments/domain/standard_ahas.dart';
import 'package:jva_safety/features/risk_assessments/presentation/risk_assessment_editor_screen.dart';
import 'package:jva_safety/features/risk_assessments/presentation/risk_assessments_screen.dart';
import 'package:jva_safety/features/work_schedule/data/schedule_service.dart';
import 'package:jva_safety/features/work_schedule/domain/schedule_models.dart';

import '../../helpers/test_locale.dart';

class _Session extends SessionController {
  _Session(this.role);

  final AppRole role;

  @override
  UserProfile? get profile => const UserProfile(
    uid: 'me',
    name: 'Eston',
    email: 'e@example.com',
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

/// Records calls and writes what the real callables would into the fake
/// database.
class _FakeService extends RiskAssessmentService {
  _FakeService(this.firestore);

  final FakeFirebaseFirestore firestore;
  final saved = <AhaContent>[];
  final savedSiteIds = <String?>[];
  final savedActivityIds = <List<String>>[];
  final accepted = <String>[];
  final revised = <String>[];

  @override
  Future<String> save({
    required String organizationId,
    String? id,
    String? siteId,
    List<String> activityIds = const [],
    required AhaContent content,
  }) async {
    saved.add(content);
    savedActivityIds.add(activityIds);
    savedSiteIds.add(siteId);
    final newId = id ?? 'new-aha';
    await firestore.doc('organizations/org/risk_assessments/$newId').set({
      'organizationId': 'org',
      'siteId': siteId ?? 'site-1',
      'siteName': 'Rosslyn Ridge',
      'featureOfWork': content.featureOfWork,
      'steps': [for (final s in content.steps) s.toJson()],
      'equipment': content.equipment,
      'inspectionRequirements': content.inspectionRequirements,
      'trainingRequirements': content.trainingRequirements,
      'status': 'draft',
      'revision': 1,
      'preparedByUid': 'me',
      'preparedByName': 'Eston',
    });
    return newId;
  }

  @override
  Future<void> accept({
    required String organizationId,
    required String id,
    String? corName,
    String? note,
  }) async => accepted.add('$id|$corName');

  @override
  Future<String> revise({
    required String organizationId,
    required String id,
  }) async {
    revised.add(id);
    await firestore.doc('organizations/org/risk_assessments/rev-2').set({
      'organizationId': 'org',
      'siteId': 'site-1',
      'featureOfWork': 'Removals (revised)',
      'status': 'draft',
      'revision': 2,
      'previousId': id,
      'preparedByUid': 'me',
    });
    return 'rev-2';
  }
}

class _FakeScheduleService extends ScheduleService {
  List<ProjectPlanCatalogue> response = const [];

  @override
  Future<List<ProjectPlanCatalogue>> projectPlanCatalogues(
    String organizationId,
  ) async => response;
}

Activity _activity(String id, String name) => Activity(
  id: id,
  organizationId: 'org',
  projectId: 'project-1',
  siteId: 'site-1',
  name: name,
  code: name.substring(0, 3).toUpperCase(),
  status: OrganizationRecordStatus.active,
);

Future<List<Activity>> _loadActivities(String org, String site) async => [
  _activity('roofing', 'Roofing'),
  _activity('painting', 'Painting'),
];

void main() {
  late FakeFirebaseFirestore firestore;
  late RiskAssessmentRepository repository;
  late SiteRepository siteRepository;
  late _FakeService service;
  late _FakeScheduleService scheduleService;

  setUp(() async {
    firestore = FakeFirebaseFirestore();
    final firestoreService = FirestoreService(firestore: firestore);
    repository = RiskAssessmentRepository(
      firestoreService: firestoreService,
      organizationId: 'org',
    );
    siteRepository = SiteRepository(
      firestoreService: firestoreService,
      organizationId: 'org',
    );
    service = _FakeService(firestore);
    scheduleService = _FakeScheduleService();
    await firestore.doc('organizations/org/sites/site-1').set({
      'organizationId': 'org',
      'projectId': 'project-1',
      'name': 'Rosslyn Ridge',
      'code': 'RR',
      'status': 'active',
    });
  });

  void tall(WidgetTester tester) {
    tester.view.physicalSize = const Size(900, 4000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
  }

  Future<void> seed(
    String id, {
    String status = 'accepted',
    String siteId = 'site-1',
    String preparedBy = 'giuseppe',
    String feature = 'Removals',
    List<String> training = const ['Fall protection'],
  }) {
    return firestore.doc('organizations/org/risk_assessments/$id').set({
      'organizationId': 'org',
      'siteId': siteId,
      'siteName': 'Rosslyn Ridge',
      'featureOfWork': feature,
      'steps': [
        {
          'id': 's1',
          'step': 'Remove roof sheets',
          'hazards': ['Falls from the roof edge'],
          'controls': ['Harness tied off'],
        },
      ],
      'equipment': ['Scaffold'],
      'inspectionRequirements': ['Scaffold inspected daily'],
      'trainingRequirements': training,
      'status': status,
      'revision': 1,
      'preparedByUid': preparedBy,
      'preparedByName': preparedBy == 'me' ? 'Eston' : 'Giuseppe',
    });
  }

  Widget page(AppRole role) => ChangeNotifierProvider<SessionController>(
    create: (_) => _Session(role),
    child: MaterialApp(
      locale: TestLocale.locale,
      supportedLocales: TestLocale.supported,
      localizationsDelegates: TestLocale.delegates,
      builder: TestLocale.builder,
      home: Scaffold(
        body: RiskAssessmentsScreen(
          repository: repository,
          service: service,
          scheduleService: scheduleService,
          siteRepository: siteRepository,
          loadActivities: _loadActivities,
        ),
      ),
    ),
  );

  group('content', () {
    test('both standard drafts are complete enough to be accepted', () {
      expect(
        standardAhas.map((a) => a.content.featureOfWork),
        containsAll(['Removals', 'Roof construction', 'Scaffolding']),
      );
      for (final draft in standardAhas) {
        final aha = draft.content;
        expect(aha.missingForAcceptance, isEmpty, reason: aha.featureOfWork);
      }
    });

    test('lists are typed one per line; blank lines are ignored', () {
      expect(splitLines(' Scaffold \n\n  Harness\n'), ['Scaffold', 'Harness']);
    });
  });

  group('the list', () {
    test('parses the nested current-plan catalogue by project and site', () {
      final project = ProjectPlanCatalogue.fromMap({
        'projectId': 'project-1',
        'projectName': 'SYNTHETIC Contract',
        'siteId': 'site-1',
        'siteName': 'SYNTHETIC Site',
        'baseline': {
          'planId': 'plan-1',
          'versionId': 'version-3',
          'versionNumber': 3,
        },
        'activities': [
          {
            'activityItemId': 'activity-1',
            'name': 'SYNTHETIC roof work',
            'blockMessages': [],
            'requirements': {
              'ahas': [
                {'id': 'aha-1', 'title': 'SYNTHETIC roof AHA'},
              ],
              'hazards': [
                {
                  'id': 'hazard-1',
                  'ahaId': 'aha-1',
                  'description': 'SYNTHETIC fall',
                },
              ],
              'controls': [
                {
                  'id': 'control-1',
                  'hazardId': 'hazard-1',
                  'description': 'SYNTHETIC harness',
                },
              ],
            },
          },
        ],
      });

      expect(project.hasPublishedBaseline, isTrue);
      expect(project.versionNumber, 3);
      expect(
        project.activities.single.requirements.ahaItems.single.title,
        'SYNTHETIC roof AHA',
      );
      expect(
        project.activities.single.requirements.hazardItems.single.ahaItemId,
        'aha-1',
      );
      expect(
        project.activities.single.requirements.controlItems.single.hazardItemId,
        'hazard-1',
      );
    });

    testWidgets('a site\'s AHA comes from its Safety Plan: no manual '
        'preparation for any role, earlier records still readable', (
      tester,
    ) async {
      tall(tester);
      await seed('a1');
      for (final role in [AppRole.siteManager, AppRole.admin]) {
        await tester.pumpWidget(page(role));
        await tester.pumpAndSettle();
        if (find.text('Removals').evaluate().isEmpty) {
          await tester.tap(
            find.textContaining('archived standalone AHA record'),
          );
          await tester.pumpAndSettle();
        }
        expect(find.text('Removals'), findsOneWidget);
        expect(find.text('Prepare AHA'), findsNothing);
        expect(find.byKey(const ValueKey('open-safety-plans')), findsOneWidget);
        expect(find.textContaining('kept for the record'), findsOneWidget);
      }
    });

    testWidgets('a Worker sees only accepted AHAs for their own sites', (
      tester,
    ) async {
      tall(tester);
      await seed('a1');
      await seed('a2', status: 'draft', feature: 'Draft one');
      await seed('a3', siteId: 'site-2', feature: 'Other site');
      await tester.pumpWidget(page(AppRole.worker));
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('archived standalone AHA record'));
      await tester.pumpAndSettle();

      expect(find.text('Removals'), findsOneWidget);
      expect(find.text('Draft one'), findsNothing);
      expect(find.text('Other site'), findsNothing);
      expect(find.text('Prepare AHA'), findsNothing);
    });

    testWidgets('current Safety Plan AHAs, hazards and controls are shown '
        'under separate project folders', (tester) async {
      tall(tester);
      scheduleService.response = [
        ProjectPlanCatalogue(
          projectId: 'project-1',
          projectName: 'SYNTHETIC Roof Contract',
          siteId: 'site-1',
          siteName: 'SYNTHETIC Roof Site',
          planId: 'plan-1',
          versionId: 'version-3',
          versionNumber: 3,
          activities: const [
            CatalogueActivity(
              activityItemId: 'activity-1',
              name: 'SYNTHETIC install roof sheets',
              blockMessages: [],
              requirements: ActivityRequirements(
                workPackageName: 'SYNTHETIC roofing',
                ahaItems: [
                  ActivityAha(id: 'aha-1', title: 'SYNTHETIC roof AHA'),
                ],
                hazardItems: [
                  ActivityPlanHazard(
                    id: 'hazard-1',
                    ahaItemId: 'aha-1',
                    description: 'SYNTHETIC fall from roof',
                    riskRating: 'High',
                  ),
                ],
                controlItems: [
                  ActivityPlanControl(
                    id: 'control-1',
                    hazardItemId: 'hazard-1',
                    description: 'SYNTHETIC harness tied off',
                    controlType: 'ppe',
                  ),
                ],
              ),
            ),
          ],
        ),
        const ProjectPlanCatalogue(
          projectId: 'project-2',
          projectName: 'SYNTHETIC Concrete Contract',
          siteId: 'site-2',
          siteName: 'SYNTHETIC Concrete Site',
          planId: 'plan-2',
          versionId: 'version-1',
          versionNumber: 1,
        ),
      ];

      await tester.pumpWidget(page(AppRole.worker));
      await tester.pumpAndSettle();

      expect(find.text('SYNTHETIC Roof Contract'), findsOneWidget);
      expect(find.text('SYNTHETIC Concrete Contract'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('plan-project-project-1')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('plan-site-site-1')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('plan-activity-activity-1')));
      await tester.pumpAndSettle();

      expect(find.text('AHA: SYNTHETIC roof AHA'), findsOneWidget);
      expect(find.text('Hazard: SYNTHETIC fall from roof'), findsOneWidget);
      expect(find.text('Control: SYNTHETIC harness tied off'), findsOneWidget);
    });

    testWidgets('a Safety Officer (Phase 2) sees every AHA — drafts and '
        'other sites — but cannot prepare one', (tester) async {
      tall(tester);
      await seed('a2', status: 'draft', feature: 'Draft one');
      await seed('a3', siteId: 'site-2', feature: 'Other site');
      await tester.pumpWidget(page(AppRole.safetyOfficer));
      await tester.pumpAndSettle();
      expect(find.text('Draft one'), findsOneWidget);
      await tester.tap(find.textContaining('archived standalone AHA record'));
      await tester.pumpAndSettle();
      expect(find.text('Other site'), findsOneWidget);
      expect(find.text('Prepare AHA'), findsNothing);
    });
  });

  group('the AHA', () {
    Future<void> open(WidgetTester tester, AppRole role) async {
      tall(tester);
      await tester.pumpWidget(page(role));
      await tester.pumpAndSettle();
      if (find.text('Removals').evaluate().isEmpty) {
        await tester.tap(find.textContaining('archived standalone AHA record'));
        await tester.pumpAndSettle();
      }
      await tester.tap(find.text('Removals'));
      await tester.pumpAndSettle();
    }

    FilledButton acceptButton(WidgetTester tester) =>
        tester.widget(find.widgetWithText(FilledButton, 'Accept'));

    testWidgets("a Site Manager opening another manager's draft is offered "
        'no Accept, Edit or Revise', (tester) async {
      await seed('a1', status: 'draft', preparedBy: 'other');
      await open(tester, AppRole.siteManager);
      expect(find.widgetWithText(FilledButton, 'Accept'), findsNothing);
      expect(find.text('Revise'), findsNothing);
      expect(find.text('Edit'), findsNothing);
      expect(() => acceptButton(tester), throwsA(isA<StateError>()));
    });

    testWidgets('shows each step with its hazards and controls', (
      tester,
    ) async {
      await seed('a1');
      await open(tester, AppRole.worker);
      expect(find.text('Remove roof sheets'), findsOneWidget);
      expect(find.text('Falls from the roof edge'), findsOneWidget);
      expect(find.text('Harness tied off'), findsOneWidget);
      expect(find.text('Start a revision'), findsNothing);
    });
  });

  group('other sites and activities', () {
    test('per activity: only the activities worked today need an AHA', () {
      RiskAssessment aha(String id, List<String> activities) =>
          RiskAssessment.fromMap(id, {
            'siteId': 'site-1',
            'status': 'accepted',
            'featureOfWork': id,
            'activityIds': activities,
          });
      final roof = aha('roof', ['roofing']);
      final paint = aha('paint', ['painting']);
      final site = aha('site', []);

      expect(
        activitiesNeedingAha(
          siteAhas: [roof],
          activityIds: ['painting'],
          coveredIds: [],
        ),
        isEmpty,
      );
      expect(
        activitiesNeedingAha(
          siteAhas: [roof, paint],
          activityIds: ['roofing', 'painting'],
          coveredIds: ['roof'],
        ),
        ['painting'],
      );
      expect(
        activitiesNeedingAha(
          siteAhas: [roof, site],
          activityIds: ['roofing', 'painting'],
          coveredIds: ['site'],
        ),
        isEmpty,
      );
    });
  });

  group('pasting an AHA', () {
    test('steps, their hazards and controls, and the three lists', () {
      final parsed = parseAhaText(
        'Feature of work: Interior painting\n'
        'Activity: Painting the residence\n'
        '1. Erect scaffold\n'
        'Hazards:\n'
        '- Falls from height\n'
        '• Scaffold collapse\n'
        'Controls: Guardrails on open sides\n'
        '- Inspected before each shift\n'
        '\n'
        'Step 2: Paint walls\n'
        'and ceilings\n'
        'Potential hazards:\n'
        '- Paint fumes\n'
        'Recommended controls:\n'
        '- Ventilation\n'
        'Equipment to be used:\n'
        '- Scaffold\n'
        '- Rollers and brushes\n'
        'Inspection requirements:\n'
        '- Scaffold tagged daily\n'
        'Training requirements:\n'
        '- Working at height\n',
      );
      expect(parsed.featureOfWork, 'Interior painting');
      expect(parsed.activity, 'Painting the residence');
      expect(parsed.steps.map((s) => s.step), [
        'Erect scaffold',
        'Paint walls and ceilings',
      ]);
      expect(parsed.steps.first.hazards, [
        'Falls from height',
        'Scaffold collapse',
      ]);
      expect(parsed.steps.first.controls, [
        'Guardrails on open sides',
        'Inspected before each shift',
      ]);
      expect(parsed.steps.last.hazards, ['Paint fumes']);
      expect(parsed.steps.last.controls, ['Ventilation']);
      expect(parsed.equipment, ['Scaffold', 'Rollers and brushes']);
      expect(parsed.inspectionRequirements, ['Scaffold tagged daily']);
      expect(parsed.trainingRequirements, ['Working at height']);
    });

    test('a plain list with no headings becomes the steps', () {
      final parsed = parseAhaText('Set up\nDo the work\nClean up');
      expect(parsed.steps.map((s) => s.step), [
        'Set up',
        'Do the work',
        'Clean up',
      ]);
    });
  });

  group('in Kiswahili at 320px with larger text', () {
    final sw = TestLocale.sw;

    testWidgets('a Safety Officer sees the list, drafts and archived records '
        'translated; recorded content and statuses are unchanged', (
      tester,
    ) async {
      TestLocale.use(const Locale('sw'), scale: 1.3);
      TestLocale.narrowPhone(tester, height: 4000);
      await seed('a1');
      await seed('a2', status: 'draft', feature: 'Draft one');
      await seed('a3', siteId: 'site-2', feature: 'Other site');
      await tester.pumpWidget(page(AppRole.safetyOfficer));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text(sw.raTitle), findsOneWidget);
      expect(find.text(sw.raDrafts(1)), findsOneWidget);
      expect(find.text(sw.raDraftsSection), findsOneWidget);
      expect(find.text(sw.riskStatusDraft), findsOneWidget);
      expect(find.text(sw.raOpenSafetyPlans), findsOneWidget);
      expect(find.text(sw.raNoRequirements), findsOneWidget);
      expect(find.text('Draft one'), findsOneWidget);
      expect(find.text('Prepare AHA'), findsNothing);

      await tester.tap(find.text(sw.raShowArchived(2)));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text(sw.raArchivedNote), findsOneWidget);
      expect(find.text(sw.riskStatusAccepted), findsNWidgets(2));
      expect(find.text(sw.raSteps(1)), findsNothing);
      expect(find.text('${sw.raSteps(1)} · ${sw.raHazards(1)}'), findsWidgets);
      expect(find.text(sw.raPreparedBy('Giuseppe')), findsWidgets);
      expect(find.text('Other site'), findsOneWidget);

      final stored = await firestore
          .doc('organizations/org/risk_assessments/a2')
          .get();
      expect(stored.data()!['status'], 'draft');
      expect(stored.data()!['featureOfWork'], 'Draft one');
    });

    testWidgets('a Worker reads the published plan requirements', (
      tester,
    ) async {
      TestLocale.use(const Locale('sw'), scale: 1.3);
      TestLocale.narrowPhone(tester, height: 4000);
      scheduleService.response = [
        const ProjectPlanCatalogue(
          projectId: 'project-1',
          projectName: 'SYNTHETIC Roof Contract',
          siteId: 'site-1',
          siteName: 'SYNTHETIC Roof Site',
          planId: 'plan-1',
          versionId: 'version-3',
          versionNumber: 3,
          activities: [
            CatalogueActivity(
              activityItemId: 'activity-1',
              name: 'SYNTHETIC install roof sheets',
              blockMessages: [],
              requirements: ActivityRequirements(
                ppe: ['Harness'],
                ahaItems: [
                  ActivityAha(id: 'aha-1', title: 'SYNTHETIC roof AHA'),
                ],
                hazardItems: [
                  ActivityPlanHazard(
                    id: 'hazard-1',
                    ahaItemId: 'aha-1',
                    description: 'SYNTHETIC fall from roof',
                    riskRating: 'High',
                  ),
                ],
                controlItems: [
                  ActivityPlanControl(
                    id: 'control-1',
                    hazardItemId: 'hazard-1',
                    description: 'SYNTHETIC harness tied off',
                    controlType: 'ppe',
                  ),
                ],
              ),
            ),
          ],
        ),
      ];
      await tester.pumpWidget(page(AppRole.worker));
      await tester.pumpAndSettle();
      expect(find.text(sw.raRequirementsTitle), findsOneWidget);
      expect(find.text(sw.raProjectSummary(1, 1)), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('plan-project-project-1')));
      await tester.pumpAndSettle();
      expect(find.text(sw.raPlanVersion('3', 1)), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('plan-site-site-1')));
      await tester.pumpAndSettle();
      expect(find.text(sw.raActivityRequirements), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('plan-activity-activity-1')));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text(sw.raRequiredPpe), findsOneWidget);
      expect(find.text(sw.raAha('SYNTHETIC roof AHA')), findsOneWidget);
      expect(
        find.text(sw.raHazard('SYNTHETIC fall from roof')),
        findsOneWidget,
      );
      // The stored rating is shown as recorded.
      expect(find.text(sw.raRiskRating('High')), findsOneWidget);
      expect(
        find.text(sw.raControl('SYNTHETIC harness tied off')),
        findsOneWidget,
      );
      expect(find.text(sw.raControlType(sw.controlTypePpe)), findsOneWidget);
    });

    testWidgets('a Worker opens an AHA: details translated, steps as '
        'recorded', (tester) async {
      TestLocale.use(const Locale('sw'), scale: 1.3);
      TestLocale.narrowPhone(tester, height: 4000);
      await seed('a1');
      await tester.pumpWidget(page(AppRole.worker));
      await tester.pumpAndSettle();
      await tester.tap(find.text(sw.raShowArchived(1)));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Removals'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text(sw.raEyebrow.toUpperCase()), findsOneWidget);
      expect(find.text(sw.riskStatusAccepted), findsOneWidget);
      expect(find.text(sw.raRevision(1)), findsOneWidget);
      expect(find.text(sw.commonPrintPdf), findsOneWidget);
      expect(find.text(sw.raSite('Rosslyn Ridge')), findsOneWidget);
      expect(find.text(sw.raCoversAll), findsOneWidget);
      expect(find.text(sw.raPrincipalSteps), findsOneWidget);
      expect(find.text(sw.raHazardsLabel), findsOneWidget);
      expect(find.text(sw.raControlsLabel), findsOneWidget);
      expect(find.text(sw.raEquipment), findsOneWidget);
      expect(find.text(sw.raPreparedAccepted), findsOneWidget);
      expect(find.text(sw.raNotAccepted), findsOneWidget);
      expect(find.text('Remove roof sheets'), findsOneWidget);
      expect(find.text('Falls from the roof edge'), findsOneWidget);
      expect(find.text('Harness tied off'), findsOneWidget);
    });
  });
}
