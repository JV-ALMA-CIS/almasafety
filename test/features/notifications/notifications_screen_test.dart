import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:jva_safety/features/notifications/domain/app_notification.dart';
import 'package:jva_safety/core/widgets/async_error_view.dart';
import 'package:jva_safety/core/errors/app_exception.dart';
import 'package:jva_safety/core/services/firestore_service.dart';
import 'package:jva_safety/core/services/session_controller.dart';
import 'package:jva_safety/features/authentication/domain/account_status.dart';
import 'package:jva_safety/features/authentication/domain/app_role.dart';
import 'package:jva_safety/features/authentication/domain/membership.dart';
import 'package:jva_safety/features/authentication/domain/user_profile.dart';
import 'package:jva_safety/features/notifications/data/notification_repository.dart';
import 'package:jva_safety/features/notifications/data/notification_service.dart';
import 'package:jva_safety/features/notifications/domain/notification_type.dart';
import 'package:jva_safety/features/notifications/presentation/notifications_screen.dart';
import 'package:jva_safety/l10n/l10n.dart';
import 'package:jva_safety/l10n/safety_labels.dart';

import '../../helpers/test_locale.dart';

class _Session extends SessionController {
  _Session({this.role = AppRole.siteManager, this.hasOrganization = true});

  final AppRole role;
  final bool hasOrganization;

  @override
  UserProfile? get profile => const UserProfile(
    uid: 'me',
    name: 'Eston',
    email: 'e@example.com',
    accountStatus: AccountStatus.active,
  );

  @override
  String? get activeOrganizationId => hasOrganization ? 'org' : null;

  @override
  Membership? get activeMembership => Membership(
    organizationId: 'org',
    role: role,
    siteIds: [],
    status: MembershipStatus.active,
  );
}

/// A server that answers only when told to — like a slow connection or a
/// function starting up.
class _SlowService extends NotificationService {
  final pending = <Completer<void>>[];
  final pendingAll = <Completer<void>>[];

  @override
  Future<void> markAllNotificationsRead({required String organizationId}) {
    final completer = Completer<void>();
    pendingAll.add(completer);
    return completer.future;
  }

  @override
  Future<void> markNotificationRead({
    required String organizationId,
    required String notificationId,
  }) {
    final completer = Completer<void>();
    pending.add(completer);
    return completer.future;
  }
}

/// An inbox whose first subscription is DENIED; later ones succeed.
class _FlakyRepository extends NotificationRepository {
  _FlakyRepository(FakeFirebaseFirestore db)
    : super(
        firestoreService: FirestoreService(firestore: db),
        organizationId: 'org',
      );
  int failures = 1;

  @override
  Stream<List<AppNotification>> watchForRecipient(String recipientUid) {
    if (failures > 0) {
      failures--;
      return Stream.error(
        FirebaseException(plugin: 'cloud_firestore', code: 'permission-denied'),
      );
    }
    return super.watchForRecipient(recipientUid);
  }
}

void main() {
  late FakeFirebaseFirestore firestore;

  setUp(() async {
    firestore = FakeFirebaseFirestore();
    await firestore.doc('organizations/org/notifications/n1').set({
      'organizationId': 'org',
      'recipientUid': 'me',
      'type': 'system',
      'title': 'Welcome',
      'message': 'Nothing to open',
      'isRead': false,
      'createdAt': Timestamp.now(),
    });
  });

  Future<_SlowService> open(
    WidgetTester tester, {
    AppRole role = AppRole.siteManager,
    bool hasOrganization = true,
  }) async {
    final service = _SlowService();
    await tester.pumpWidget(
      ChangeNotifierProvider<SessionController>(
        create: (_) => _Session(role: role, hasOrganization: hasOrganization),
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

  testWidgets('a failed inbox shows the reason and Retry, never "no '
      'notifications"', (tester) async {
    await tester.pumpWidget(
      ChangeNotifierProvider<SessionController>(
        create: (_) => _Session(),
        child: MaterialApp(
          home: NotificationsScreen(
            repository: _FlakyRepository(firestore),
            service: _SlowService(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(AsyncErrorView), findsOneWidget);
    expect(find.text('Welcome'), findsNothing);
    expect(find.textContaining('No notifications'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('async-error-retry')));
    await tester.pumpAndSettle();
    expect(find.byType(AsyncErrorView), findsNothing);
    expect(find.text('Welcome'), findsOneWidget);
  });

  testWidgets('a tapped notification shows as read at once, without '
      'waiting for the server', (tester) async {
    final service = await open(tester);
    expect(find.text('1 unread'), findsOneWidget);

    await tester.tap(find.text('Welcome'));
    await tester.pump();

    // The server has not answered yet…
    expect(service.pending.single.isCompleted, isFalse);
    // …but the screen has already moved on.
    expect(find.text('All caught up'), findsOneWidget);
    expect(find.text('New'), findsNothing);
    service.pending.single.complete();
  });

  testWidgets('if the server refuses, it shows as unread again', (
    tester,
  ) async {
    final service = await open(tester);
    await tester.tap(find.text('Welcome'));
    await tester.pump();
    service.pending.single.completeError(
      const DataException('Could not mark it read.'),
    );
    await tester.pumpAndSettle();
    expect(find.text('1 unread'), findsOneWidget);
    expect(find.text('Could not mark it read.'), findsOneWidget);
  });

  testWidgets('notifications are grouped by day, each with its time', (
    tester,
  ) async {
    final now = DateTime.now();
    final yesterday = DateTime(now.year, now.month, now.day - 1, 9, 5);
    await firestore.doc('organizations/org/notifications/n2').set({
      'organizationId': 'org',
      'recipientUid': 'me',
      'type': 'safetyAlert',
      'title': 'Crane lift',
      'message': 'Keep clear',
      'isRead': true,
      'createdAt': Timestamp.fromDate(yesterday),
    });
    await open(tester);
    expect(find.text('Today'), findsOneWidget);
    expect(find.text('Yesterday'), findsOneWidget);
    expect(find.text('1 new'), findsOneWidget);
    expect(find.textContaining('09:05'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('Today')).dy,
      lessThan(tester.getTopLeft(find.text('Yesterday')).dy),
    );
  });

  testWidgets('the Unread filter hides what has been read', (tester) async {
    await firestore.doc('organizations/org/notifications/n2').set({
      'organizationId': 'org',
      'recipientUid': 'me',
      'type': 'system',
      'title': 'Old news',
      'message': 'Already seen',
      'isRead': true,
      'createdAt': Timestamp.now(),
    });
    await open(tester);
    expect(find.text('Old news'), findsOneWidget);
    await tester.tap(find.text('Unread (1)'));
    await tester.pumpAndSettle();
    expect(find.text('Old news'), findsNothing);
    expect(find.text('Welcome'), findsOneWidget);
  });

  testWidgets('Mark all read is instant, and undone if the server refuses', (
    tester,
  ) async {
    final service = await open(tester);
    await tester.tap(find.text('Mark all read'));
    await tester.pump();
    expect(service.pendingAll.single.isCompleted, isFalse);
    expect(find.text('All caught up'), findsOneWidget);

    service.pendingAll.single.completeError(
      const DataException('Could not mark them read.'),
    );
    await tester.pumpAndSettle();
    expect(find.text('1 unread'), findsOneWidget);
    expect(find.text('Could not mark them read.'), findsOneWidget);
  });

  group('day labels', () {
    final now = DateTime(2026, 11, 16, 15); // a Monday
    test('today, yesterday, this week, then the date', () {
      expect(notificationDayLabel(DateTime(2026, 11, 16, 0, 1), now), 'Today');
      expect(notificationDayLabel(null, now), 'Today');
      expect(
        notificationDayLabel(DateTime(2026, 11, 15, 23), now),
        'Yesterday',
      );
      expect(notificationDayLabel(DateTime(2026, 11, 12), now), 'Thursday');
      expect(notificationDayLabel(DateTime(2026, 11, 9), now), 'Mon 9 Nov');
      expect(
        notificationDayLabel(DateTime(2025, 12, 31), now),
        'Wed 31 Dec 2025',
      );
    });
    test('time is 24-hour', () {
      expect(notificationTime(DateTime(2026, 11, 16, 7, 3)), '07:03');
      expect(notificationTime(null), 'now');
    });
  });

  group('Kiswahili (PHASE 3c)', () {
    final sw = TestLocale.sw;

    Future<void> addOld(int daysAgo, String type, String title) {
      final now = DateTime.now();
      return firestore.doc('organizations/org/notifications/$title').set({
        'organizationId': 'org',
        'recipientUid': 'me',
        'type': type,
        'title': title,
        'message': 'Server text for $title',
        'isRead': true,
        'createdAt': Timestamp.fromDate(
          DateTime(now.year, now.month, now.day - daysAgo, 9, 5),
        ),
      });
    }

    for (final role in AppRole.values) {
      testWidgets('${role.name}: the inbox reads in Kiswahili at 320px and '
          '1.3x text; server titles and messages are shown as written', (
        tester,
      ) async {
        TestLocale.use(const Locale('sw'), scale: 1.3);
        TestLocale.narrowPhone(tester);
        await addOld(1, 'stopWork', 'Stop on deck 3');
        await addOld(3, 'hazard', 'Loose rail');
        await addOld(20, 'safetyAlert', 'Crane lift');
        await open(tester, role: role);

        expect(find.text(sw.navNotifications), findsOneWidget);
        expect(find.text(sw.notifUnread(1)), findsOneWidget);
        expect(find.text(sw.notifMarkAllRead), findsOneWidget);
        expect(find.text(sw.notifFilterAll(4)), findsOneWidget);
        expect(find.text(sw.notifFilterUnread(1)), findsOneWidget);
        expect(find.text(sw.notifToday), findsOneWidget);
        expect(find.text(sw.notifDayNew(1)), findsOneWidget);
        expect(find.text(sw.notifNew), findsOneWidget);
        expect(find.text('Welcome'), findsOneWidget);
        expect(find.text('Nothing to open'), findsOneWidget);
        expect(find.textContaining('${sw.notifTypeSystem} · '), findsOne);

        await tester.scrollUntilVisible(find.text('Crane lift'), 200);
        await tester.pumpAndSettle();
        expect(find.text(sw.notifYesterday), findsOneWidget);
        expect(find.text('${sw.notifTypeStopWork} · 09:05'), findsOneWidget);
        expect(find.text('${sw.notifTypeHazard} · 09:05'), findsOneWidget);
        expect(find.text('${sw.notifTypeSafetyAlert} · 09:05'), findsOneWidget);
        expect(find.text('Server text for Crane lift'), findsOneWidget);
        final now = DateTime.now();
        final threeAgo = DateTime(now.year, now.month, now.day - 3, 9, 5);
        final twentyAgo = DateTime(now.year, now.month, now.day - 20, 9, 5);
        expect(
          find.text(DateFormat('EEEE', 'sw').format(threeAgo)),
          findsOneWidget,
        );
        expect(
          find.text(
            DateFormat(
              twentyAgo.year == now.year ? 'EEE d MMM' : 'EEE d MMM y',
              'sw',
            ).format(twentyAgo),
          ),
          findsOneWidget,
        );
        for (final english in ['Today', 'Yesterday', 'New', 'Mark all read']) {
          expect(find.text(english), findsNothing, reason: english);
        }
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('read and unread states: Mark all read, the Unread filter '
        'and its empty state', (tester) async {
      TestLocale.use(const Locale('sw'), scale: 1.3);
      TestLocale.narrowPhone(tester);
      final service = await open(tester, role: AppRole.worker);
      await tester.tap(find.text(sw.notifMarkAllRead));
      await tester.pump();
      expect(find.text(sw.notifAllCaughtUp), findsOneWidget);
      expect(find.text(sw.notifNew), findsNothing);
      service.pendingAll.single.complete();
      await tester.pumpAndSettle();
      await tester.tap(find.text(sw.notifFilterUnread(0)));
      await tester.pumpAndSettle();
      expect(find.text(sw.notifNoUnread), findsOneWidget);
      expect(find.text('Welcome'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    for (final (error, expected) in [
      (const DataException('Could not mark it read.'), sw.notifUpdateFailed),
      (
        const DataException(
          'Cannot reach the safety service right now. Please try again.',
        ),
        sw.notifUpdateFailed,
      ),
      (const NetworkException('Socket closed.'), sw.errorNetwork),
      (const PermissionDeniedException('Nope.'), sw.errorPermissionDenied),
    ]) {
      testWidgets('a refused read shows unread again, in Kiswahili and never '
          'raw: ${error.message}', (tester) async {
        TestLocale.use(const Locale('sw'), scale: 1.3);
        TestLocale.narrowPhone(tester);
        final service = await open(tester, role: AppRole.foreman);
        await tester.tap(find.text('Welcome'));
        await tester.pump();
        expect(find.text(sw.notifAllCaughtUp), findsOneWidget);
        service.pending.single.completeError(error);
        await tester.pumpAndSettle();
        expect(find.text(sw.notifUnread(1)), findsOneWidget);
        expect(find.text(expected), findsOneWidget);
        expect(find.text(error.message), findsNothing);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('an empty inbox reads in Kiswahili', (tester) async {
      TestLocale.use(const Locale('sw'), scale: 1.3);
      TestLocale.narrowPhone(tester);
      await firestore.doc('organizations/org/notifications/n1').delete();
      await open(tester, role: AppRole.safetyOfficer);
      expect(find.text(sw.notifNone), findsOneWidget);
      expect(find.text(sw.notifAllCaughtUp), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('no organization yet reads in Kiswahili', (tester) async {
      TestLocale.use(const Locale('sw'), scale: 1.3);
      TestLocale.narrowPhone(tester);
      await open(tester, role: AppRole.admin, hasOrganization: false);
      expect(find.text(sw.notifNoOrg), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('English at 320px and 1.3x text is unchanged', (tester) async {
      TestLocale.use(const Locale('en'), scale: 1.3);
      TestLocale.narrowPhone(tester);
      await addOld(1, 'stopWork', 'Stop on deck 3');
      await open(tester, role: AppRole.worker);
      expect(find.text('Notifications'), findsOneWidget);
      expect(find.text('1 unread'), findsOneWidget);
      expect(find.text('All (2)'), findsOneWidget);
      expect(find.text('Today'), findsOneWidget);
      expect(find.text('Yesterday'), findsOneWidget);
      expect(find.text('Stop Work · 09:05'), findsOneWidget);
      expect(find.text('New'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    group('helpers', () {
      final en = lookupAppLocalizations(const Locale('en'));
      final now = DateTime(2026, 11, 16, 15); // a Monday
      setUpAll(() => initializeDateFormatting('sw'));

      test('day labels: English unchanged; Kiswahili names', () {
        for (final d in [
          DateTime(2026, 11, 16, 0, 1),
          DateTime(2026, 11, 15, 23),
          DateTime(2026, 11, 12),
          DateTime(2026, 11, 9),
          DateTime(2025, 12, 31),
        ]) {
          expect(
            localizedNotificationDayLabel(en, d, now),
            notificationDayLabel(d, now),
          );
        }
        expect(localizedNotificationDayLabel(sw, null, now), 'Leo');
        expect(
          localizedNotificationDayLabel(sw, DateTime(2026, 11, 15, 23), now),
          'Jana',
        );
        expect(
          localizedNotificationDayLabel(sw, DateTime(2026, 11, 12), now),
          DateFormat('EEEE', 'sw').format(DateTime(2026, 11, 12)),
        );
        expect(
          localizedNotificationDayLabel(sw, DateTime(2026, 11, 12), now),
          isNot('Thursday'),
        );
        expect(
          localizedNotificationDayLabel(sw, DateTime(2025, 12, 31), now),
          allOf(contains('31'), contains('2025'), isNot(contains('Wed'))),
        );
      });

      test('times stay 24-hour; only "now" is translated', () {
        expect(localizedNotificationTime(en, null), 'now');
        expect(localizedNotificationTime(sw, null), 'sasa');
        expect(
          localizedNotificationTime(sw, DateTime(2026, 11, 16, 7, 3)),
          '07:03',
        );
      });

      test('types: English is the model label', () {
        for (final t in AppNotificationType.values) {
          expect(localizedNotificationType(en, t), t.label);
          expect(localizedNotificationType(sw, t), isNot(t.label));
        }
      });

      test('errors: English word for word, Kiswahili never raw', () {
        const raw = DataException('Some server reason.');
        expect(localizedNotificationError(en, raw), raw.message);
        expect(localizedNotificationError(sw, raw), sw.notifUpdateFailed);
        expect(
          localizedNotificationError(sw, const AuthException('x')),
          sw.errorSignIn,
        );
      });
    });
  });
}
