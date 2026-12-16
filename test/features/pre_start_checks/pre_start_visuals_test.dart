import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jva_safety/features/pre_start_checks/domain/pre_start_check.dart';
import 'package:jva_safety/features/pre_start_checks/presentation/pre_start_visuals.dart';
import 'package:jva_safety/l10n/l10n.dart';
import 'package:jva_safety/l10n/safety_labels.dart';

import '../../helpers/test_locale.dart';

PreStartQuestion _q(String id, String prompt) =>
    PreStartQuestion(id: id, prompt: prompt, kind: 'standard');

void main() {
  test('the PPE question shows each piece of equipment', () {
    final labels = visualsFor(
      _q('std-ppe', 'I am wearing the right PPE.'),
    ).map((v) => v.label);
    expect(labels, [
      'Helmet',
      'Hi-vis vest',
      'Safety boots',
      'Gloves',
      'Eye protection',
    ]);
  });

  test('a requirement question gets pictures for the hazards it names', () {
    final labels = visualsFor(
      _q(
        'act-roofing',
        'Roofing: the controls for "Working at Height" and "Hot Work Fire '
            'Safety" are in place and I will follow them today.',
      ),
    ).map((v) => v.label);
    expect(labels, ['Working at height', 'Fire / hot work']);
  });

  test('a requirement with no recognised hazard words gets a general sign', () {
    expect(
      visualsFor(_q('act-x', 'Painting: the controls for "Site Rules".')),
      [(emoji: '⚠️', label: 'Controls in place')],
    );
  });

  test('painting shows only what the plan asks for today', () {
    PreStartQuestion q(String id, List<String> items) => PreStartQuestion(
      id: id,
      prompt: 'SYNTHETIC',
      kind: 'standard',
      items: items,
    );
    expect(
      visualsFor(
        q('std-ppe', ['Dust mask', 'Nitrile gloves']),
      ).map((v) => v.label),
      ['Dust mask', 'Gloves'],
    );
    expect(visualsFor(q('std-ppe', const [])), isEmpty);
    expect(visualsFor(q('std-tools', ['hand tools'])).map((v) => v.label), [
      'Hand tools',
    ]);
  });

  testWidgets('the strip shows every picture with its label', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PreStartVisualStrip(
            visuals: visualsFor(_q('std-emergency', 'Emergency')),
          ),
        ),
      ),
    );

    expect(find.text('🚪'), findsOneWidget);
    expect(find.text('Assembly point'), findsOneWidget);
    expect(find.text('First aid'), findsOneWidget);
  });

  group('captions in Kiswahili (PHASE 3c)', () {
    final en = lookupAppLocalizations(const Locale('en'));
    final sw = TestLocale.sw;
    final all = [
      for (final id in [
        'std-ppe',
        'std-tools',
        'std-area',
        'std-emergency',
        'std-fit',
      ])
        ...visualsFor(_q(id, '')),
      for (final word in [
        'height',
        'electric',
        'weld',
        'trench',
        'confined',
        'crane',
        'asbestos',
        'noise',
        'traffic',
        'something else',
      ])
        visualsFor(_q('act-$word', word)).first,
    ];

    test('every app caption is translated; English is unchanged', () {
      expect(all.map((v) => v.label).toSet(), hasLength(28));
      for (final v in all) {
        expect(localizedPreStartVisual(en, v.label), v.label);
        expect(
          localizedPreStartVisual(sw, v.label),
          isNot(v.label),
          reason: v.label,
        );
      }
      expect(localizedPreStartVisual(sw, 'Unknown words'), 'Unknown words');
    });

    testWidgets('the strip draws Kiswahili captions at 320px and 1.3x text '
        'without overflow', (tester) async {
      TestLocale.use(const Locale('sw'), scale: 1.3);
      TestLocale.narrowPhone(tester);
      await tester.pumpWidget(
        MaterialApp(
          locale: TestLocale.locale,
          supportedLocales: TestLocale.supported,
          localizationsDelegates: TestLocale.delegates,
          builder: TestLocale.builder,
          home: Scaffold(
            body: SingleChildScrollView(
              child: PreStartVisualStrip(visuals: all),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text(sw.preStartPicTools), findsOneWidget);
      expect(find.text(sw.preStartPicNoAlcohol), findsOneWidget);
      expect(find.text(sw.preStartPicSubstances), findsOneWidget);
      expect(find.text('Hand & power tools'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });
}
