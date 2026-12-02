import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jva_safety/features/safety_plans/domain/safety_plan_models.dart';
import 'package:jva_safety/features/safety_plans/presentation/safety_plan_dialogs.dart';

/// R2: the transcription form takes one to ten source citations per item.
/// SYNTHETIC material only. The server still validates every citation.

const _revisions = [
  PlanDocumentRevision(
    documentId: 'd-1',
    revisionId: 'r-1',
    title: 'SYNTHETIC plan',
    fileName: 'synthetic.pdf',
    revisionNumber: 1,
    sizeBytes: 1024,
    contentType: 'application/pdf',
  ),
];

void main() {
  late ItemFormResult? result;

  Future<void> open(WidgetTester tester, {PlanItem? existing}) async {
    tester.view.physicalSize = const Size(900, 6000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    result = null;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: ElevatedButton(
              onPressed: () async => result = await showItemForm(
                context,
                items: const [],
                revisions: _revisions,
                existing: existing,
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  Future<void> chooseDocument(WidgetTester tester, int index) async {
    await tester.tap(
      find.text('SYNTHETIC plan · rev 1 · synthetic.pdf').at(index),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('citations can be added up to ten, then no more', (tester) async {
    await open(tester);
    expect(find.text('Source citations (1 of 10)'), findsOneWidget);
    for (var i = 1; i < maxItemCitations; i++) {
      await tester.tap(find.text('Add another citation'));
      await tester.pumpAndSettle();
    }
    expect(find.text('Source citations (10 of 10)'), findsOneWidget);
    expect(find.text('Add another citation'), findsNothing);
    expect(find.text('Citation 10'), findsOneWidget);
  });

  testWidgets('a citation can be removed while more than one remains', (
    tester,
  ) async {
    await open(tester);
    expect(find.byTooltip('Remove citation 1'), findsNothing);
    await tester.tap(find.text('Add another citation'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Remove citation 2'));
    await tester.pumpAndSettle();
    expect(find.text('Source citations (1 of 10)'), findsOneWidget);
  });

  testWidgets('every citation is returned, in order', (tester) async {
    await open(tester);
    await tester.tap(find.text('Add another citation'));
    await tester.pumpAndSettle();
    await chooseDocument(tester, 0);
    await chooseDocument(tester, 1);
    await tester.enterText(
      find.widgetWithText(TextField, 'Page (citation 1)'),
      '3',
    );
    await tester.enterText(
      find.widgetWithText(TextField, 'Page (citation 2)'),
      '7',
    );
    await tester.enterText(
      find.widgetWithText(TextField, 'Section (citation 2, optional)'),
      'SYNTHETIC §4',
    );
    await tester.tap(find.text('Add item'));
    await tester.pumpAndSettle();

    expect(result, isNotNull);
    expect(result!.citations.map((c) => c.page), [3, 7]);
    expect(result!.citations.last.section, 'SYNTHETIC §4');
    expect(
      result!.citations.every((c) => c.documentRevisionId == 'r-1'),
      isTrue,
    );
  });

  testWidgets('a correction starts from the item\'s existing citations', (
    tester,
  ) async {
    await open(
      tester,
      existing: const PlanItem(
        id: 'i-1',
        type: PlanItemType.site,
        fields: {'name': 'SYNTHETIC site'},
        sourceText: 'SYNTHETIC verbatim',
        citations: [
          PlanCitation(documentRevisionId: 'r-1', page: 2),
          PlanCitation(documentRevisionId: 'r-1', page: 5, section: 'B'),
        ],
        isActive: true,
        verificationStatus: 'verified',
      ),
    );
    expect(find.text('Source citations (2 of 10)'), findsOneWidget);
    expect(find.text('SYNTHETIC verbatim'), findsOneWidget);
    await tester.enterText(
      find.widgetWithText(TextField, 'Reason for the correction'),
      'Second page reference added',
    );
    await tester.tap(find.text('Save correction'));
    await tester.pumpAndSettle();
    expect(result!.citations.map((c) => c.page), [2, 5]);
    expect(result!.sourceText, isNull);
  });
}
