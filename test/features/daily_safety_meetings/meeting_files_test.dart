import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jva_safety/core/errors/app_exception.dart';
import 'package:jva_safety/features/daily_safety_meetings/data/daily_safety_meeting_service.dart';
import 'package:jva_safety/features/daily_safety_meetings/data/meeting_review_service.dart';
import 'package:jva_safety/features/daily_safety_meetings/domain/meeting_evidence.dart';
import 'package:jva_safety/features/daily_safety_meetings/domain/meeting_evidence_type.dart';
import 'package:jva_safety/features/daily_safety_meetings/presentation/meeting_files.dart';
import 'package:jva_safety/features/daily_safety_meetings/presentation/meeting_oversight_panel.dart';

import '../../helpers/test_locale.dart';

class _Service extends DailySafetyMeetingService {
  AppException? error;
  final List<String> calls = [];

  @override
  Future<String> uploadMeetingEvidence({
    required String organizationId,
    required String meetingId,
    required String fileName,
    required Uint8List bytes,
    required String fileType,
    required MeetingEvidenceType evidenceType,
    String? description,
  }) async {
    final failure = error;
    if (failure != null) throw failure;
    calls.add('add $meetingId $fileName $fileType');
    return 'e';
  }

  @override
  Future<void> removeMeetingEvidence({
    required String organizationId,
    required String meetingId,
    required String evidenceId,
  }) async => calls.add('remove $evidenceId');
}

class _Review extends MeetingReviewService {
  _Review(this.state);

  final String state;

  @override
  Future<List<OversightRow>> oversight(String org, {int days = 7}) async => [
    OversightRow(
      siteId: 's',
      siteName: 'Rosslyn',
      date: '2026-12-16',
      foremanUid: 'f',
      foremanName: 'SYNTHETIC Foreman',
      meetingId: 'm-1',
      activityNames: const [],
      state: state,
      submissionCount: 1,
    ),
  ];
}

MeetingEvidence file(String name, String type) => MeetingEvidence(
  id: 'id-$name',
  meetingId: 'm-1',
  organizationId: 'alpha',
  siteId: 's',
  evidenceType: MeetingEvidenceType.document,
  storagePath: 'x/$name',
  downloadUrl: 'https://example.com',
  fileType: type,
);

void main() {
  Widget wrap(Widget child) => MaterialApp(
    locale: TestLocale.locale,
    supportedLocales: TestLocale.supported,
    localizationsDelegates: TestLocale.delegates,
    builder: TestLocale.builder,
    home: Scaffold(body: SingleChildScrollView(child: child)),
  );

  Future<_Service> open(
    WidgetTester tester, {
    bool canAdd = true,
    bool canRemove = true,
  }) async {
    final service = _Service();
    tester.view.physicalSize = const Size(390, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      wrap(
        MeetingFilesDialog(
          organizationId: 'alpha',
          meetingId: 'm-1',
          title: 'Attachments and audio',
          canAdd: canAdd,
          canRemove: canRemove,
          service: service,
          files: Stream.value([
            file('sheet.pdf', 'application/pdf'),
            file('talk.m4a', 'audio/mp4'),
          ]),
          pick: (context, {required audio}) async => (
            name: audio ? 'new.m4a' : 'new.pdf',
            bytes: Uint8List(3),
            contentType: audio ? 'audio/mp4' : 'application/pdf',
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return service;
  }

  testWidgets('the Safety Officer adds a document and audio, and removes', (
    tester,
  ) async {
    final service = await open(tester);
    expect(find.text('sheet.pdf'), findsOneWidget);
    expect(find.byIcon(Icons.graphic_eq), findsOneWidget);
    await tester.tap(find.text('Add document or photo'));
    await tester.pumpAndSettle();
    expect(find.text('File added.'), findsOneWidget);
    await tester.tap(find.text('Add audio'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Remove talk.m4a'));
    await tester.pumpAndSettle();
    expect(service.calls, [
      'add m-1 new.pdf application/pdf',
      'add m-1 new.m4a audio/mp4',
      'remove id-talk.m4a',
    ]);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a failed upload is said, not hidden', (tester) async {
    final service = await open(tester);
    service.error = const DataException('The file did not finish uploading.');
    await tester.tap(find.text('Add audio'));
    await tester.pumpAndSettle();
    expect(find.text('File added.'), findsNothing);
    expect(find.textContaining('did not finish'), findsOneWidget);
  });

  testWidgets('the Site Manager only opens files', (tester) async {
    await open(tester, canAdd: false, canRemove: false);
    expect(find.text('talk.m4a'), findsOneWidget);
    expect(find.text('Add audio'), findsNothing);
    expect(find.byIcon(Icons.delete_outline), findsNothing);
  });

  for (final (state, shown) in [
    ('submitted', true),
    ('published', true),
    ('accepted', true),
    ('missing', false),
    ('inProgress', false),
  ]) {
    testWidgets('a $state meeting ${shown ? 'has' : 'has no'} files button', (
      tester,
    ) async {
      await tester.pumpWidget(
        wrap(
          MeetingOversightPanel(
            organizationId: 'alpha',
            canReview: false,
            canPublish: true,
            service: _Review(state),
            filesDialog: (row) => AlertDialog(title: Text(row.meetingId)),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final button = find.text('Attachments and audio');
      expect(button, shown ? findsOneWidget : findsNothing);
      if (!shown) return;
      await tester.ensureVisible(button);
      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(find.text('m-1'), findsOneWidget);
    });
  }

  test('only known kinds of file are taken', () {
    expect(meetingFileType('A.PDF', audio: false), 'application/pdf');
    expect(meetingFileType('voice.opus', audio: true), 'audio/ogg');
    expect(meetingFileType('page.html', audio: false), isNull);
    expect(meetingFileType('sheet.pdf', audio: true), isNull);
  });
}
