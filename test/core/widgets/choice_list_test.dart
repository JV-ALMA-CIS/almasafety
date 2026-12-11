import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import '../../helpers/test_locale.dart';
import 'package:jva_safety/core/widgets/choice_list.dart';

const _items = [
  ChoiceItem(value: 'a', title: 'Alpha', subtitle: 'First'),
  ChoiceItem(value: 'b', title: 'Beta', subtitle: 'Second'),
];

Widget _host(Widget child) => MaterialApp(
  home: Scaffold(body: SingleChildScrollView(child: child)),
);

void main() {
  testWidgets('a "none" row stands for "all" and is chosen when nothing is', (
    tester,
  ) async {
    String? selected = 'a';
    await tester.pumpWidget(
      _host(
        StatefulBuilder(
          builder: (context, setState) => ChoiceList<String>(
            items: _items,
            selected: selected,
            noneLabel: 'All projects',
            onChanged: (value) => setState(() => selected = value),
          ),
        ),
      ),
    );

    await tester.tap(find.text('All projects'));
    await tester.pump();
    expect(selected, isNull);

    // With a "none" row, tapping the chosen option keeps it (the "All"
    // row is how you clear a filter).
    await tester.tap(find.text('Beta'));
    await tester.pump();
    await tester.tap(find.text('Beta'));
    await tester.pump();
    expect(selected, 'b');
  });

  testWidgets('allowDeselect false keeps a required choice chosen', (
    tester,
  ) async {
    String? selected = 'a';
    await tester.pumpWidget(
      _host(
        ChoiceList<String>(
          items: _items,
          selected: selected,
          allowDeselect: false,
          onChanged: (value) => selected = value,
        ),
      ),
    );

    await tester.tap(find.text('Alpha'));
    await tester.pump();
    expect(selected, 'a');
  });

  testWidgets('a validator takes part in the surrounding Form', (tester) async {
    final formKey = GlobalKey<FormState>();
    await tester.pumpWidget(
      _host(
        Form(
          key: formKey,
          child: ChoiceList<String>(
            items: _items,
            selected: null,
            onChanged: (_) {},
            validator: (value) => value == null ? 'Choose one.' : null,
          ),
        ),
      ),
    );

    expect(formKey.currentState!.validate(), isFalse);
    await tester.pump();
    expect(find.text('Choose one.'), findsOneWidget);
  });

  testWidgets('MultiChoiceList ticks and unticks any number of options', (
    tester,
  ) async {
    var selected = <String>{};
    await tester.pumpWidget(
      _host(
        StatefulBuilder(
          builder: (context, setState) => MultiChoiceList<String>(
            items: _items,
            selected: selected,
            onChanged: (next) => setState(() => selected = next),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Alpha'));
    await tester.pump();
    await tester.tap(find.text('Beta'));
    await tester.pump();
    expect(selected, {'a', 'b'});

    await tester.tap(find.text('Alpha'));
    await tester.pump();
    expect(selected, {'b'});
  });

  testWidgets('each option shows its detail line', (tester) async {
    await tester.pumpWidget(
      _host(
        ChoiceList<String>(items: _items, selected: null, onChanged: (_) {}),
      ),
    );
    expect(find.text('First'), findsOneWidget);
    expect(find.text('Second'), findsOneWidget);
  });

  group('default wording (PHASE 3c)', () {
    final many = [
      for (final name in [
        'Rosslyn Site',
        'Mombasa Road',
        'Thika Depot',
        'Kisumu Yard',
        'Nakuru Store',
        'Eldoret Camp',
        'Machakos Gate',
      ])
        ChoiceItem(value: name, title: name),
    ];

    Widget host(Widget child) => MaterialApp(
      locale: TestLocale.locale,
      supportedLocales: TestLocale.supported,
      localizationsDelegates: TestLocale.delegates,
      builder: TestLocale.builder,
      home: Scaffold(body: SingleChildScrollView(child: child)),
    );

    Widget pick({String? hint}) {
      String? selected;
      return StatefulBuilder(
        builder: (context, setState) => ChoiceList<String>(
          items: many,
          selected: selected,
          searchHint: hint,
          onChanged: (value) => setState(() => selected = value),
        ),
      );
    }

    testWidgets('English is unchanged', (tester) async {
      await tester.pumpWidget(host(pick()));
      expect(find.text('Search'), findsOneWidget);
      await tester.tap(find.text('Thika Depot'));
      await tester.pump();
      expect(
        find.text('Tap the chosen one again to unselect it.'),
        findsOneWidget,
      );
      await tester.tap(find.text('Thika Depot'));
      await tester.pump();
      await tester.enterText(find.byType(TextField), 'zzz');
      await tester.pump();
      expect(find.text('Nothing matches your search.'), findsOneWidget);
    });

    testWidgets('Kiswahili at 320px and 1.3x text: search hint, no match '
        'and unselect guidance', (tester) async {
      TestLocale.use(const Locale('sw'), scale: 1.3);
      TestLocale.narrowPhone(tester);
      final sw = TestLocale.sw;
      await tester.pumpWidget(host(pick()));
      expect(find.text(sw.choiceSearch), findsOneWidget);
      expect(find.text(sw.choiceTapAgain), findsNothing);

      await tester.tap(find.text('Thika Depot'));
      await tester.pump();
      expect(find.text(sw.choiceTapAgain), findsOneWidget);
      // Tapping the chosen one again still unselects it.
      await tester.tap(find.text('Thika Depot'));
      await tester.pump();
      expect(find.text(sw.choiceTapAgain), findsNothing);

      await tester.enterText(find.byType(TextField), 'zzz');
      await tester.pump();
      expect(find.text(sw.choiceNoMatch), findsOneWidget);
      expect(find.text('Nothing matches your search.'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets("a caller's own hint is kept; MultiChoiceList defaults to "
        'Kiswahili', (tester) async {
      TestLocale.use(const Locale('sw'), scale: 1.3);
      TestLocale.narrowPhone(tester);
      await tester.pumpWidget(host(pick(hint: 'Tafuta eneo')));
      expect(find.text('Tafuta eneo'), findsOneWidget);
      expect(find.text(TestLocale.sw.choiceSearch), findsNothing);

      await tester.pumpWidget(
        host(
          MultiChoiceList<String>(
            items: many,
            selected: const {},
            onChanged: (_) {},
          ),
        ),
      );
      expect(find.text(TestLocale.sw.choiceSearch), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
