import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:jva_safety/core/errors/app_exception.dart';
import 'package:jva_safety/core/services/firestore_service.dart';
import 'package:jva_safety/core/services/session_controller.dart';
import 'package:jva_safety/features/authentication/domain/account_status.dart';
import 'package:jva_safety/features/authentication/domain/app_role.dart';
import 'package:jva_safety/features/authentication/domain/membership.dart';
import 'package:jva_safety/features/authentication/domain/user_profile.dart';
import 'package:jva_safety/features/notifications/data/notification_repository.dart';
import 'package:jva_safety/features/notifications/data/notification_service.dart';
import 'package:jva_safety/features/notifications/domain/app_notification.dart';
import 'package:jva_safety/features/notifications/presentation/notifications_screen.dart';
import 'package:jva_safety/routing/app_routes.dart';

import '../../helpers/test_locale.dart';

/// UPGRADE PHASE 2: alerts in the inbox — category, acknowledgement (which
/// only ever means "seen"), the To acknowledge filter and, for the Site
/// Manager and Safety Officer, who has seen an urgent alert.

class _Session extends SessionController {
  _Session(this.role);
  final AppRole role;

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
  Membership? get activeMembership => Membership(
    organizationId: 'org',
    role: role,
    siteIds: const [],
    status: MembershipStatus.active,
  );
}

class _AlertService extends NotificationService {
  final acknowledged = <String>[];
  final read = <String>[];
  final lookups = <String>[];
  Object? refuse;
  AlertAcknowledgements answer = const AlertAcknowledgements(
    recipients: [
      AlertRecipientStatus(uid: 'w1', name: 'Asha'),
      AlertRecipientStatus(uid: 'w2', name: ''),
    ],
  );

  @override
  Future<void> acknowledgeAlert({
    required String organizationId,
    required String notificationId,
  }) async {
    if (refuse != null) throw refuse!;
    acknowledged.add(notificationId);
  }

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
  }) async {}

  @override
  Future<AlertAcknowledgements> alertAcknowledgements({
    required String organizationId,
    required String relatedEntityType,
    required String relatedEntityId,
  }) async {
    lookups.add('$relatedEntityType/$relatedEntityId');
    return answer;
  }
}

Map<String, Object?> _alertDoc({
  required String title,
  required String category,
  required String kind,
  String type = 'hazard',
  String? relatedEntityType = 'hazard',
  String? relatedEntityId = 'h1',
  bool acknowledged = false,
}) => {
  'organizationId': 'org',
  'recipientUid': 'me',
  'type': type,
  'title': title,
  'message': 'Server text for $title',
  'isRead': false,
  'relatedEntityType': ?relatedEntityType,
  'relatedEntityId': ?relatedEntityId,
  'createdAt': Timestamp.now(),
  'alert': {
    'category': category,
    'kind': kind,
    'items': [
      {'key': 'k1', 'label': 'Item one'},
    ],
    'count': 1,
    'open': !acknowledged,
    'acknowledgedAt': acknowledged ? Timestamp.now() : null,
    'escalationLevel': 0,
  },
};

void main() {
  late FakeFirebaseFirestore firestore;

  setUp(() async {
    firestore = FakeFirebaseFirestore();
    await firestore
        .doc('organizations/org/notifications/hz')
        .set(
          _alertDoc(
            title: 'Hazard reported',
            category: 'B',
            kind: 'hazardReported',
          ),
        );
  });

  Future<_AlertService> open(
    WidgetTester tester, {
    AppRole role = AppRole.worker,
  }) async {
    final service = _AlertService();
    await tester.pumpWidget(
      ChangeNotifierProvider<SessionController>(
        create: (_) => _Session(role),
        child: MaterialApp(
          locale: TestLocale.locale,
          supportedLocales: TestLocale.supported,
          localizationsDelegates: TestLocale.delegates,
          builder: TestLocale.builder,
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
    return service;
  }

  group('the alert model', () {
    test('reads the category, kind, items and acknowledgement', () {
      final n = AppNotification.fromMap(
        'x',
        _alertDoc(
          title: 'T',
          category: 'A',
          kind: 'activityBriefing',
          acknowledged: true,
        ),
      );
      expect(n.alert!.category, AlertCategory.activityBriefing);
      expect(n.alert!.kind, 'activityBriefing');
      expect(n.alert!.items, ['Item one']);
      expect(n.alert!.isAcknowledged, isTrue);
      expect(n.alert!.escalated, isFalse);
    });

    test('a malformed or missing alert leaves a plain notification', () {
      final base = _alertDoc(title: 'T', category: 'B', kind: 'x');
      expect(
        AppNotification.fromMap('x', {...base, 'alert': null}).alert,
        isNull,
      );
      expect(
        AppNotification.fromMap('x', {
          ...base,
          'alert': {'category': 'E', 'kind': 'k'},
        }).alert,
        isNull,
      );
      expect(
        AppNotification.fromMap('x', {...base, 'alert': 'B'}).alert,
        isNull,
      );
    });

    test('an escalation follow-up is marked as one', () {
      final n = AppNotification.fromMap(
        'x',
        _alertDoc(title: 'T', category: 'B', kind: 'alertEscalated'),
      );
      expect(n.alert!.escalated, isTrue);
      expect(canViewAlertAcknowledgements(n), isFalse);
    });

    test('activity reminders open the work schedule', () {
      final n = AppNotification.fromMap(
        'x',
        _alertDoc(
          title: 'T',
          category: 'C',
          kind: 'activityReminder',
          type: 'riskAssessment',
          relatedEntityType: 'workSchedule',
        ),
      );
      expect(routeForNotification(n), AppRoutes.workSchedule);
    });
  });

  testWidgets('an urgent alert shows its category and Acknowledge; the '
      'sheet says it does not mean the hazard is controlled', (tester) async {
    final service = await open(tester);
    expect(find.text('Urgent safety alert'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('acknowledge-hz')));
    await tester.pumpAndSettle();

    expect(find.text('Acknowledge this alert?'), findsOneWidget);
    expect(
      find.text('This only records that you have seen it.'),
      findsOneWidget,
    );
    expect(
      find.textContaining('does not mean the hazard is controlled'),
      findsOneWidget,
    );
    expect(find.textContaining('work can continue'), findsOneWidget);
    expect(find.textContaining('Stop Work'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('alert-ack-confirm')));
    await tester.pumpAndSettle();
    expect(service.acknowledged, ['hz']);
    // Acknowledging is its own call; it does not open or mark anything else.
    expect(service.read, isEmpty);
    expect(find.text('Acknowledged'), findsOneWidget);
    expect(find.byKey(const ValueKey('acknowledge-hz')), findsNothing);
  });

  testWidgets('safety alerts and crew briefings are listed apart', (
    tester,
  ) async {
    await firestore
        .doc('organizations/org/notifications/rem')
        .set(
          _alertDoc(
            title: 'Safety reminder: roofing',
            category: 'C',
            kind: 'activityReminder',
            type: 'safetyAlert',
          ),
        );
    await open(tester);
    expect(find.textContaining('Other ('), findsNothing);
    await tester.tap(find.text('Safety alerts (1)'));
    await tester.pumpAndSettle();
    expect(find.text('Hazard reported'), findsOneWidget);
    expect(find.text('Safety reminder: roofing'), findsNothing);
    await tester.tap(find.text('Crew briefings (1)'));
    await tester.pumpAndSettle();
    expect(find.text('Hazard reported'), findsNothing);
    expect(find.text('Safety reminder: roofing'), findsOneWidget);
  });

  testWidgets('a long reminder is opened in full before it can be '
      'acknowledged', (tester) async {
    await firestore.doc('organizations/org/notifications/hz').update({
      'message':
          'Do this:\n${[for (var i = 1; i <= 9; i++) '• Step $i'].join('\n')}',
    });
    await open(tester);
    expect(find.text('Step 4'), findsOneWidget);
    expect(find.text('Step 9'), findsNothing);
    expect(find.byKey(const ValueKey('acknowledge-hz')), findsNothing);
    await tester.ensureVisible(find.byKey(const ValueKey('read-all-hz')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('read-all-hz')));
    await tester.pumpAndSettle();
    expect(find.text('Step 9'), findsOneWidget);
    expect(find.byKey(const ValueKey('acknowledge-hz')), findsOneWidget);
  });

  testWidgets('Cancel records nothing', (tester) async {
    final service = await open(tester);
    await tester.tap(find.byKey(const ValueKey('acknowledge-hz')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(service.acknowledged, isEmpty);
    expect(find.byKey(const ValueKey('acknowledge-hz')), findsOneWidget);
  });

  testWidgets('a briefing or training alert says acknowledging is not '
      'completing it', (tester) async {
    await firestore.doc('organizations/org/notifications/hz').delete();
    await firestore
        .doc('organizations/org/notifications/br')
        .set(
          _alertDoc(
            title: '2 new safety briefings assigned',
            category: 'D',
            kind: 'briefingAssigned',
            type: 'safetyLearning',
            relatedEntityType: 'briefingRequirement',
          ),
        );
    await open(tester);
    expect(find.text('Training & acknowledgement'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('acknowledge-br')));
    await tester.pumpAndSettle();
    expect(
      find.text('It does not count as completing the briefing or training.'),
      findsOneWidget,
    );
    expect(find.textContaining('hazard is controlled'), findsNothing);
  });

  testWidgets('a refused acknowledgement shows unacknowledged again', (
    tester,
  ) async {
    final service = await open(tester);
    service.refuse = const DataException('Not allowed.');
    await tester.tap(find.byKey(const ValueKey('acknowledge-hz')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('alert-ack-confirm')));
    await tester.pumpAndSettle();
    expect(find.text('Not allowed.'), findsOneWidget);
    expect(find.text('Acknowledged'), findsNothing);
    expect(find.byKey(const ValueKey('acknowledge-hz')), findsOneWidget);
  });

  testWidgets('an acknowledged alert shows so, with no button', (tester) async {
    await firestore
        .doc('organizations/org/notifications/hz')
        .set(
          _alertDoc(
            title: 'Hazard reported',
            category: 'B',
            kind: 'hazardReported',
            acknowledged: true,
          ),
        );
    await open(tester);
    expect(find.text('Acknowledged'), findsOneWidget);
    expect(find.byKey(const ValueKey('acknowledge-hz')), findsNothing);
  });

  testWidgets('the To acknowledge filter lists only alerts not yet '
      'acknowledged; a plain notification has no button', (tester) async {
    await firestore.doc('organizations/org/notifications/plain').set({
      'organizationId': 'org',
      'recipientUid': 'me',
      'type': 'system',
      'title': 'Welcome',
      'message': 'Nothing to open',
      'isRead': false,
      'createdAt': Timestamp.now(),
    });
    await open(tester);
    expect(find.byKey(const ValueKey('acknowledge-plain')), findsNothing);
    await tester.tap(find.text('To acknowledge (1)'));
    await tester.pumpAndSettle();
    expect(find.text('Hazard reported'), findsOneWidget);
    expect(find.text('Welcome'), findsNothing);
  });

  testWidgets('with no alerts there is no To acknowledge filter', (
    tester,
  ) async {
    await firestore.doc('organizations/org/notifications/hz').delete();
    await firestore.doc('organizations/org/notifications/plain').set({
      'organizationId': 'org',
      'recipientUid': 'me',
      'type': 'system',
      'title': 'Welcome',
      'message': 'Nothing to open',
      'isRead': false,
      'createdAt': Timestamp.now(),
    });
    await open(tester);
    expect(find.textContaining('To acknowledge'), findsNothing);
  });

  for (final role in AppRole.values) {
    final oversees =
        role == AppRole.siteManager || role == AppRole.safetyOfficer;
    testWidgets('${role.name}: "Who has seen it" '
        '${oversees ? 'is offered' : 'is not offered'} on an urgent alert', (
      tester,
    ) async {
      final service = await open(tester, role: role);
      final button = find.byKey(const ValueKey('who-seen-hz'));
      expect(button, oversees ? findsOneWidget : findsNothing);
      if (!oversees) return;
      await tester.drag(find.byType(ListView).first, const Offset(0, -400));
      await tester.pumpAndSettle();
      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(service.lookups, ['hazard/h1']);
      expect(find.text('0 of 2 acknowledged'), findsOneWidget);
      expect(find.text('Asha'), findsOneWidget);
      expect(find.text('Unnamed person'), findsOneWidget);
      expect(
        find.textContaining('not that the hazard is controlled'),
        findsOne,
      );
    });
  }

  testWidgets('"Who has seen it" is not offered on a non-urgent alert', (
    tester,
  ) async {
    await firestore
        .doc('organizations/org/notifications/hz')
        .set(
          _alertDoc(
            title: 'Briefing',
            category: 'A',
            kind: 'activityBriefing',
            type: 'safetyMeeting',
            relatedEntityType: 'dailyBriefing',
          ),
        );
    await open(tester, role: AppRole.siteManager);
    expect(find.byKey(const ValueKey('who-seen-hz')), findsNothing);
  });

  group('Kiswahili at 320px and 1.3x text', () {
    final sw = TestLocale.sw;

    for (final role in AppRole.values) {
      testWidgets('${role.name}: alert, sheet and filter read in Kiswahili', (
        tester,
      ) async {
        TestLocale.use(const Locale('sw'), scale: 1.3);
        TestLocale.narrowPhone(tester);
        final service = await open(tester, role: role);
        service.refuse = const DataException(
          'This notification is not an alert.',
        );

        expect(find.text(sw.alertCatB), findsOneWidget);
        expect(find.text(sw.alertFilterToAck(1)), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('acknowledge-hz')));
        await tester.pumpAndSettle();
        expect(find.text(sw.alertAckTitle), findsOneWidget);
        expect(find.text(sw.alertAckNotControlled), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('alert-ack-confirm')));
        await tester.pumpAndSettle();
        // Never the raw English service error.
        expect(find.text('This notification is not an alert.'), findsNothing);
        expect(find.text(sw.notifUpdateFailed), findsOneWidget);

        if (role == AppRole.siteManager || role == AppRole.safetyOfficer) {
          await tester.tap(find.byKey(const ValueKey('who-seen-hz')));
          await tester.pumpAndSettle();
          expect(find.text(sw.alertAckSummary(0, 2)), findsOneWidget);
          expect(find.text(sw.alertRecipientUnread), findsNWidgets(2));
        }
        for (final english in [
          'Acknowledge',
          'Urgent safety alert',
          'I have seen it',
          'Who has seen it',
        ]) {
          expect(find.text(english), findsNothing, reason: english);
        }
        expect(tester.takeException(), isNull);
      });
    }
  });
}
