// P2a: recording that a notification was opened / clicked. Telemetry only —
// separate from read state and never learning evidence.
import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:jva_safety/core/offline/outbox.dart';
import 'package:jva_safety/core/services/firestore_service.dart';
import 'package:jva_safety/core/services/notification_tap_handler.dart';
import 'package:jva_safety/core/services/session_controller.dart';
import 'package:jva_safety/features/authentication/domain/account_status.dart';
import 'package:jva_safety/features/authentication/domain/app_role.dart';
import 'package:jva_safety/features/authentication/domain/membership.dart';
import 'package:jva_safety/features/authentication/domain/user_profile.dart';
import 'package:jva_safety/features/notifications/data/notification_repository.dart';
import 'package:jva_safety/features/notifications/data/notification_service.dart';
import 'package:jva_safety/features/notifications/presentation/notifications_screen.dart';
import 'package:jva_safety/routing/app_routes.dart';

class _Session extends SessionController {
  AuthStatus current = AuthStatus.authenticated;

  @override
  AuthStatus get status => current;

  void become(AuthStatus s) {
    current = s;
    notifyListeners();
  }

  @override
  UserProfile? get profile => const UserProfile(
    uid: 'me',
    name: 'Eston',
    email: 'e@example.com',
    accountStatus: AccountStatus.active,
  );

  @override
  String? get activeOrganizationId => 'org';

  @override
  Membership? get activeMembership => const Membership(
    organizationId: 'org',
    role: AppRole.siteManager,
    siteIds: [],
    status: MembershipStatus.active,
  );
}

class _RecordingService extends NotificationService {
  final read = <String>[];
  final interactions = <Map<String, Object?>>[];

  @override
  Future<void> markNotificationRead({
    required String organizationId,
    required String notificationId,
  }) async => read.add(notificationId);

  @override
  Future<void> recordInteraction({
    required String organizationId,
    required String notificationId,
    required bool clicked,
    String source = 'inbox',
    DateTime? capturedAt,
  }) async => interactions.add({
    'notificationId': notificationId,
    'clicked': clicked,
    'source': source,
  });
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('tapping a notification records it opened, separately from '
      'marking it read', (tester) async {
    final firestore = FakeFirebaseFirestore();
    await firestore.doc('organizations/org/notifications/n1').set({
      'organizationId': 'org',
      'recipientUid': 'me',
      'type': 'system',
      'title': 'Welcome',
      'message': 'Nothing to open',
      'isRead': false,
      'createdAt': Timestamp.now(),
    });
    final service = _RecordingService();
    await tester.pumpWidget(
      ChangeNotifierProvider<SessionController>(
        create: (_) => _Session(),
        child: MaterialApp(
          home: NotificationsScreen(
            repository: NotificationRepository(
              firestoreService: FirestoreService(firestore: firestore),
              organizationId: 'org',
            ),
            service: service,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Welcome'));
    await tester.pump();

    expect(service.read, ['n1']);
    // No page to open: opened, not clicked.
    expect(service.interactions, [
      {'notificationId': 'n1', 'clicked': false, 'source': 'inbox'},
    ]);
  });

  test('an open made without signal is replayed later with the time it '
      'happened on the device', () async {
    var online = false;
    final sent = <Map<String, Object?>>[];
    final outbox = Outbox(
      caller: (name, data) async {
        sent.add({'callable': name, ...data});
        return {'recorded': true};
      },
      currentUid: () => 'me',
      isOnline: () => online,
      preferences: SharedPreferences.getInstance,
    );
    final service = NotificationService(outbox: outbox);
    final tappedAt = DateTime.utc(2026, 11, 30, 5, 1, 2);

    // Never throws, even though it could not be sent now.
    await service.recordInteraction(
      organizationId: 'org',
      notificationId: 'n1',
      clicked: true,
      source: 'push',
      capturedAt: tappedAt,
    );
    expect(sent, isEmpty);
    expect(outbox.waiting, hasLength(1));

    online = true;
    await outbox.flush();
    expect(sent, [
      {
        'callable': 'recordNotificationInteraction',
        'organizationId': 'org',
        'notificationId': 'n1',
        'kinds': ['opened', 'clicked'],
        'source': 'push',
        'capturedAt': '2026-11-30T05:01:02.000Z',
      },
    ]);
    // Only the interaction callable — never a read, playback or
    // acknowledgement call.
    expect(sent.map((s) => s['callable']).toSet(), {
      'recordNotificationInteraction',
    });
  });

  test('without Firebase or an outbox, recording quietly does nothing', () {
    expect(
      NotificationService().recordInteraction(
        organizationId: 'org',
        notificationId: 'n1',
        clicked: false,
      ),
      completes,
    );
  });

  group('push taps', () {
    late _Session session;
    late List<String> opened;
    late List<Map<String, dynamic>> recorded;
    late StreamController<RemoteMessage> taps;

    setUp(() {
      session = _Session()..current = AuthStatus.loading;
      opened = [];
      recorded = [];
      taps = StreamController<RemoteMessage>.broadcast();
    });
    tearDown(() => taps.close());

    NotificationTapHandler handler({RemoteMessage? startedBy}) =>
        NotificationTapHandler(
          session: session,
          go: opened.add,
          initialMessage: () async => startedBy,
          openedApp: taps.stream,
          recordOpen: (data, _) => recorded.add(data),
        );

    test(
      'the open is recorded once, after sign-in, with the push data',
      () async {
        final h = handler(
          startedBy: const RemoteMessage(
            data: {
              'route': '/hazards',
              'notificationId': 'n-9',
              'organizationId': 'org',
            },
          ),
        );
        await h.start();
        expect(recorded, isEmpty);
        session.become(AuthStatus.authenticated);
        expect(opened, [AppRoutes.hazards]);
        expect(recorded.single['notificationId'], 'n-9');
        session.become(AuthStatus.authenticated);
        expect(recorded, hasLength(1));
        h.dispose();
      },
    );

    test('routing is unchanged when there is no recorder', () async {
      session.current = AuthStatus.authenticated;
      final h = NotificationTapHandler(
        session: session,
        go: opened.add,
        initialMessage: () async => null,
        openedApp: taps.stream,
      );
      await h.start();
      taps.add(const RemoteMessage(data: {'route': '/incidents'}));
      await Future<void>.delayed(Duration.zero);
      expect(opened, [AppRoutes.incidents]);
      h.dispose();
    });
  });
}
