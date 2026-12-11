import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jva_safety/l10n/l10n.dart';

/// PHASE 3c: the language (and text size) a screen test renders in.
///
/// Harnesses that build their own [MaterialApp] pass these through, so a
/// test can switch to Kiswahili with [TestLocale.use] without changing the
/// harness. With no locale set they behave exactly as before (English
/// only, no app delegates — the screens fall back to English).
abstract final class TestLocale {
  static Locale? locale;
  static double textScale = 1;

  /// Renders the next app in [language], at [scale] × text size, until the
  /// test ends.
  static void use(Locale language, {double scale = 1}) {
    locale = language;
    textScale = scale;
    addTearDown(reset);
  }

  static void reset() {
    locale = null;
    textScale = 1;
  }

  static Iterable<Locale> get supported => locale == null
      ? const [Locale('en', 'US')]
      : AppLocalizations.supportedLocales;

  static List<LocalizationsDelegate<Object>>? get delegates =>
      locale == null ? null : appLocalizationsDelegates;

  static Widget builder(BuildContext context, Widget? child) => MediaQuery(
    data: MediaQuery.of(
      context,
    ).copyWith(textScaler: TextScaler.linear(textScale)),
    child: child!,
  );

  /// A narrow phone: 320 logical pixels wide.
  static void narrowPhone(WidgetTester tester, {double height = 2400}) {
    tester.view.physicalSize = Size(320, height);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
  }

  static AppLocalizations get sw => lookupAppLocalizations(const Locale('sw'));
}
