import 'package:cloud_functions/cloud_functions.dart';
// P6 — the Admin's review of Gemini proposals. SYNTHETIC data only; the
// service is a local fake (nothing reaches any server or provider).
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import '../../helpers/test_locale.dart';
import 'package:jva_safety/core/errors/app_exception.dart';
import 'package:jva_safety/features/safety_plans/data/safety_plan_service.dart';
import 'package:jva_safety/features/safety_plans/domain/ai_extraction_models.dart';
import 'package:jva_safety/features/safety_plans/domain/safety_plan_models.dart';
import 'package:jva_safety/features/safety_plans/presentation/ai_extraction_panel.dart';

class _FakeService extends SafetyPlanService {
  _FakeService(this.data);

  Map<Object?, Object?> data;
  final calls = <String>[];
  final adopted = <Map<String, Object?>>[];
  final rejected = <Map<String, Object?>>[];

  /// What the next adopt-all returns (partial success by default: none).
  int adoptAllSkipped = 0;

  /// The server hands over only when the draft has its site.
  bool siteMissing = false;
  List<({String proposalId, String? reason})> adoptAllSkippedDetails = const [];

  @override
  Future<AiExtractionState> aiExtraction(
    String org,
    String plan,
    String version,
  ) async => AiExtractionState.fromMap(data);

  @override
  Future<void> runAiExtraction(
    String org,
    String plan,
    String version, {
    required String? region,
    String? requestId,
  }) async => calls.add('run:$region');

  @override
  Future<
    ({
      int adopted,
      int skipped,
      String? firstReason,
      List<({String proposalId, String? reason})> skippedDetails,
      bool submitted,
    })
  >
  adoptAllAiProposals(
    String org,
    String plan,
    String version, {
    String? type,
    bool submit = false,
  }) async {
    calls.add(type == null ? 'adoptAll' : 'adoptAll:$type');
    if (submit && !siteMissing) calls.add('submit');
    if (adoptAllSkipped == 0) {
      // Simulate the server: adopted proposals leave the undecided set,
      // so the panel's reload sees exactly what submission requires.
      final proposals = (data['proposals'] as List?)
          ?.cast<Map<Object?, Object?>>();
      if (proposals != null) {
        for (final p in proposals) {
          if (p['kind'] == 'item') p['status'] = 'adopted';
        }
      }
    }
    return (
      adopted: 2,
      skipped: adoptAllSkipped,
      firstReason: adoptAllSkippedDetails.isEmpty
          ? null
          : adoptAllSkippedDetails.first.reason,
      skippedDetails: adoptAllSkippedDetails,
      submitted: submit && !siteMissing,
    );
  }

  @override
  Future<void> submitForReview(String org, String plan, String version) async =>
      calls.add('submit');

  @override
  Future<void> adoptAiProposal({
    required String organizationId,
    required String planId,
    required String versionId,
    required String proposalId,
    Map<String, String>? fields,
    String? sourceText,
    String? parentItemId,
  }) async => adopted.add({
    'proposalId': proposalId,
    'fields': fields,
    'sourceText': sourceText,
    'parentItemId': parentItemId,
  });

  @override
  Future<void> rejectAiProposal({
    required String organizationId,
    required String planId,
    required String versionId,
    required String proposalId,
    String? reason,
  }) async => rejected.add({'proposalId': proposalId, 'reason': reason});

  final deferred = <Map<String, Object?>>[];

  @override
  Future<void> deferAiProposal({
    required String organizationId,
    required String planId,
    required String versionId,
    required String proposalId,
    required String reason,
  }) async => deferred.add({'proposalId': proposalId, 'reason': reason});
}

Map<Object?, Object?> _proposal(
  String id,
  String type,
  Map<String, String> fields, {
  String status = 'proposed',
  String? parent,
  List<Map<String, String>> flags = const [],
  int order = 0,
}) => {
  'proposalId': id,
  'runId': 'run-1',
  'kind': 'item',
  'type': type,
  'fields': fields,
  'sourceText': 'SYNTHETIC quoted ${fields.values.first}',
  'citation': {
    'documentRevisionId': 'r-1',
    'documentTitle': 'SYNTHETIC Safety Plan',
    'page': 5,
    'section': 'Annex B',
  },
  'flags': flags,
  'status': status,
  'parentProposalId': ?parent,
  'order': order,
};

Map<Object?, Object?> _state({
  bool enabled = true,
  List<Map<Object?, Object?>> proposals = const [],
}) => {
  'runRegion': 'europe-west4',
  'gate': {
    'enabled': enabled,
    'reason': enabled ? null : 'gatesNotCleared',
    'message': enabled
        ? null
        : 'Gemini extraction is switched off until the security (G6) and '
              'data-protection (G7) gates are cleared.',
  },
  'runs': [
    {
      'runId': 'run-1',
      'status': 'completed',
      'model': 'gemini-test-001',
      'documents': [
        {'title': 'SYNTHETIC Safety Plan'},
      ],
      'skippedDocuments': [
        {
          'title': 'SYNTHETIC AHA register',
          'reason': 'unsupportedType',
          'note': 'DOCX cannot be read by Gemini; transcribe it manually.',
        },
      ],
      'counts': {'items': 3, 'findings': 0, 'flagged': 1},
      'dropped': [
        {'reason': 'has no valid page number'},
      ],
    },
  ],
  'proposals': proposals,
};

const _aha = PlanItem(
  id: 'item-aha',
  type: PlanItemType.aha,
  fields: {'title': 'SYNTHETIC AHA-07'},
  sourceText: 'SYNTHETIC AHA-07',
  citations: [PlanCitation(documentRevisionId: 'r-1', page: 5)],
  isActive: true,
  verificationStatus: 'unverified',
);
const _site = PlanItem(
  id: 'item-site',
  type: PlanItemType.site,
  fields: {'title': 'SYNTHETIC site'},
  sourceText: 'SYNTHETIC site',
  citations: [],
  isActive: true,
  verificationStatus: 'unverified',
);

Future<_FakeService> _pump(
  WidgetTester tester,
  Map<Object?, Object?> data, {
  bool editable = true,
  bool canRunExtraction = true,
  bool canSubmit = true,
  List<PlanItem> items = const [_aha],
  bool autoStart = false,
  Size size = const Size(1200, 4000),
  double devicePixelRatio = 1,
}) async {
  final service = _FakeService(data);
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = devicePixelRatio;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      locale: TestLocale.locale,
      supportedLocales: TestLocale.supported,
      localizationsDelegates: TestLocale.delegates,
      builder: TestLocale.builder,
      home: Scaffold(
        body: SingleChildScrollView(
          child: AiExtractionPanel(
            organizationId: 'org',
            planId: 'plan',
            versionId: 'v',
            editable: editable,
            canRunExtraction: canRunExtraction,
            canSubmit: canSubmit,
            items: items,
            service: service,
            autoStart: autoStart,
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return service;
}

Future<void> _expandType(WidgetTester tester, String type) async {
  final group = find.byKey(ValueKey('proposal-type-$type'));
  await tester.ensureVisible(group);
  await tester.tap(group);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('proposal columns render without type errors at phone width', (
    tester,
  ) async {
    final service = await _pump(
      tester,
      _state(
        proposals: [
          _proposal('p-activity', 'activity', {'name': 'SYNTHETIC roof work'}),
          _proposal('p-aha', 'aha', {
            'title': 'SYNTHETIC roof AHA',
          }, parent: 'p-activity'),
        ],
      ),
      size: const Size(562, 1200),
      devicePixelRatio: 1.5,
    );

    expect(find.text('Safety Plan'), findsOneWidget);
    expect(find.byKey(const ValueKey('aha-proposals-column')), findsOneWidget);
    await _expandType(tester, 'activity');
    await _expandType(tester, 'aha');
    expect(find.text('Activity: SYNTHETIC roof work'), findsOneWidget);
    expect(find.text('AHA: SYNTHETIC roof AHA'), findsOneWidget);
    await tester.drag(
      find.byType(SingleChildScrollView),
      const Offset(0, -1800),
    );
    await tester.pumpAndSettle();
    await tester.drag(
      find.byType(SingleChildScrollView),
      const Offset(0, 1800),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(service.calls, isEmpty);
  });

  testWidgets('proposal expansion state is isolated from a scrolled version '
      'list at phone width', (tester) async {
    final service = _FakeService(
      _state(
        proposals: [
          _proposal('p-site', 'site', {'name': 'SYNTHETIC site'}),
          _proposal('p-hazard', 'hazard', {
            'description': 'SYNTHETIC fall hazard',
          }),
        ],
      ),
    );
    tester.view.physicalSize = const Size(562, 1200);
    tester.view.devicePixelRatio = 1.5;
    addTearDown(tester.view.reset);
    final bucket = PageStorageBucket();
    const versionStorageKey = PageStorageKey<String>('plan-version-test');
    await tester.pumpWidget(
      MaterialApp(
        home: PageStorage(
          bucket: bucket,
          child: Builder(
            builder: (context) {
              bucket.writeState(
                context,
                374.66666666666663,
                identifier: versionStorageKey,
              );
              return Scaffold(
                body: SingleChildScrollView(
                  key: versionStorageKey,
                  child: Column(
                    children: [
                      const SizedBox(height: 1000),
                      AiExtractionPanel(
                        organizationId: 'org',
                        planId: 'plan',
                        versionId: 'v',
                        editable: true,
                        items: const [_aha],
                        service: service,
                      ),
                      const SizedBox(height: 1000),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('proposal-type-site')), findsOneWidget);
    expect(find.byKey(const ValueKey('proposal-type-hazard')), findsOneWidget);
    expect(tester.takeException(), isNull);

    final scrollView = find.byType(SingleChildScrollView);
    await tester.drag(scrollView, const Offset(0, -1100));
    await tester.pumpAndSettle();
    await tester.drag(scrollView, const Offset(0, 1100));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('Adopt All Eligible adopts and hands off without another step', (
    tester,
  ) async {
    final service = await _pump(
      tester,
      _state(
        proposals: [
          _proposal('p-wp', 'workPackage', {'name': 'SYNTHETIC Roof works'}),
          _proposal('p-act', 'activity', {'name': 'SYNTHETIC strip sheets'}),
        ],
      ),
      items: const [_site, _aha],
    );
    await tester.tap(find.byKey(const ValueKey('adopt-all')));
    await tester.pumpAndSettle();
    // The primary action adopts eligible proposals and immediately hands
    // the package to the Safety Officer; unresolved items remain separate.
    expect(service.calls, ['adoptAll', 'submit']);
    expect(
      find.textContaining('sent the package to the Safety Officer'),
      findsOneWidget,
    );
  });

  testWidgets('Adopt All sends the package even with notes and unplaced '
      'items, and says they went with it', (tester) async {
    final service = await _pump(
      tester,
      _state(
        proposals: [
          _proposal('p-wp', 'workPackage', {'name': 'SYNTHETIC Roof works'}),
          {
            'proposalId': 'p-f',
            'runId': 'run-1',
            'kind': 'finding',
            'description': 'SYNTHETIC note',
            'citation': {'documentRevisionId': 'r-1', 'page': 4},
            'status': 'proposed',
          },
        ],
      ),
      items: const [_site],
    );
    service.adoptAllSkipped = 1;
    await tester.tap(find.byKey(const ValueKey('adopt-all')));
    await tester.pumpAndSettle();
    expect(service.calls, ['adoptAll', 'submit']);
    expect(find.textContaining('1 item(s) went with it'), findsOneWidget);
    expect(find.textContaining('1 advisory note(s) went'), findsOneWidget);
  });

  test('a long job that did not answer in time is not a network error', () {
    final late = FirebaseFunctionsException(
      message: 'x',
      code: 'deadline-exceeded',
    );
    expect(
      SafetyPlanService.mapError(late, longJob: true),
      isA<StillWorkingException>(),
    );
    expect(
      SafetyPlanService.mapError(late, longJob: false),
      isA<NetworkException>(),
    );
    // Longer than the nine minutes the server itself may take.
    expect(SafetyPlanService.longJob, greaterThan(const Duration(minutes: 9)));
  });

  testWidgets('Safety Officer triage: run is disabled and Adopt All does '
      'not attempt the Admin submit handoff', (tester) async {
    final service = await _pump(
      tester,
      _state(
        proposals: [
          _proposal('p-wp', 'workPackage', {'name': 'SYNTHETIC Roof works'}),
          _proposal('p-act', 'activity', {'name': 'SYNTHETIC strip sheets'}),
        ],
      ),
      items: const [_site, _aha],
      canRunExtraction: false,
      canSubmit: false,
    );
    final run = tester.widget<OutlinedButton>(
      find.byKey(const ValueKey('run-ai-extraction')),
    );
    expect(run.onPressed, isNull);
    await tester.tap(find.byKey(const ValueKey('adopt-all')));
    await tester.pumpAndSettle();
    expect(service.calls, ['adoptAll']);
  });

  testWidgets('AI findings are advisory notes: never bulk-adopted, never '
      'holding the Admin back, decided by the Safety Officer', (
    tester,
  ) async {
    await _pump(
      tester,
      _state(
        proposals: [
          {
            'proposalId': 'p-f',
            'runId': 'run-1',
            'kind': 'finding',
            'category': 'sourceInconsistency',
            'issueType': 'conflict',
            'description': 'SYNTHETIC plan says 2 m, AHA says 1.8 m',
            'citation': {
              'documentRevisionId': 'r-1',
              'documentTitle': 'SYNTHETIC Safety Plan',
              'page': 4,
            },
            'flags': const [],
            'status': 'proposed',
          },
        ],
      ),
      items: const [_site, _aha],
    );
    // Only findings remain: nothing to adopt in bulk and nothing blocking.
    expect(find.byKey(const ValueKey('adopt-all')), findsNothing);
    expect(find.textContaining('to decide'), findsNothing);
    expect(find.textContaining('do not hold you back'), findsOneWidget);
    await tester.tap(find.byKey(const PageStorageKey('finding-proposals')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Documents differ'), findsOneWidget);
    expect(
      find.text('The Safety Officer writes the decision on this note.'),
      findsOneWidget,
    );
    for (final gone in ['Adopt', 'Reject', 'Defer']) {
      expect(find.text(gone), findsNothing, reason: gone);
    }
  });

  testWidgets('after an upload, extraction starts by itself — once, in the '
      'pinned region', (tester) async {
    final service = await _pump(tester, _state(), autoStart: true);
    expect(service.calls, ['run:europe-west4']);
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();
    expect(service.calls, ['run:europe-west4']);
  });

  testWidgets('it does not start by itself when the gate is closed', (
    tester,
  ) async {
    final closed = await _pump(tester, _state(enabled: false), autoStart: true);
    expect(closed.calls, isEmpty);
  });

  testWidgets('it does not start a second run while one is going, and looks '
      'again until it finishes', (tester) async {
    final base = _state();
    final runningState = <Object?, Object?>{
      ...base,
      'runs': [
        {
          ...((base['runs']! as List).first as Map<Object?, Object?>),
          'status': 'running',
        },
      ],
    };
    final running = await _pump(tester, runningState, autoStart: true);
    expect(running.calls, isEmpty);
    expect(find.text('Extraction running…'), findsOneWidget);
    // A running extraction is looked at again until it finishes.
    running.data = _state();
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();
    expect(find.text('Run extraction again'), findsOneWidget);
  });

  testWidgets('with the G6/G7 gate closed it explains why and keeps the '
      'extraction action visibly disabled', (tester) async {
    await _pump(tester, _state(enabled: false));
    expect(find.textContaining('(G6)'), findsOneWidget);
    final extract = tester.widget<OutlinedButton>(
      find.byKey(const ValueKey('run-ai-extraction')),
    );
    expect(extract.onPressed, isNull);
    expect(find.text('switched off'), findsOneWidget);
  });

  testWidgets('with the gate open, a draft can be extracted', (tester) async {
    final service = await _pump(tester, _state());
    expect(find.byKey(const ValueKey('run-ai-extraction')), findsOneWidget);
    await tester.tap(find.text('Run extraction again'));
    await tester.pumpAndSettle();
    // P15: called in the pinned region the server reported.
    expect(service.calls, ['run:europe-west4']);
  });

  testWidgets('the run shows what was read, skipped and discarded', (
    tester,
  ) async {
    await _pump(tester, _state());
    expect(find.textContaining('Read: SYNTHETIC Safety Plan'), findsOneWidget);
    expect(
      find.textContaining('Not read: SYNTHETIC AHA register'),
      findsOneWidget,
    );
    expect(find.textContaining('1 answer(s) discarded'), findsOneWidget);
  });

  testWidgets('a proposal shows its source, citation and flags, marked as '
      'proposed by Gemini, and is adopted as proposed', (tester) async {
    final service = await _pump(
      tester,
      _state(
        proposals: [
          _proposal(
            'p-wp',
            'workPackage',
            {'name': 'SYNTHETIC Roof works'},
            flags: [
              {
                'type': 'notVerbatim',
                'note': 'Check it against the page.',
                'origin': 'validator',
              },
            ],
          ),
        ],
      ),
    );
    expect(
      find.byKey(const ValueKey('safety-plan-proposals-column')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('aha-proposals-column')), findsOneWidget);
    await _expandType(tester, 'workPackage');
    expect(find.text('Work package: SYNTHETIC Roof works'), findsOneWidget);
    expect(find.text('Proposed by Gemini'), findsOneWidget);
    expect(
      find.text('SYNTHETIC Safety Plan · page 5 · Annex B'),
      findsOneWidget,
    );
    expect(find.text('Not word-for-word'), findsOneWidget);
    expect(find.text('1 to decide'), findsOneWidget);
    await tester.tap(find.text('Adopt'));
    await tester.pumpAndSettle();
    expect(service.adopted, [
      {
        'proposalId': 'p-wp',
        'fields': null,
        'sourceText': null,
        'parentItemId': null,
      },
    ]);
  });

  testWidgets('separates activities from their AHA, hazard and control '
      'proposals', (tester) async {
    await _pump(
      tester,
      _state(
        proposals: [
          _proposal('p-activity', 'activity', {
            'name': 'SYNTHETIC install roof sheets',
          }),
          _proposal('p-aha', 'aha', {'title': 'SYNTHETIC roof AHA'}),
          _proposal('p-hazard', 'hazard', {
            'description': 'SYNTHETIC fall from roof',
          }),
          _proposal('p-control', 'control', {
            'description': 'SYNTHETIC harness',
          }),
        ],
      ),
    );

    expect(
      find.byKey(const ValueKey('proposal-type-activity')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('proposal-type-aha')), findsOneWidget);
    expect(find.byKey(const ValueKey('proposal-type-hazard')), findsOneWidget);
    expect(find.byKey(const ValueKey('proposal-type-control')), findsOneWidget);

    await _expandType(tester, 'activity');
    expect(
      find.text('Activity: SYNTHETIC install roof sheets'),
      findsOneWidget,
    );
    await _expandType(tester, 'aha');
    expect(find.text('AHA: SYNTHETIC roof AHA'), findsOneWidget);
    await _expandType(tester, 'hazard');
    expect(find.text('Hazard: SYNTHETIC fall from roof'), findsOneWidget);
    await _expandType(tester, 'control');
    expect(find.text('Control: SYNTHETIC harness'), findsOneWidget);
  });

  testWidgets('a hazard automatically uses its only active AHA parent', (
    tester,
  ) async {
    final service = await _pump(
      tester,
      _state(
        proposals: [
          _proposal('p-h', 'hazard', {
            'description': 'SYNTHETIC fall',
          }, parent: 'p-missing'),
        ],
      ),
    );
    await _expandType(tester, 'hazard');
    await tester.tap(find.text('Adopt'));
    await tester.pumpAndSettle();
    expect(find.text('Adopt: choose the aha'), findsNothing);
    expect(service.adopted.single['parentItemId'], 'item-aha');
    expect(service.adopted.single['fields'], isNull);
  });

  testWidgets('an AHA can be adopted for the whole site', (tester) async {
    final service = await _pump(
      tester,
      _state(
        proposals: [
          _proposal('p-aha', 'aha', {'title': 'SYNTHETIC site-wide AHA'}),
        ],
      ),
      items: const [
        PlanItem(
          id: 'item-site',
          type: PlanItemType.site,
          fields: {'name': 'SYNTHETIC site'},
          sourceText: 'SYNTHETIC site',
          citations: [],
          isActive: true,
          verificationStatus: 'verified',
        ),
        PlanItem(
          id: 'item-activity',
          type: PlanItemType.activity,
          parentItemId: 'item-work-package',
          fields: {'name': 'SYNTHETIC activity'},
          sourceText: 'SYNTHETIC activity',
          citations: [],
          isActive: true,
          verificationStatus: 'verified',
        ),
      ],
    );
    await _expandType(tester, 'aha');
    await tester.tap(find.text('Adopt'));
    await tester.pumpAndSettle();
    expect(find.text('Where does this AHA apply?'), findsOneWidget);
    await tester.tap(find.text('Site-wide — SYNTHETIC site'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Adopt'));
    await tester.pumpAndSettle();
    expect(service.adopted.single['parentItemId'], 'item-site');
  });

  testWidgets('Correct & adopt sends only real corrections', (tester) async {
    final service = await _pump(
      tester,
      _state(
        proposals: [
          _proposal('p-c', 'control', {
            'description': 'SYNTHETIC harness',
            'controlType': 'ppe',
          }, parent: 'p-h'),
          _proposal('p-h', 'hazard', {
            'description': 'SYNTHETIC fall',
          }, status: 'adopted'),
        ],
      ),
    );
    await _expandType(tester, 'control');
    await _expandType(tester, 'hazard');
    await tester.tap(find.text('Correct & adopt').first);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Adopt'));
    await tester.pumpAndSettle();
    expect(service.adopted.last['fields'], isNull);

    await tester.tap(find.text('Correct & adopt').first);
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextField, 'description'),
      'SYNTHETIC full body harness',
    );
    await tester.tap(find.text('procedure'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Adopt'));
    await tester.pumpAndSettle();
    expect(service.adopted.last['fields'], {
      'description': 'SYNTHETIC full body harness',
      'controlType': 'procedure',
    });
  });

  testWidgets('a proposal can be rejected with a reason', (tester) async {
    final service = await _pump(
      tester,
      _state(
        proposals: [
          _proposal('p-a', 'activity', {'name': 'SYNTHETIC ghost'}),
        ],
      ),
    );
    await _expandType(tester, 'activity');
    await tester.tap(find.text('Reject'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'SYNTHETIC not in source');
    await tester.tap(find.widgetWithText(FilledButton, 'Reject'));
    await tester.pumpAndSettle();
    expect(service.rejected, [
      {'proposalId': 'p-a', 'reason': 'SYNTHETIC not in source'},
    ]);
  });

  testWidgets('a proposal can be deferred with a reason', (tester) async {
    final service = await _pump(
      tester,
      _state(
        proposals: [
          _proposal('p-a', 'activity', {'name': 'SYNTHETIC check me'}),
        ],
      ),
    );
    await _expandType(tester, 'activity');
    await tester.tap(find.text('Defer'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'SYNTHETIC check page 4');
    await tester.pump();
    await tester.tap(find.widgetWithText(ElevatedButton, 'Defer'));
    await tester.pumpAndSettle();
    expect(service.deferred, [
      {'proposalId': 'p-a', 'reason': 'SYNTHETIC check page 4'},
    ]);
  });

  testWidgets('a deferred proposal shows why and can still be adopted or '
      'rejected', (tester) async {
    final deferred = _proposal('p-b', 'activity', {
      'name': 'SYNTHETIC later',
    }, status: 'deferred')..['deferReason'] = 'SYNTHETIC check page 4';
    await _pump(tester, _state(proposals: [deferred]));
    await _expandType(tester, 'activity');
    expect(find.text('Deferred: SYNTHETIC check page 4'), findsOneWidget);
    expect(find.text('Adopt'), findsOneWidget);
    expect(find.text('Reject'), findsOneWidget);
    expect(find.text('Defer'), findsNothing);
  });

  testWidgets('outside a draft nothing can be decided or run', (tester) async {
    await _pump(
      tester,
      _state(
        proposals: [
          _proposal('p-a', 'activity', {'name': 'SYNTHETIC activity'}),
          _proposal('p-b', 'activity', {
            'name': 'SYNTHETIC adopted',
          }, status: 'adopted'),
        ],
      ),
      editable: false,
    );
    await _expandType(tester, 'activity');
    expect(find.text('Extract'), findsNothing);
    expect(find.text('Adopt'), findsNothing);
    expect(find.text('Reject'), findsNothing);
    expect(find.text('adopted — unverified'), findsOneWidget);
  });

  test('a plan item adopted from a proposal is marked by its origin', () {
    final state = AiExtractionState.fromMap(
      _state(
        proposals: [
          _proposal(
            'p',
            'hazard',
            {'description': 'x'},
            flags: [
              {'type': 'parentUnresolved', 'note': 'n', 'origin': 'validator'},
            ],
          ),
        ],
      ),
    );
    expect(state.undecided, 1);
    expect(state.proposals.single.parentUnresolved, isTrue);
    expect(state.proposals.single.flags.single.label, 'Parent not identified');
    final id = SafetyPlanService.newRequestId();
    expect(RegExp(r'^[A-Za-z0-9_-]{8,64}$').hasMatch(id), isTrue);
  });

  test('P15: without a pinned region the service calls nothing', () async {
    await expectLater(
      SafetyPlanService().runAiExtraction('org', 'plan', 'v', region: null),
      throwsA(isA<DataException>()),
    );
    await expectLater(
      SafetyPlanService().runAiExtraction('org', 'plan', 'v', region: ''),
      throwsA(isA<DataException>()),
    );
    expect(
      AiExtractionState.fromMap({'runRegion': 'europe-west4'}).runRegion,
      'europe-west4',
    );
    expect(AiExtractionState.fromMap({}).runRegion, isNull);
  });

  testWidgets('AI-classification confirmations are informational: the run '
      'counts only genuine issues, and the confirmation badge still shows', (
    tester,
  ) async {
    await _pump(
      tester,
      _state(
        proposals: [
          _proposal(
            'p-ctl',
            'control',
            {'description': 'SYNTHETIC harness', 'controlType': 'ppe'},
            flags: [
              {
                'type': 'aiClassification',
                'note':
                    '"controlType: ppe" is the model\'s classification. '
                    'Confirm it.',
                'origin': 'validator',
              },
            ],
          ),
          _proposal(
            'p-wp',
            'workPackage',
            {'name': 'SYNTHETIC Roof works'},
            flags: [
              {
                'type': 'notVerbatim',
                'note': 'Check it against the page.',
                'origin': 'validator',
              },
            ],
          ),
        ],
      ),
    );
    // The stored run count uses the older meaning; the panel counts
    // genuinely-flagged proposals itself: exactly the notVerbatim one.
    expect(
      find.textContaining('1 proposal(s) have issues to check'),
      findsOneWidget,
    );
    await _expandType(tester, 'control');
    // The confirmation is still visible — as information, not an error.
    expect(find.text('AI classification'), findsOneWidget);
  });

  testWidgets('Adopt All without a site reports partial success and does '
      'NOT send the package', (tester) async {
    final service = await _pump(
      tester,
      _state(
        proposals: [
          _proposal('p-wp', 'workPackage', {'name': 'SYNTHETIC Roof works'}),
          _proposal(
            'p-site-a',
            'site',
            {'name': 'SYNTHETIC Site A'},
            order: 0,
            flags: [
              {
                'type': 'conflict',
                'note': 'SYNTHETIC titles differ.',
                'origin': 'model',
              },
            ],
          ),
          _proposal('p-site-b', 'site', {'name': 'SYNTHETIC Site B'}, order: 1),
          _proposal(
            'p-ctl',
            'control',
            {'description': 'SYNTHETIC orphan control'},
            flags: [
              {
                'type': 'parentUnresolved',
                'note': 'No hazard was identified for this control.',
                'origin': 'validator',
              },
            ],
          ),
        ],
      ),
      items: const [_site],
    );
    service.siteMissing = true;
    service.adoptAllSkipped = 2;
    service.adoptAllSkippedDetails = [
      (proposalId: 'p-site-a', reason: 'Several site proposals disagree.'),
      (proposalId: 'p-ctl', reason: 'No active parent can be determined.'),
    ];
    await tester.tap(find.byKey(const ValueKey('adopt-all')));
    await tester.pumpAndSettle();
    expect(service.calls, contains('adoptAll'));
    expect(service.calls, isNot(contains('submit')));
    expect(find.textContaining('Not submitted'), findsOneWidget);
    expect(find.textContaining('duplicate site proposal(s)'), findsOneWidget);
  });

  testWidgets('conflicting site proposals are never bulk-adoptable: '
      'Adopt All is disabled, and each card says a person must choose', (
    tester,
  ) async {
    await _pump(
      tester,
      _state(
        proposals: [
          _proposal(
            'p-site-a',
            'site',
            {'name': 'SYNTHETIC Site A'},
            order: 0,
            flags: [
              {
                'type': 'conflict',
                'note': 'SYNTHETIC titles differ.',
                'origin': 'model',
              },
            ],
          ),
          _proposal('p-site-b', 'site', {'name': 'SYNTHETIC Site B'}, order: 1),
          _proposal('p-wp', 'workPackage', {
            'name': 'SYNTHETIC Roof works',
          }, parent: 'p-site-a'),
          _proposal('p-ctl', 'control', {
            'description': 'SYNTHETIC orphaned control',
          }, flags: [
            {
              'type': 'parentUnresolved',
              'note': 'No hazard was identified for this control.',
              'origin': 'validator',
            },
          ], order: 2),
        ],
      ),
      items: const [],
    );
    // Proposal order alone must not pick the identity: nothing in the
    // version is bulk-adoptable until a person adopts a site. The
    // action stays visible but disabled (never silently removed).
    final adoptAll = tester.widget<FilledButton>(
      find.byKey(const ValueKey('adopt-all')),
    );
    expect(adoptAll.onPressed, isNull);
    expect(find.text('Adopt All Eligible (0)'), findsOneWidget);
    // The Safety Plan column's three proposals wait for the site
    // choice; only the genuinely orphaned control needs parent review.
    expect(find.textContaining('3 wait for the site choice'), findsOneWidget);
    expect(find.textContaining('1 need parent review'), findsOneWidget);
    await _expandType(tester, 'site');
    expect(
      find.textContaining('Several site proposals disagree'),
      findsNWidgets(2),
    );
    // The explicit human choice remains available on each card.
    expect(find.text('Adopt'), findsNWidgets(2));
  });

  testWidgets('once the site exists, a duplicate site proposal cannot be '
      'adopted — it shows why, and offers only rejection', (tester) async {
    await _pump(
      tester,
      _state(
        proposals: [
          _proposal('p-site-b', 'site', {'name': 'SYNTHETIC duplicate site'}),
        ],
      ),
      items: const [_site],
    );
    await _expandType(tester, 'site');
    expect(find.textContaining('already has its site adopted'), findsOneWidget);
    expect(find.text('Adopt'), findsNothing);
    expect(find.text('Correct & adopt'), findsNothing);
    expect(find.text('Reject'), findsOneWidget);
  });

  testWidgets('Kiswahili (Phase 3c): proposals, flags and actions are '
      'translated at 320px, large text; proposed content stays as written', (
    tester,
  ) async {
    TestLocale.use(const Locale('sw'), scale: 1.3);
    await _pump(
      tester,
      _state(
        proposals: [
          _proposal(
            'p-wp',
            'workPackage',
            {'name': 'SYNTHETIC Roof works'},
            flags: [
              {
                'type': 'notVerbatim',
                'note': 'Check it against the page.',
                'origin': 'validator',
              },
            ],
          ),
        ],
      ),
      size: const Size(320, 6000),
    );
    final sw = TestLocale.sw;
    expect(find.text(sw.axTitle), findsOneWidget);
    expect(find.text(sw.axPlanColumnTitle), findsOneWidget);
    await _expandType(tester, 'workPackage');
    expect(
      find.text('${sw.planItemTypeWorkPackage}: SYNTHETIC Roof works'),
      findsOneWidget,
    );
    expect(find.text(sw.axProposedBy), findsOneWidget);
    expect(find.text(sw.aiFlagNotVerbatim), findsOneWidget);
    // The citation's document title and section stay as written.
    expect(
      find.text(
        '${sw.aiCitationLabel('SYNTHETIC Safety Plan', '5')} · Annex B',
      ),
      findsOneWidget,
    );
    // The flag note comes from the server and is shown as given.
    expect(find.text('Check it against the page.'), findsOneWidget);
    expect(find.text(sw.axAdopt), findsOneWidget);
    expect(find.text(sw.axReject), findsOneWidget);
    expect(find.text(sw.axDefer), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
