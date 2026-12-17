import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jva_safety/features/daily_safety_meetings/presentation/meeting_files.dart';
import 'package:jva_safety/features/daily_safety_meetings/presentation/meeting_recorder.dart';

import '../../helpers/test_locale.dart';

class _Recorder implements MeetingRecorder {
  bool allowed = true;
  final calls = <String>[];

  @override
  Future<bool> start() async {
    calls.add('start');
    return allowed;
  }

  @override
  Future<({Uint8List bytes, String extension})?> stop() async {
    calls.add('stop');
    return (bytes: Uint8List(4), extension: 'm4a');
  }

  @override
  Future<void> dispose() async => calls.add('dispose');
}

void main() {
  late MeetingFile? result;

  Future<void> open(WidgetTester tester, _Recorder recorder) async {
    result = null;
    TestLocale.narrowPhone(tester, height: 800);
    await tester.pumpWidget(
      MaterialApp(
        locale: TestLocale.locale,
        supportedLocales: TestLocale.supported,
        localizationsDelegates: TestLocale.delegates,
        builder: TestLocale.builder,
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async =>
                result = await recordMeeting(context, recorder: recorder),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  testWidgets('start, see the time, stop: the recording is returned', (
    tester,
  ) async {
    final recorder = _Recorder();
    await open(tester, recorder);
    await tester.tap(find.text('Start recording'));
    await tester.pump();
    expect(find.text('Recording… keep this page open.'), findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
    await tester.tap(find.text('Stop and add'));
    await tester.pumpAndSettle();
    expect(result!.name, matches(r'^meeting-\d{4}-\d\d-\d\d-\d{4}\.m4a$'));
    expect(result!.contentType, 'audio/mp4');
    expect(recorder.calls, ['start', 'stop', 'dispose']);
    expect(tester.takeException(), isNull);
  });

  testWidgets('no microphone: says what to do instead', (tester) async {
    await open(tester, _Recorder()..allowed = false);
    await tester.tap(find.text('Start recording'));
    await tester.pumpAndSettle();
    expect(find.textContaining('add an audio file instead'), findsOneWidget);
    expect(find.text('Start recording'), findsOneWidget);
    expect(result, isNull);
  });

  testWidgets('cancel lets the microphone go and adds nothing', (tester) async {
    final recorder = _Recorder();
    await open(tester, recorder);
    await tester.tap(find.text('Start recording'));
    await tester.pump();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(result, isNull);
    expect(recorder.calls, ['start', 'dispose']);
  });
}
