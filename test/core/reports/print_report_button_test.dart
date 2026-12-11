import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jva_safety/core/reports/print_report_button.dart';
import 'package:jva_safety/l10n/l10n.dart';

import '../../helpers/test_locale.dart';

const _enFailed = 'Could not prepare the PDF. Please try again.';
const _swFailed = 'Imeshindwa kuandaa PDF. Tafadhali jaribu tena.';

Widget _app(Future<void> Function() onPrint) => MaterialApp(
  locale: TestLocale.locale,
  supportedLocales: TestLocale.supported,
  localizationsDelegates: TestLocale.delegates,
  builder: TestLocale.builder,
  home: Scaffold(body: PrintReportButton(onPrint: onPrint)),
);

Future<void> _failPrint() async => throw Exception('pdf engine said no');

void main() {
  testWidgets('English: a failed print shows the English message', (
    tester,
  ) async {
    TestLocale.use(const Locale('en'));
    await tester.pumpWidget(_app(_failPrint));
    expect(find.text('Print / PDF'), findsOneWidget);

    await tester.tap(find.text('Print / PDF'));
    await tester.pumpAndSettle();

    expect(find.text(_enFailed), findsOneWidget);
    expect(find.textContaining('pdf engine'), findsNothing);
  });

  testWidgets('Kiswahili: a failed print never shows the English message', (
    tester,
  ) async {
    TestLocale.use(const Locale('sw'), scale: 1.3);
    TestLocale.narrowPhone(tester);
    await tester.pumpWidget(_app(_failPrint));
    expect(find.text('Chapisha / PDF'), findsOneWidget);

    await tester.tap(find.text('Chapisha / PDF'));
    await tester.pumpAndSettle();

    expect(find.text(_swFailed), findsOneWidget);
    expect(find.text(_enFailed), findsNothing);
    expect(find.textContaining('pdf engine'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a successful print shows no message', (tester) async {
    TestLocale.use(const Locale('sw'));
    var printed = 0;
    await tester.pumpWidget(_app(() async => printed++));

    await tester.tap(find.text('Chapisha / PDF'));
    await tester.pumpAndSettle();

    expect(printed, 1);
    expect(find.byType(SnackBar), findsNothing);
  });

  test('the ARB strings match the expected wording', () {
    expect(
      lookupAppLocalizations(const Locale('en')).commonPdfFailed,
      _enFailed,
    );
    expect(
      lookupAppLocalizations(const Locale('sw')).commonPdfFailed,
      _swFailed,
    );
  });
}
