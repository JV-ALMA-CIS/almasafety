import 'dart:async';

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jva_safety/core/widgets/photo_capture.dart';
import 'package:jva_safety/l10n/l10n.dart';

import '../../helpers/test_locale.dart';

const _back = CameraDescription(
  name: 'back',
  lensDirection: CameraLensDirection.back,
  sensorOrientation: 90,
);
const _front = CameraDescription(
  name: 'front',
  lensDirection: CameraLensDirection.front,
  sensorOrientation: 270,
);

/// Opens the web camera screen from a page, as the app does.
Future<void> _open(
  WidgetTester tester,
  Future<List<CameraDescription>> Function() loadCameras,
) async {
  TestLocale.narrowPhone(tester, height: 800);
  await tester.pumpWidget(
    MaterialApp(
      locale: TestLocale.locale,
      supportedLocales: TestLocale.supported,
      localizationsDelegates: TestLocale.delegates,
      builder: TestLocale.builder,
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                fullscreenDialog: true,
                builder: (_) =>
                    cameraCaptureScreenForTest(loadCameras: loadCameras),
              ),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
}

void main() {
  group('English (unchanged)', () {
    testWidgets('no camera: the reason and "Choose a photo instead"', (
      tester,
    ) async {
      await _open(tester, () async => const []);
      expect(find.text('No camera was found on this device.'), findsOne);
      expect(find.text('Choose a photo instead'), findsOneWidget);
      expect(find.byTooltip('Take photo'), findsNothing);
    });

    testWidgets('while the camera opens: the shutter is labelled', (
      tester,
    ) async {
      final never = Completer<List<CameraDescription>>();
      await _open(tester, () => never.future);
      expect(find.byTooltip('Take photo'), findsOneWidget);
    });
  });

  group('Kiswahili at 320px and 1.3x text (PHASE 3c)', () {
    final sw = TestLocale.sw;

    testWidgets('no camera: reason, choose-a-photo action and back to the '
        'page', (tester) async {
      TestLocale.use(const Locale('sw'), scale: 1.3);
      await _open(tester, () async => const []);
      expect(find.text(sw.camNoCamera), findsOneWidget);
      expect(find.text(sw.camChoosePhoto), findsOneWidget);
      expect(find.text('No camera was found on this device.'), findsNothing);
      expect(tester.takeException(), isNull);

      await tester.tap(find.text(sw.camChoosePhoto));
      await tester.pumpAndSettle();
      expect(find.text('open'), findsOneWidget);
    });

    testWidgets('camera blocked: the browser-permission reason', (
      tester,
    ) async {
      TestLocale.use(const Locale('sw'), scale: 1.3);
      await _open(tester, () async => throw CameraException('denied', 'x'));
      expect(find.text(sw.camCannotOpen), findsOneWidget);
      expect(find.textContaining('Allow camera access'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('two cameras: the switch button has a Kiswahili tooltip '
        'and screen-reader label', (tester) async {
      final semantics = tester.ensureSemantics();
      TestLocale.use(const Locale('sw'), scale: 1.3);
      // The switch button shows as soon as two cameras are listed.
      await _open(tester, () async => const [_back, _front]);
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byTooltip(sw.camSwitch), findsOneWidget);
      expect(
        tester.getSemantics(find.byTooltip(sw.camSwitch)).tooltip,
        sw.camSwitch,
      );
      expect(find.byTooltip('Switch camera'), findsNothing);
      expect(tester.takeException(), isNull);
      semantics.dispose();
    });

    testWidgets('while the camera opens: the shutter and close button are '
        'labelled in Kiswahili', (tester) async {
      final semantics = tester.ensureSemantics();
      TestLocale.use(const Locale('sw'), scale: 1.3);
      final never = Completer<List<CameraDescription>>();
      await _open(tester, () => never.future);
      expect(find.byTooltip(sw.camTakePhoto), findsOneWidget);
      expect(find.bySemanticsLabel(sw.camTakePhoto), findsOneWidget);
      expect(find.byTooltip('Take photo'), findsNothing);
      // The close button comes from Flutter's own Kiswahili strings.
      expect(find.byType(CloseButton), findsOneWidget);
      expect(find.byTooltip('Close'), findsNothing);
      expect(tester.takeException(), isNull);
      semantics.dispose();
    });

    test('every camera message is translated', () {
      final en = lookupAppLocalizations(const Locale('en'));
      for (final (e, s) in [
        (en.camNoCamera, sw.camNoCamera),
        (en.camCannotOpen, sw.camCannotOpen),
        (en.camSwitchFailed, sw.camSwitchFailed),
        (en.camTakeFailed, sw.camTakeFailed),
        (en.camSwitch, sw.camSwitch),
        (en.camChoosePhoto, sw.camChoosePhoto),
        (en.camTakePhoto, sw.camTakePhoto),
        (en.camTakingPhoto, sw.camTakingPhoto),
      ]) {
        expect(s, isNot(e));
      }
      expect(en.camSwitchFailed, 'Could not switch camera.');
      expect(
        en.camTakeFailed,
        'The photo could not be taken. Please try again.',
      );
    });
  });
}
