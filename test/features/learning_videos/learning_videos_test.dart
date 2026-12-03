import 'dart:typed_data';
import 'package:jva_safety/core/errors/app_exception.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:jva_safety/core/services/firestore_service.dart';
import 'package:jva_safety/core/services/session_controller.dart';
import 'package:jva_safety/features/authentication/domain/account_status.dart';
import 'package:jva_safety/features/authentication/domain/app_role.dart';
import 'package:jva_safety/features/authentication/domain/membership.dart';
import 'package:jva_safety/features/authentication/domain/user_profile.dart';
import 'package:jva_safety/features/learning_videos/data/video_service.dart';
import 'package:jva_safety/features/learning_videos/domain/video_models.dart';
import 'package:jva_safety/features/learning_videos/presentation/briefings_screen.dart';
import 'package:jva_safety/features/learning_videos/presentation/learning_concerns_screen.dart';
import 'package:jva_safety/features/learning_videos/presentation/learning_player_screen.dart';
import 'package:jva_safety/features/learning_videos/presentation/video_library_screen.dart';
import 'package:jva_safety/features/organizations/data/organization_repository.dart';
import 'package:jva_safety/features/organizations/data/project_repository.dart';
import 'package:jva_safety/features/organizations/data/site_repository.dart';
import 'package:jva_safety/features/work_schedule/data/safety_review_service.dart';
import 'package:jva_safety/features/work_schedule/domain/safety_review_models.dart';
import 'package:jva_safety/routing/app_router.dart';
import 'package:jva_safety/routing/app_routes.dart';

/// R4 video and briefing screens. ALL MATERIAL IS SYNTHETIC. The fake
/// service stands in for the R4 callables; the screens hold no rules, so
/// these tests check what each role is OFFERED and that the server's
/// statuses are shown honestly.

const _org = 'org-alpha';

class _Session extends SessionController {
  _Session(this.role);
  final AppRole role;

  @override
  UserProfile? get profile => UserProfile(
    uid: 'me',
    name: 'Me',
    email: 'me@example.com',
    accountStatus: AccountStatus.active,
    platformRole: role == AppRole.admin ? role : null,
  );

  Membership? get _membership => role == AppRole.admin
      ? null
      : Membership(
          organizationId: _org,
          role: role,
          status: MembershipStatus.active,
          siteIds: role == AppRole.foreman || role == AppRole.worker
              ? const ['site-1']
              : const [],
        );

  @override
  String? get activeOrganizationId => _membership?.organizationId;

  @override
  Membership? get activeMembership => _membership;
}

Map<String, Object?> _briefing({
  String worker = 'me',
  String status = 'required',
  Map<String, Object?>? satisfiedBy,
  String? followUp,
  bool video = true,
  bool alternativeAllowed = false,
  List<Map<String, Object?>> pending = const [],
}) => {
  'requirementId': 'v-1_act-1_$worker',
  'workerUid': worker,
  'siteId': 'site-1',
  'siteName': 'SYNTHETIC site',
  'activityItemId': 'act-1',
  'activityName': 'SYNTHETIC remove roof',
  'reason': 'initial',
  'status': status,
  'onCurrentBaseline': true,
  'satisfiedBy': satisfiedBy,
  'videoWatched': satisfiedBy?['kind'] == 'video',
  'videoFollowUp': followUp,
  'alternativeBriefingAllowed': alternativeAllowed,
  'alternativeBriefingsAwaitingAcknowledgement': pending,
  'video': video
      ? {
          'videoId': 'vid-1',
          'versionId': 'ver-1',
          'versionNumber': 1,
          'title': 'SYNTHETIC video',
          'languages': {
            'en': {'durationSeconds': 100},
            'sw': {'durationSeconds': 100},
          },
          'coverage': <String, Object?>{},
        }
      : null,
};

class _FakeService extends VideoService {
  _FakeService({this.mine = const [], this.crew, this.detailData});

  List<Map<String, Object?>> libraryData = const [];
  List<Map<String, Object?>> publishedData = const [];

  @override
  Future<List<PublishedVideo>> publishedVideos(String org) async => [
    for (final m in publishedData) PublishedVideo.fromMap(m),
  ];

  @override
  Future<({Uint8List bytes, String contentType})> download({
    required String organizationId,
    required String videoId,
    required String versionId,
    required String language,
    void Function(double progress)? onProgress,
  }) async {
    calls.add('download:$videoId:$language');
    throw const NetworkException('No connection to JVA Safety.');
  }

  @override
  Future<List<VideoSummary>> library(String org) async => [
    for (final m in libraryData) VideoSummary.fromMap(m),
  ];

  final List<Map<String, Object?>> mine;
  final Map<String, Object?>? crew;
  final Map<String, Object?>? detailData;
  final calls = <String>[];

  @override
  Future<({List<BriefingItem> briefings, List<LearningConcern> concerns})>
  myBriefings(String org) async => (
    briefings: [for (final m in mine) BriefingItem.fromMap(m)],
    concerns: const <LearningConcern>[],
  );

  @override
  Future<CrewBriefings> crewBriefings(String org, String siteId) async =>
      CrewBriefings.fromMap(crew!);

  @override
  Future<VideoDetail> detail(String org, String videoId) async =>
      VideoDetail.fromMap(detailData!);

  @override
  Future<void> acknowledge({
    required String organizationId,
    required Map<String, Object?> subject,
    required bool sharedDevice,
    String? question,
  }) async {
    calls.add('ack:${subject['kind']}:${sharedDevice ? 'shared' : 'own'}');
  }

  @override
  Future<Object?> declareExternalWatch({
    required String organizationId,
    required String videoId,
    required String versionId,
    required String language,
  }) async {
    calls.add('declared:$language');
    return null;
  }

  @override
  Future<void> recordAssisted({
    required String organizationId,
    required String workerUid,
    required String workerIdToken,
    required Map<String, Object?> subject,
    List<List<double>>? segments,
    String? question,
  }) async {
    calls.add('assisted:$workerUid:$workerIdToken');
  }

  @override
  Future<void> raiseConcern(
    String org,
    Map<String, Object?> subject,
    String? text, {
    String? requestedLanguage,
  }) async {
    calls.add('concern:${requestedLanguage ?? text}');
  }

  List<Map<String, Object?>> concernData = const [];
  bool canRespond = false;

  // R4 completion (Area E).
  Map<Object?, Object?> complianceData = const {
    'canRaiseFindings': false,
    'sites': [],
    'activities': [],
    'workers': [],
    'languageGaps': {},
  };

  @override
  Future<LearningCompliance> compliance(String org, {String? siteId}) async =>
      LearningCompliance.fromMap(complianceData);

  // R4 completion (Area A).
  Map<String, Object?>? workspaceData;
  List<Map<String, Object?>> queueData = const [];

  @override
  Future<VideoWorkspace> workspace(String org, String siteId) async =>
      VideoWorkspace.fromMap(workspaceData!);

  @override
  Future<List<PreparationItem>> preparationQueue(String org) async => [
    for (final m in queueData) PreparationItem.fromMap(m),
  ];

  @override
  Future<void> setVersionDetails({
    required String organizationId,
    required String videoId,
    required String versionId,
    required String description,
    required List<String> learningObjectives,
  }) async {
    calls.add('details:$description:${learningObjectives.join('|')}');
  }

  @override
  Future<void> archive(String org, String videoId, String reason) async {
    calls.add('archive:$reason');
  }

  @override
  Future<void> restore(String org, String videoId, String reason) async {
    calls.add('restore:$reason');
  }

  @override
  Future<
    ({
      List<LearningConcern> concerns,
      bool canRespond,
      Map<String, String> names,
    })
  >
  concerns(String org) async => (
    concerns: [for (final c in concernData) LearningConcern.fromMap(c)],
    canRespond: canRespond,
    names: const {'w-1': 'Wanjiru Worker'},
  );
}

class _FakeConfirmer extends WorkerCredentialConfirmer {
  const _FakeConfirmer(this.uid);
  final String uid;

  @override
  Future<({String uid, String idToken})> confirm(
    String email,
    String password,
  ) async => (uid: uid, idToken: 'token-$uid');
}

Future<void> _pump(WidgetTester tester, AppRole role, Widget child) async {
  tester.view.physicalSize = const Size(1200, 3200);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ChangeNotifierProvider<SessionController>.value(
      value: _Session(role),
      child: MaterialApp(home: Scaffold(body: child)),
    ),
  );
  await tester.pumpAndSettle();
}

Future<SiteRepository> _sites() async {
  final firestore = FakeFirebaseFirestore();
  await firestore.doc('organizations/$_org/sites/site-1').set({
    'organizationId': _org,
    'projectId': 'p-1',
    'name': 'SYNTHETIC site',
    'code': 'S1',
    'status': 'active',
  });
  return SiteRepository(
    firestoreService: FirestoreService(firestore: firestore),
    organizationId: _org,
  );
}

void main() {
  group('models', () {
    test('a briefing met in person is never shown as a watched video', () {
      final briefed = BriefingItem.fromMap(
        _briefing(
          status: 'satisfied',
          satisfiedBy: {'kind': 'alternativeBriefing'},
          followUp: 'awaitingVideo',
          video: false,
        ),
      );
      expect(briefed.videoWatched, isFalse);
      expect(briefed.statusLabel, contains('Briefed in person'));
      expect(briefed.statusLabel, isNot(contains('video watched')));
      final watched = BriefingItem.fromMap(
        _briefing(status: 'satisfied', satisfiedBy: {'kind': 'video'}),
      );
      expect(watched.statusLabel, contains('video watched'));
      expect(
        BriefingItem.fromMap(_briefing()).statusLabel,
        contains('work is blocked'),
      );
    });

    test('playback tracking counts only what was played, not seeks', () {
      final tracker = PlaybackTracker();
      for (var s = 0.0; s <= 30; s += 0.5) {
        tracker.onPosition(s, playing: true);
      }
      tracker.onPosition(90, playing: true); // a seek forward
      for (var s = 90.5; s <= 100; s += 0.5) {
        tracker.onPosition(s, playing: true);
      }
      expect(tracker.coverage(100), closeTo(0.4, 0.01));
      expect(tracker.segments.length, 2);
    });

    test('isoWithOffset always carries a zone', () {
      expect(
        isoWithOffset(DateTime(2026, 11, 27, 9, 30)),
        matches(RegExp(r'^2026-11-27T09:30:00[+-]\d{2}:\d{2}$')),
      );
    });
  });

  group('video library (uploads before a plan is published)', () {
    testWidgets('the library groups videos by project and shows shared work '
        'without duplicating a video', (tester) async {
      final firestore = FakeFirebaseFirestore();
      await firestore.doc('organizations/$_org').set({
        'name': 'JV',
        'code': 'JV',
        'status': 'active',
      });
      await firestore.doc('organizations/$_org/projects/project-roof').set({
        'organizationId': _org,
        'name': 'SYNTHETIC roofing project',
        'code': 'ROOF',
        'status': 'active',
      });
      await firestore.doc('organizations/$_org/projects/project-concrete').set({
        'organizationId': _org,
        'name': 'SYNTHETIC concrete project',
        'code': 'CONC',
        'status': 'active',
      });
      final service = _FakeService()
        ..libraryData = [
          {
            'videoId': 'video-roof',
            'title': 'SYNTHETIC roof video',
            'projectId': 'project-roof',
            'projectName': 'SYNTHETIC roofing project',
            'siteId': 'site-roof',
            'siteName': 'SYNTHETIC roof site',
            'activityNames': <String>[],
            'sharedWorkTypeKeys': ['roofing'],
          },
          {
            'videoId': 'video-unassigned',
            'title': 'SYNTHETIC unassigned video',
            'activityNames': <String>[],
          },
        ];
      await _pump(
        tester,
        AppRole.admin,
        VideoLibraryScreen(
          service: service,
          organizationRepository: OrganizationRepository(
            firestoreService: FirestoreService(firestore: firestore),
          ),
          siteRepositoryFor: (organizationId) => SiteRepository(
            firestoreService: FirestoreService(firestore: firestore),
            organizationId: organizationId,
          ),
          projectRepositoryFor: (organizationId) => ProjectRepository(
            firestoreService: FirestoreService(firestore: firestore),
            organizationId: organizationId,
          ),
          contentIssueService: _NoIssues(),
        ),
      );

      expect(find.text('Project folders (2 videos)'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('video-project-folder-project:project-roof')),
        findsOneWidget,
      );
      final concreteFolder = find.byKey(
        const ValueKey('video-project-folder-project:project-concrete'),
      );
      expect(concreteFolder, findsOneWidget);
      expect(
        find.byKey(const ValueKey('video-project-folder-unassigned')),
        findsOneWidget,
      );
      await tester.tap(concreteFolder);
      await tester.pumpAndSettle();
      expect(
        find.textContaining('No safety videos in this project yet.'),
        findsOneWidget,
      );
      await tester.tap(
        find.byKey(const ValueKey('video-project-folder-project:project-roof')),
      );
      await tester.pumpAndSettle();
      expect(find.text('SYNTHETIC roof video'), findsOneWidget);
      expect(find.text('Cross-project: roofing'), findsOneWidget);
      expect(find.text('SYNTHETIC unassigned video'), findsNothing);
      await tester.tap(
        find.byKey(const ValueKey('video-project-folder-unassigned')),
      );
      await tester.pumpAndSettle();
      expect(find.text('SYNTHETIC unassigned video'), findsOneWidget);
    });

    testWidgets('an unlinked library video offers linking and is not sent '
        'for review until linked', (tester) async {
      final service = _FakeService(
        detailData: {
          'canManage': true,
          'video': {
            'videoId': 'lib-1',
            'title': 'SYNTHETIC library clip',
            'siteId': null,
            'activityNames': <String>[],
            'latestVersionNumber': 1,
            'latestStatus': 'draft',
          },
          'versions': [
            {
              'versionId': 'ver-1',
              'versionNumber': 1,
              'status': 'draft',
              'description': 'SYNTHETIC description',
              'learningObjectives': ['SYNTHETIC objective'],
              'languages': {
                'en': {
                  'fileName': 'clip.mp4',
                  'sizeBytes': 10,
                  'sha256': 'x',
                  'durationSeconds': 60,
                },
              },
            },
          ],
          'history': <Object>[],
          'names': <String, String>{},
        },
      );
      tester.view.physicalSize = const Size(1000, 3000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await _pump(
        tester,
        AppRole.admin,
        VideoDetailScreen(
          organizationId: _org,
          videoId: 'lib-1',
          service: service,
        ),
      );
      expect(find.byKey(const ValueKey('link-activities-card')), findsOne);
      expect(find.byKey(const ValueKey('link-activities')), findsOne);
      expect(find.text('Send for in-person review'), findsNothing);
      expect(find.textContaining('not yet linked'), findsWidgets);
    });

    testWidgets('Upload a safety video asks for the title, language and '
        'source, then goes to the device file (or the YouTube link)', (
      tester,
    ) async {
      ({String title, String language, bool youTube})? chosen;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () async => chosen = await askNewLibraryVideo(context),
              child: const Text('open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.text('Language'), findsOneWidget);
      expect(find.text('A video file from this device'), findsOneWidget);
      expect(find.text('Next: choose the file'), findsOneWidget);
      await tester.enterText(
        find.byKey(const ValueKey('library-video-title')),
        'SYNTHETIC clip',
      );
      await tester.tap(find.text('A YouTube link'));
      await tester.tap(find.text('Kiswahili'));
      await tester.pumpAndSettle();
      expect(find.text('Next: the YouTube link'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('create-library-video')));
      await tester.pumpAndSettle();
      expect(chosen, (title: 'SYNTHETIC clip', language: 'sw', youTube: true));
    });

    testWidgets('every account sees the published videos and can play them '
        'in the platform', (tester) async {
      final service = _FakeService()
        ..publishedData = [
          {
            'videoId': 'vid-1',
            'title': 'SYNTHETIC Working at height',
            'versionId': 'ver-1',
            'versionNumber': 1,
            'activityNames': ['SYNTHETIC strip sheets'],
            'languages': {
              'en': {'durationSeconds': 60, 'sourceType': 'upload'},
              'sw': {
                'durationSeconds': 45,
                'sourceType': 'youtube',
                'url': 'https://www.youtube.com/shorts/AbCdEfGhI_1',
              },
            },
          },
        ];
      await _pump(tester, AppRole.worker, VideoLibraryScreen(service: service));
      expect(find.text('SYNTHETIC Working at height'), findsOneWidget);
      expect(find.byKey(const ValueKey('play-vid-1-en')), findsOne);
      expect(find.byKey(const ValueKey('play-vid-1-sw')), findsOne);
      await tester.tap(find.byKey(const ValueKey('play-vid-1-en')));
      await tester.pumpAndSettle();
      // The player loads the file through the server (here: refused).
      expect(service.calls, contains('download:vid-1:en'));
      expect(find.byKey(const ValueKey('preview-error')), findsOne);
      expect(find.textContaining('does not complete a briefing'), findsOne);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('play-vid-1-sw')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('preview-youtube')), findsOne);
    });

    testWidgets('the video page plays each uploaded language', (tester) async {
      final service = _FakeService(
        detailData: {
          'canManage': true,
          'video': {
            'videoId': 'lib-1',
            'title': 'SYNTHETIC library clip',
            'siteId': null,
            'activityNames': <String>[],
            'latestVersionNumber': 1,
            'latestStatus': 'draft',
          },
          'versions': [
            {
              'versionId': 'ver-1',
              'versionNumber': 1,
              'status': 'draft',
              'languages': {
                'en': {
                  'fileName': 'clip.mp4',
                  'sizeBytes': 10,
                  'sha256': 'x',
                  'durationSeconds': 60,
                },
              },
            },
          ],
          'history': <Object>[],
          'names': <String, String>{},
        },
      );
      await _pump(
        tester,
        AppRole.admin,
        VideoDetailScreen(
          organizationId: _org,
          videoId: 'lib-1',
          service: service,
        ),
      );
      expect(find.byKey(const ValueKey('play-version-ver-1-en')), findsOne);
      expect(find.byKey(const ValueKey('play-version-ver-1-sw')), findsNothing);
    });

    test('a library video is unlinked until it has a site', () {
      expect(
        VideoSummary.fromMap({
          'videoId': 'v',
          'title': 't',
          'activityNames': <String>[],
        }).isLinked,
        isFalse,
      );
      expect(
        VideoSummary.fromMap({
          'videoId': 'v',
          'title': 't',
          'siteId': 'site-1',
          'activityNames': <String>[],
        }).isLinked,
        isTrue,
      );
    });
  });

  group('Briefings screen', () {
    testWidgets('a notification tap opens and highlights THAT briefing, and '
        'records nothing', (tester) async {
      final service = _FakeService(
        mine: [
          {
            ..._briefing(),
            'requirementId': 'r-1',
            'activityName': 'SYNTHETIC A',
          },
          {
            ..._briefing(),
            'requirementId': 'r-2',
            'activityName': 'SYNTHETIC B',
          },
        ],
      );
      await _pump(
        tester,
        AppRole.worker,
        BriefingsScreen(
          service: service,
          siteRepository: await _sites(),
          focusRequirementId: 'r-2',
        ),
      );
      final focused = find.byKey(const ValueKey('focused-briefing'));
      expect(focused, findsOneWidget);
      expect(
        find.descendant(of: focused, matching: find.text('SYNTHETIC B')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: focused, matching: find.text('SYNTHETIC A')),
        findsNothing,
      );
      // Opening is not acknowledging.
      expect(service.calls, isEmpty);
    });

    testWidgets('a worker sees outstanding, completed, reassigned and '
        'superseded learning apart; only outstanding is to watch now', (
      tester,
    ) async {
      Map<String, Object?> withState(
        Map<String, Object?> m,
        String state,
        String activity,
      ) => {
        ...m,
        'requirementId': 'r-$state',
        'learningState': state,
        'activityName': activity,
      };
      await _pump(
        tester,
        AppRole.worker,
        BriefingsScreen(
          service: _FakeService(
            mine: [
              withState(_briefing(), 'outstanding', 'SYNTHETIC A'),
              withState(
                _briefing(status: 'satisfied', satisfiedBy: {'kind': 'video'}),
                'completed',
                'SYNTHETIC B',
              ),
              withState(_briefing(), 'reassigned', 'SYNTHETIC C'),
              withState(_briefing(), 'superseded', 'SYNTHETIC D'),
            ],
          ),
          siteRepository: await _sites(),
        ),
      );
      expect(find.text('To do now (1)'), findsOneWidget);
      expect(find.text('Done (1)'), findsOneWidget);
      expect(find.text('No longer assigned (1)'), findsOneWidget);
      expect(
        find.text('Replaced by an updated Safety Plan (1)'),
        findsOneWidget,
      );
      expect(find.textContaining('kept for the record'), findsNWidgets(2));
      // Only the outstanding one offers "Watch and acknowledge".
      expect(find.text('Watch and acknowledge'), findsOneWidget);
    });

    testWidgets('a worker sees an outstanding briefing to watch', (
      tester,
    ) async {
      await _pump(
        tester,
        AppRole.worker,
        BriefingsScreen(
          service: _FakeService(mine: [_briefing()]),
          siteRepository: await _sites(),
        ),
      );
      expect(find.text('SYNTHETIC remove roof'), findsOneWidget);
      expect(find.text('Watch and acknowledge'), findsOneWidget);
      expect(find.textContaining('work is blocked'), findsOneWidget);
      expect(find.text('My crew'), findsNothing);
      expect(find.text('Record in-person briefing'), findsNothing);
    });

    testWidgets('an in-person briefing awaiting the worker is shown, and a '
        'met one is labelled honestly', (tester) async {
      await _pump(
        tester,
        AppRole.worker,
        BriefingsScreen(
          service: _FakeService(
            mine: [
              _briefing(
                video: false,
                pending: [
                  {'briefingId': 'b-1', 'deliveredBy': 'foreman-1'},
                ],
              ),
              {
                ..._briefing(
                  status: 'satisfied',
                  satisfiedBy: {'kind': 'alternativeBriefing'},
                  followUp: 'awaitingVideo',
                  video: false,
                ),
                'requirementId': 'other',
                'activityName': 'SYNTHETIC gutters',
              },
            ],
          ),
          siteRepository: await _sites(),
        ),
      );
      expect(find.text('Acknowledge in-person briefing'), findsOneWidget);
      expect(
        find.text('Briefed in person — video not yet available'),
        findsOneWidget,
      );
      expect(find.textContaining('video watched'), findsNothing);
    });

    testWidgets('a Foreman sees the crew, can record an in-person briefing '
        'and offer assisted viewing', (tester) async {
      await _pump(
        tester,
        AppRole.foreman,
        BriefingsScreen(
          service: _FakeService(
            mine: const [],
            crew: {
              'siteId': 'site-1',
              'canRecordAlternative': true,
              'canAssist': true,
              'names': {'w-1': 'Wanjiru Worker'},
              'briefings': [
                // A video exists but w-1 has not watched it: the server
                // still allows an in-person briefing (the video stays due).
                _briefing(worker: 'w-1', alternativeAllowed: true),
              ],
            },
          ),
          siteRepository: await _sites(),
        ),
      );
      expect(find.text('My crew'), findsOneWidget);
      expect(find.text('Assisted viewing: Wanjiru Worker'), findsOneWidget);
      expect(find.text('Record in-person briefing'), findsOneWidget);
    });

    testWidgets('while no video exists the Foreman may brief in person', (
      tester,
    ) async {
      await _pump(
        tester,
        AppRole.foreman,
        BriefingsScreen(
          service: _FakeService(
            crew: {
              'siteId': 'site-1',
              'canRecordAlternative': true,
              'canAssist': true,
              'names': {'w-1': 'Wanjiru Worker'},
              'briefings': [
                _briefing(
                  worker: 'w-1',
                  video: false,
                  alternativeAllowed: true,
                ),
              ],
            },
          ),
          siteRepository: await _sites(),
        ),
      );
      expect(find.text('Record in-person briefing'), findsOneWidget);
      expect(find.text('No approved video yet'), findsOneWidget);
    });

    testWidgets('a Site Manager sees the crew read-only', (tester) async {
      await _pump(
        tester,
        AppRole.siteManager,
        BriefingsScreen(
          service: _FakeService(
            crew: {
              'siteId': 'site-1',
              'canRecordAlternative': false,
              'canAssist': false,
              'names': {'w-1': 'Wanjiru Worker'},
              'briefings': [
                _briefing(
                  worker: 'w-1',
                  video: false,
                  alternativeAllowed: true,
                ),
              ],
            },
          ),
          siteRepository: await _sites(),
        ),
      );
      expect(find.text('Crew briefings'), findsOneWidget);
      expect(find.text('My briefings'), findsNothing);
      expect(find.text('Record in-person briefing'), findsNothing);
      expect(find.textContaining('Assisted'), findsNothing);
    });

    testWidgets('the Admin is told briefings are not its role', (tester) async {
      await _pump(
        tester,
        AppRole.admin,
        BriefingsScreen(
          service: _FakeService(),
          siteRepository: await _sites(),
        ),
      );
      expect(find.textContaining('not part of the system'), findsOneWidget);
    });
  });

  group('acknowledging', () {
    testWidgets('an in-person briefing: every statement and the device '
        'must be given; it is the worker\'s own acknowledgement', (
      tester,
    ) async {
      final service = _FakeService();
      final item = BriefingItem.fromMap(_briefing(video: false));
      await _pump(
        tester,
        AppRole.worker,
        LearningPlayerScreen(
          organizationId: _org,
          item: item,
          alternativeBriefing: const PendingAlternativeBriefing(
            briefingId: 'b-1',
            deliveredBy: 'foreman-1',
            content: {'name': 'SYNTHETIC remove roof', 'ahas': []},
          ),
          service: service,
        ),
      );
      expect(find.textContaining('does NOT mark any video'), findsOneWidget);
      ElevatedButton button() => tester.widget<ElevatedButton>(
        find.widgetWithText(ElevatedButton, 'Acknowledge'),
      );
      expect(button().onPressed, isNull);
      for (final text in briefingAckStatements.values) {
        await tester.tap(find.text(text));
        await tester.pumpAndSettle();
      }
      expect(button().onPressed, isNull, reason: 'device not chosen yet');
      await tester.tap(find.text('A shared site device I signed in to'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ElevatedButton, 'Acknowledge'));
      await tester.pumpAndSettle();
      expect(service.calls, ['ack:alternativeBriefing:shared']);
    });

    testWidgets('a YouTube link is watched on YouTube; the worker declares a '
        'full watch, then acknowledges separately', (tester) async {
      final service = _FakeService();
      final map = _briefing();
      map['video'] = {
        ...(map['video']! as Map<String, Object?>),
        'languages': {
          'en': {
            'durationSeconds': 45,
            'sourceType': 'youtube',
            'url': 'https://www.youtube.com/shorts/AbCdEfGhI_1',
          },
        },
      };
      final item = BriefingItem.fromMap(map);
      expect(item.video!.links, {
        'en': 'https://www.youtube.com/shorts/AbCdEfGhI_1',
      });
      await _pump(
        tester,
        AppRole.worker,
        LearningPlayerScreen(
          organizationId: _org,
          item: item,
          service: service,
        ),
      );
      expect(find.byKey(const ValueKey('watch-on-youtube')), findsOneWidget);
      // No in-app download for a link, and nothing to acknowledge yet.
      expect(find.textContaining('Load the'), findsNothing);
      for (final text in ackStatements.values) {
        expect(find.text(text), findsNothing);
      }
      await tester.tap(find.text('I watched all of this video on YouTube'));
      await tester.pumpAndSettle();
      for (final text in ackStatements.values) {
        await tester.ensureVisible(find.text(text));
        await tester.tap(find.text(text));
        await tester.pumpAndSettle();
      }
      await tester.ensureVisible(find.text('My own phone'));
      await tester.tap(find.text('My own phone'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(
        find.widgetWithText(ElevatedButton, 'Acknowledge'),
      );
      await tester.tap(find.widgetWithText(ElevatedButton, 'Acknowledge'));
      await tester.pumpAndSettle();
      // The declaration and the acknowledgement are two separate records.
      expect(service.calls, ['declared:en', 'ack:video:own']);
    });

    testWidgets('a video cannot be acknowledged before it is watched', (
      tester,
    ) async {
      await _pump(
        tester,
        AppRole.worker,
        LearningPlayerScreen(
          organizationId: _org,
          item: BriefingItem.fromMap(_briefing()),
          service: _FakeService(),
        ),
      );
      expect(find.textContaining('watch the whole video'), findsOneWidget);
      expect(find.widgetWithText(ElevatedButton, 'Acknowledge'), findsNothing);
      expect(find.text('Language'), findsOneWidget);
      expect(find.text('Kiswahili'), findsOneWidget);
    });

    testWidgets('Foreman-assisted: the worker signs in themselves; another '
        "account is refused", (tester) async {
      final item = BriefingItem.fromMap(_briefing(worker: 'w-1', video: false));
      Future<void> run(String confirmedUid, _FakeService service) async {
        await _pump(
          tester,
          AppRole.foreman,
          LearningPlayerScreen(
            key: UniqueKey(),
            organizationId: _org,
            item: item,
            alternativeBriefing: const PendingAlternativeBriefing(
              briefingId: 'b-1',
              deliveredBy: 'me',
              content: {'name': 'SYNTHETIC', 'ahas': []},
            ),
            mode: LearnerMode.assisted,
            workerUid: 'w-1',
            workerName: 'Wanjiru Worker',
            service: service,
            confirmer: _FakeConfirmer(confirmedUid),
          ),
        );
        expect(find.text("Worker's password"), findsOneWidget);
        expect(find.text('Which device is this?'), findsNothing);
        for (final text in briefingAckStatements.values) {
          await tester.tap(find.text(text));
          await tester.pumpAndSettle();
        }
        await tester.enterText(
          find.widgetWithText(TextField, "Worker's email"),
          'w@example.com',
        );
        await tester.enterText(
          find.widgetWithText(TextField, "Worker's password"),
          'secret',
        );
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(ElevatedButton, 'Acknowledge'));
        await tester.pumpAndSettle();
      }

      final wrong = _FakeService();
      await run('someone-else', wrong);
      expect(wrong.calls, isEmpty);
      expect(find.textContaining('different account'), findsOneWidget);

      final right = _FakeService();
      await run('w-1', right);
      expect(right.calls, ['assisted:w-1:token-w-1']);
    });
  });

  group('video detail', () {
    Map<String, Object?> detail({required bool canManage}) => {
      'video': {
        'videoId': 'vid-1',
        'title': 'SYNTHETIC video',
        'siteId': 'site-1',
        'activityNames': ['SYNTHETIC remove roof'],
        'latestVersionNumber': 1,
        'latestStatus': 'inReview',
        'published': null,
        'reviewRequired': null,
      },
      'canManage': canManage,
      'names': {'admin-1': 'Admin One'},
      'versions': [
        {
          'versionId': 'ver-1',
          'versionNumber': 1,
          'status': 'inReview',
          'briefBaselineVersionNumber': 1,
          'languages': {
            'en': {
              'fileName': 'en.mp4',
              'sizeBytes': 10,
              'sha256': 'x',
              'durationSeconds': 100,
            },
          },
          'brief': {
            'activities': [
              {
                'name': 'SYNTHETIC remove roof',
                'ahas': [
                  {
                    'hazards': [
                      {
                        'description': 'SYNTHETIC fall',
                        'controls': [
                          {'description': 'SYNTHETIC harness'},
                        ],
                      },
                    ],
                  },
                ],
                'citations': [
                  {'itemId': 'act-1'},
                ],
              },
            ],
          },
        },
      ],
      'history': [],
    };

    testWidgets('the Admin records the decision; the Safety Officer only '
        'reads', (tester) async {
      await _pump(
        tester,
        AppRole.admin,
        VideoDetailScreen(
          key: UniqueKey(),
          organizationId: _org,
          videoId: 'vid-1',
          service: _FakeService(detailData: detail(canManage: true)),
        ),
      );
      expect(find.text('Record decision'), findsOneWidget);
      expect(
        find.textContaining('Hazard: SYNTHETIC fall — controls: SYNTHETIC'),
        findsOneWidget,
      );
      expect(find.textContaining('1 source citations'), findsOneWidget);
      await tester.tap(find.text('Record decision'));
      await tester.pumpAndSettle();
      expect(find.text('CEO / Project Manager'), findsOneWidget);
      expect(find.text('Quality Analyst'), findsOneWidget);
      expect(find.textContaining('either is enough'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();

      await _pump(
        tester,
        AppRole.safetyOfficer,
        VideoDetailScreen(
          key: UniqueKey(),
          organizationId: _org,
          videoId: 'vid-1',
          service: _FakeService(detailData: detail(canManage: false)),
        ),
      );
      expect(find.text('Record decision'), findsNothing);
      expect(find.text('New version'), findsNothing);
    });
  });

  group('R4 completion — content governance (Area A)', () {
    Map<String, Object?> draftDetail({
      String? description,
      List<String> objectives = const [],
      Map<String, Object?>? archived,
      String status = 'draft',
    }) => {
      'video': {
        'videoId': 'vid-1',
        'title': 'SYNTHETIC video',
        'siteId': 'site-1',
        'activityNames': ['SYNTHETIC remove roof'],
        'latestVersionNumber': 1,
        'latestStatus': status,
        'published': null,
        'reviewRequired': null,
        'archived': archived,
      },
      'canManage': true,
      'names': const <String, String>{},
      'versions': [
        {
          'versionId': 'ver-1',
          'versionNumber': 1,
          'status': status,
          'description': description,
          'learningObjectives': objectives,
          'languages': {
            'en': {
              'fileName': 'en.mp4',
              'sizeBytes': 10,
              'sha256': 'x',
              'durationSeconds': 100,
            },
          },
          'brief': {'activities': const <Object>[]},
        },
      ],
      'history': const <Object>[],
    };

    Future<_FakeService> openDetail(
      WidgetTester tester,
      Map<String, Object?> data,
    ) async {
      final service = _FakeService(detailData: data);
      await _pump(
        tester,
        AppRole.admin,
        VideoDetailScreen(
          key: UniqueKey(),
          organizationId: _org,
          videoId: 'vid-1',
          service: service,
        ),
      );
      return service;
    }

    testWidgets('a draft cannot be sent for review until it has a '
        'description and objectives; the Admin adds them', (tester) async {
      final service = await openDetail(tester, draftDetail());
      expect(find.text('Send for in-person review'), findsNothing);
      expect(find.text('No description yet'), findsOneWidget);
      await tester.tap(find.text('Add description and objectives'));
      await tester.pumpAndSettle();
      expect(find.text('Save details'), findsOneWidget);
      // Nothing entered: cannot save.
      expect(
        tester
            .widget<ElevatedButton>(
              find.widgetWithText(ElevatedButton, 'Save details'),
            )
            .onPressed,
        isNull,
      );
      final fields = find.byType(TextField);
      await tester.enterText(fields.at(0), 'SYNTHETIC roof hazards');
      await tester.enterText(
        fields.at(1),
        'SYNTHETIC name the hazards\n\nSYNTHETIC wear the harness',
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save details'));
      await tester.pumpAndSettle();
      expect(service.calls, [
        'details:SYNTHETIC roof hazards:SYNTHETIC name the hazards|'
            'SYNTHETIC wear the harness',
      ]);
    });

    testWidgets('with details, the version shows them and can be sent for '
        'review', (tester) async {
      await openDetail(
        tester,
        draftDetail(
          description: 'SYNTHETIC roof hazards',
          objectives: ['SYNTHETIC name the hazards'],
        ),
      );
      expect(find.text('SYNTHETIC roof hazards'), findsOneWidget);
      expect(
        find.text('Objective: SYNTHETIC name the hazards'),
        findsOneWidget,
      );
      expect(find.text('Send for in-person review'), findsOneWidget);
      expect(find.text('Edit description and objectives'), findsOneWidget);
    });

    testWidgets('an archived video says so, keeps its history, and can be '
        'restored with a reason', (tester) async {
      final service = await openDetail(
        tester,
        draftDetail(
          status: 'withdrawn',
          archived: {'reason': 'SYNTHETIC replaced', 'by': 'admin-1'},
        ),
      );
      expect(find.text('Archived'), findsOneWidget);
      expect(
        find.textContaining('every version, decision and history'),
        findsOneWidget,
      );
      expect(find.text('New version'), findsNothing);
      await tester.tap(find.text('Restore to the library'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'SYNTHETIC needed again');
      await tester.pump();
      await tester.tap(find.text('Restore'));
      await tester.pumpAndSettle();
      expect(service.calls, ['restore:SYNTHETIC needed again']);
    });

    testWidgets('a finished, unpublished video can be archived', (
      tester,
    ) async {
      final service = await openDetail(
        tester,
        draftDetail(status: 'withdrawn'),
      );
      await tester.tap(find.text('Archive'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'SYNTHETIC obsolete');
      await tester.pump();
      await tester.tap(find.widgetWithText(ElevatedButton, 'Archive'));
      await tester.pumpAndSettle();
      expect(service.calls, ['archive:SYNTHETIC obsolete']);
    });

    testWidgets('the Admin sees upcoming work to prepare learning for — '
        'counts, never names — and filters archived videos', (tester) async {
      final firestore = FakeFirebaseFirestore();
      await firestore.doc('organizations/$_org').set({
        'name': 'SYNTHETIC org',
        'code': 'ALPHA',
        'status': 'active',
      });
      await firestore.doc('organizations/$_org/projects/p-1').set({
        'organizationId': _org,
        'name': 'SYNTHETIC project',
        'code': 'P1',
        'status': 'active',
      });
      await firestore.doc('organizations/$_org/sites/site-1').set({
        'organizationId': _org,
        'projectId': 'p-1',
        'name': 'SYNTHETIC site',
        'code': 'S1',
        'status': 'active',
      });
      final service = _FakeService()
        ..queueData = [
          {
            'siteId': 'site-1',
            'siteName': 'SYNTHETIC site',
            'activityItemId': 'act-1',
            'activityName': 'SYNTHETIC remove roof',
            'firstScheduledDay': '2026-12-02',
            'daysUntil': 1,
            'peopleCount': 3,
            'state': 'noVideo',
          },
          {
            'siteId': 'site-1',
            'siteName': 'SYNTHETIC site',
            'activityItemId': 'act-2',
            'activityName': 'SYNTHETIC scaffold',
            'firstScheduledDay': '2026-12-04',
            'daysUntil': 3,
            'peopleCount': 1,
            'state': 'languageGap',
            'missingLanguages': ['sw'],
          },
        ]
        ..workspaceData = {
          'siteId': 'site-1',
          'siteName': 'SYNTHETIC site',
          'canManage': true,
          'baseline': {'versionNumber': 2},
          'activities': const <Object>[],
          'videos': [
            {
              'videoId': 'vid-a',
              'title': 'SYNTHETIC active video',
              'activityNames': ['SYNTHETIC remove roof'],
              'latestStatus': 'draft',
              'latestVersionNumber': 1,
            },
            {
              'videoId': 'vid-b',
              'title': 'SYNTHETIC old video',
              'activityNames': ['SYNTHETIC remove roof'],
              'latestStatus': 'withdrawn',
              'latestVersionNumber': 1,
              'archived': {'reason': 'SYNTHETIC replaced'},
            },
          ],
        };
      await _pump(
        tester,
        AppRole.admin,
        VideoLibraryScreen(
          service: service,
          organizationRepository: OrganizationRepository(
            firestoreService: FirestoreService(firestore: firestore),
          ),
          siteRepositoryFor: (organizationId) => SiteRepository(
            firestoreService: FirestoreService(firestore: firestore),
            organizationId: organizationId,
          ),
          projectRepositoryFor: (organizationId) => ProjectRepository(
            firestoreService: FirestoreService(firestore: firestore),
            organizationId: organizationId,
          ),
          contentIssueService: _NoIssues(),
        ),
      );
      // The only organization is chosen automatically — no tap needed.
      await tester.pumpAndSettle();
      expect(
        find.text('Learning to prepare for upcoming work (2)'),
        findsOneWidget,
      );
      expect(
        find.textContaining(
          'SYNTHETIC remove roof · SYNTHETIC site — No video yet. '
          'Scheduled tomorrow; 3 people.',
        ),
        findsOneWidget,
      );
      expect(find.textContaining('Missing Kiswahili'), findsOneWidget);
      expect(find.textContaining('The work is not blocked'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('video-site-folder-site-1')));
      await tester.pumpAndSettle();
      expect(find.text('SYNTHETIC active video'), findsOneWidget);
      expect(find.text('SYNTHETIC old video'), findsNothing);
      await tester.tap(find.text('Archived videos'));
      await tester.pumpAndSettle();
      expect(find.text('SYNTHETIC old video'), findsOneWidget);
      expect(find.text('SYNTHETIC active video'), findsNothing);
      expect(find.text('Archived: SYNTHETIC replaced'), findsOneWidget);
    });
  });

  group('R4 completion — learning compliance (Area E)', () {
    final data = <Object?, Object?>{
      'canRaiseFindings': true,
      'sites': [
        {
          'siteId': 'site-1',
          'siteName': 'SYNTHETIC site',
          'counts': {
            'outstanding': 1,
            'completedByVideo': 2,
            'completedInPerson': 1,
            'inPersonVideoStillDue': 1,
          },
        },
      ],
      'activities': [
        {
          'siteId': 'site-1',
          'siteName': 'SYNTHETIC site',
          'activityItemId': 'act-1',
          'activityName': 'SYNTHETIC remove roof',
          'onCurrentBaseline': true,
          'counts': {
            'outstanding': 1,
            'completedByVideo': 2,
            'completedInPerson': 1,
            'inPersonVideoStillDue': 1,
          },
          'video': {
            'videoId': 'vid-1',
            'title': 'SYNTHETIC video',
            'missingLanguages': ['sw'],
          },
          'openConcerns': {'unsuitable': 1, 'language': 1},
          'openP1Issues': 1,
          'nextEntry': {'scheduleId': 's-1', 'entryId': 'e-1'},
        },
      ],
      'workers': [
        {
          'uid': 'w-2',
          'name': 'SYNTHETIC Baraka',
          'counts': {'completedInPerson': 1},
          'outstanding': <String>[],
          'inPersonVideoDue': ['SYNTHETIC remove roof'],
        },
      ],
      'languageGaps': {
        'activitiesMissingALanguage': 1,
        'openLanguageConcerns': 1,
      },
    };

    testWidgets('the Safety Officer sees video and in-person completion '
        'apart, language gaps, concerns and P1 issues; per person too', (
      tester,
    ) async {
      await _pump(
        tester,
        AppRole.safetyOfficer,
        BriefingsScreen(
          service: _FakeService(
            crew: const {
              'siteId': 'site-1',
              'canRecordAlternative': false,
              'canAssist': false,
              'briefings': [],
              'names': {},
            },
          )..complianceData = data,
          siteRepository: await _sites(),
        ),
      );
      expect(find.text('Learning compliance'), findsOneWidget);
      expect(find.text('2 completed by video'), findsOneWidget);
      expect(
        find.text('1 briefed in person (1 with the video still due)'),
        findsOneWidget,
      );
      expect(find.text('No Kiswahili'), findsOneWidget);
      expect(find.text('1 open P1 issue(s)'), findsOneWidget);
      expect(
        find.text('1 content concern(s) · 1 language concern(s)'),
        findsOneWidget,
      );
      expect(find.text('Raise content finding'), findsOneWidget);
      await tester.tap(find.text('Person'));
      await tester.pumpAndSettle();
      expect(
        find.text('Video still due: SYNTHETIC remove roof'),
        findsOneWidget,
      );
    });

    testWidgets('a Site Manager reads it without the finding action; '
        'workers do not see it', (tester) async {
      await _pump(
        tester,
        AppRole.siteManager,
        BriefingsScreen(
          service: _FakeService(
            crew: const {
              'siteId': 'site-1',
              'canRecordAlternative': false,
              'canAssist': false,
              'briefings': [],
              'names': {},
            },
          )..complianceData = {...data, 'canRaiseFindings': false},
          siteRepository: await _sites(),
        ),
      );
      expect(find.text('Learning compliance'), findsOneWidget);
      expect(find.text('Raise content finding'), findsNothing);
    });

    testWidgets('workers do not see compliance', (tester) async {
      await _pump(
        tester,
        AppRole.worker,
        BriefingsScreen(
          service: _FakeService(mine: [_briefing()]),
          siteRepository: await _sites(),
        ),
      );
      expect(find.text('Learning compliance'), findsNothing);
    });
  });

  group('separate briefing acknowledgement and language', () {
    testWidgets('an in-person briefing shows its OWN statements, never the '
        'video ones', (tester) async {
      await _pump(
        tester,
        AppRole.worker,
        LearningPlayerScreen(
          organizationId: _org,
          item: BriefingItem.fromMap(_briefing(video: false)),
          alternativeBriefing: const PendingAlternativeBriefing(
            briefingId: 'b-1',
            deliveredBy: 'foreman-1',
            content: {'name': 'SYNTHETIC', 'ahas': []},
          ),
          service: _FakeService(),
        ),
      );
      expect(
        find.text(briefingAckStatements['receivedInPerson']!),
        findsOneWidget,
      );
      expect(find.text(ackStatements['received']!), findsNothing);
    });

    testWidgets('a worker can say the video is not in their language', (
      tester,
    ) async {
      final service = _FakeService();
      final englishOnly = {
        ..._briefing(),
        'video': {
          'videoId': 'vid-1',
          'versionId': 'ver-1',
          'versionNumber': 1,
          'title': 'SYNTHETIC',
          'languages': {
            'en': {'durationSeconds': 100},
          },
          'coverage': <String, Object?>{},
        },
      };
      await _pump(
        tester,
        AppRole.worker,
        LearningPlayerScreen(
          organizationId: _org,
          item: BriefingItem.fromMap(englishOnly),
          service: service,
        ),
      );
      await tester.tap(find.text('I need it in Kiswahili'));
      await tester.pumpAndSettle();
      expect(service.calls, ['concern:sw']);
      expect(find.textContaining('in-person briefing'), findsOneWidget);
    });
  });

  group('learning concerns screen', () {
    final concern = {
      'concernId': 'c-1',
      'kind': 'languageUnavailable',
      'requestedLanguage': 'sw',
      'text': 'I need this video in Kiswahili.',
      'status': 'open',
      'raisedBy': 'w-1',
      'subject': {'kind': 'video', 'title': 'SYNTHETIC video'},
    };

    testWidgets('the Safety Officer reviews and answers', (tester) async {
      final service = _FakeService()
        ..concernData = [concern]
        ..canRespond = true;
      await _pump(
        tester,
        AppRole.safetyOfficer,
        LearningConcernsScreen(service: service),
      );
      expect(find.text('Needs Kiswahili'), findsOneWidget);
      expect(find.text('From Wanjiru Worker'), findsOneWidget);
      expect(find.text('Answer'), findsOneWidget);
    });

    testWidgets('a Site Manager reads only', (tester) async {
      final service = _FakeService()..concernData = [concern];
      await _pump(
        tester,
        AppRole.siteManager,
        LearningConcernsScreen(service: service),
      );
      expect(find.text('From Wanjiru Worker'), findsOneWidget);
      expect(find.text('Answer'), findsNothing);
    });

    testWidgets('the Admin sees no worker concern', (tester) async {
      final service = _FakeService()
        ..concernData = [concern]
        ..canRespond = true;
      await _pump(
        tester,
        AppRole.admin,
        LearningConcernsScreen(service: service),
      );
      expect(find.textContaining('not part of the system'), findsOneWidget);
      expect(find.text('From Wanjiru Worker'), findsNothing);
    });
  });

  group('routes', () {
    test('the Admin reaches the video library only — never briefings or '
        'learning concerns', () {
      String? go(String route) => authRedirect(
        AuthStatus.authenticated,
        route,
        isPlatformAdministrator: true,
      );
      expect(go(AppRoutes.learningVideos), isNull);
      // Learning concerns are operational records about workers.
      expect(go(AppRoutes.learningConcerns), AppRoutes.dashboard);
      expect(go(AppRoutes.briefings), AppRoutes.dashboard);
      expect(
        systemAdministratorRoutes,
        isNot(contains(AppRoutes.learningConcerns)),
      );
    });

    test('Safety Officers and crews reach briefings', () {
      for (final route in [
        AppRoutes.briefings,
        AppRoutes.learningVideos,
        AppRoutes.learningConcerns,
      ]) {
        expect(
          authRedirect(AuthStatus.authenticated, route, isSafetyOfficer: true),
          isNull,
        );
      }
      expect(
        authRedirect(AuthStatus.authenticated, AppRoutes.briefings),
        isNull,
      );
    });
  });
}

class _NoIssues extends SafetyReviewService {
  @override
  Future<({List<LearningContentIssue> issues, bool canRespond})> contentIssues(
    String org,
  ) async => (issues: const <LearningContentIssue>[], canRespond: false);
}
