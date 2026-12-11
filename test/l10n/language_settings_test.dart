import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:jva_safety/core/errors/app_exception.dart';
import 'package:jva_safety/core/offline/outbox.dart';
import 'package:jva_safety/core/services/auth_service.dart';
import 'package:jva_safety/core/services/language_controller.dart';
import 'package:jva_safety/core/services/push_notification_service.dart';
import 'package:jva_safety/core/services/session_controller.dart';
import 'package:jva_safety/core/services/theme_controller.dart';
import 'package:jva_safety/features/authentication/domain/account_status.dart';
import 'package:jva_safety/features/authentication/domain/app_role.dart';
import 'package:jva_safety/features/authentication/domain/membership.dart';
import 'package:jva_safety/features/authentication/domain/user_profile.dart';
import 'package:jva_safety/features/settings/presentation/settings_screen.dart';
import 'package:jva_safety/l10n/l10n.dart';

/// A session that behaves like Firestore with its local cache: a save
/// shows in the profile stream AT ONCE (latency compensation), then the
/// "server" ([server], when set) accepts it or refuses it — and a refused
/// write is rolled back in the stream. That is exactly how the original
/// bug looked: switch immediately, revert about two seconds later.
class _FakeSession extends SessionController {
  _FakeSession({required this.role, this.language});

  final AppRole role;
  String? language;
  String uid = 'uid-1';
  final saved = <String>[];

  /// Thrown by the "server" instead of accepting the save.
  AppException? refuseWith;

  /// When set, the server answers only when this completes.
  Completer<void>? server;

  /// Signed out (no profile).
  bool signedOut = false;

  @override
  UserProfile? get profile => signedOut
      ? null
      : UserProfile(
          uid: uid,
          name: 'Amina Otieno',
          email: 'amina@example.com',
          accountStatus: AccountStatus.active,
          platformRole: role == AppRole.admin ? role : null,
          preferredLanguage: language,
        );

  /// A later profile snapshot (e.g. another field changed) — same data.
  void refreshProfile() => notifyListeners();

  @override
  Membership? get activeMembership => role == AppRole.admin
      ? null
      : Membership(
          organizationId: 'org-a',
          role: role,
          status: MembershipStatus.active,
        );

  @override
  String? get activeOrganizationId => null;

  @override
  Future<void> setPreferredLanguage(String code) async {
    if (signedOut) throw const AuthException('Signed out.');
    final before = language;
    // The local cache shows the write immediately.
    language = code;
    notifyListeners();
    await server?.future;
    final refusal = refuseWith;
    if (refusal != null) {
      // Refused by the server: rolled back.
      language = before;
      notifyListeners();
      throw refusal;
    }
    saved.add(code);
  }
}

class _FakePush extends PushNotificationService {
  @override
  Future<PushPermission> permission() async => PushPermission.allowed;
}

class _FakeOutbox extends Outbox {
  _FakeOutbox() : super(isOnline: () => true);

  @override
  List<OutboxEntry> get waiting => const [];

  @override
  List<OutboxEntry> get failed => const [];

  @override
  bool get isOnline => true;
}

void main() {
  late _FakeSession session;
  late LanguageController languages;

  /// Settings inside an app wired exactly like `app.dart`: the locale is
  /// [LanguageController.languageFor] the signed-in profile.
  Future<void> pump(
    WidgetTester tester, {
    AppRole role = AppRole.worker,
    String? language,
    Map<String, Object> device = const {},
    double width = 400,
  }) async {
    tester.view.physicalSize = Size(width, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues(device);
    session = _FakeSession(role: role, language: language);
    languages = LanguageController();
    addTearDown(languages.dispose);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<SessionController>.value(value: session),
          ChangeNotifierProvider<ThemeController>(
            create: (_) => ThemeController(),
          ),
          ChangeNotifierProvider<LanguageController>.value(value: languages),
        ],
        child: Builder(
          builder: (context) {
            final profile = context.watch<SessionController>().profile;
            return MaterialApp(
              locale: context
                  .watch<LanguageController>()
                  .languageFor(profile)
                  .locale,
              supportedLocales: AppLocalizations.supportedLocales,
              localizationsDelegates: appLocalizationsDelegates,
              home: Scaffold(
                body: SettingsScreen(
                  pushService: _FakePush(),
                  isIosBrowser: false,
                  isDesktop: false,
                  authService: AuthService(),
                  outbox: _FakeOutbox(),
                ),
              ),
            );
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  for (final role in AppRole.values) {
    testWidgets('${role.label}: choosing Kiswahili saves it on the profile '
        'and the app switches', (tester) async {
      await pump(tester, role: role);
      // A new user (no choice saved) starts in English.
      expect(find.text('Settings'), findsOneWidget);
      expect(find.text('Language'), findsOneWidget);

      await tester.tap(find.text('Kiswahili'));
      await tester.pumpAndSettle();

      expect(session.saved, ['sw']);
      expect(find.text('Mipangilio'), findsOneWidget);
      expect(find.text('Lugha'), findsOneWidget);
      expect(find.text('Toka'), findsOneWidget, reason: 'Sign Out');
      // Remembered on this device for the next sign-in screen.
      expect(languages.deviceLanguage, AppLanguage.kiswahili);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('a saved choice is restored on another device or session', (
    tester,
  ) async {
    // A fresh device (nothing remembered) and a profile that says Kiswahili.
    await pump(tester, language: 'sw');
    expect(find.text('Mipangilio'), findsOneWidget);
    expect(session.saved, isEmpty, reason: 'restoring never writes');
  });

  testWidgets('an existing choice is never overwritten: English stays '
      'English on a device that last showed Kiswahili', (tester) async {
    await pump(tester, language: 'en', device: {'appLanguage': 'sw'});
    expect(find.text('Settings'), findsOneWidget);
    expect(session.saved, isEmpty);
  });

  testWidgets('switching back to English', (tester) async {
    await pump(tester, language: 'sw');
    await tester.tap(find.text('English'));
    await tester.pumpAndSettle();
    expect(session.saved, ['en']);
    expect(find.text('Settings'), findsOneWidget);
  });

  testWidgets('THE ORIGINAL BUG: no false success — the app does not '
      'switch while the server has not accepted the save', (tester) async {
    await pump(tester);
    session.server = Completer<void>();
    await tester.tap(find.text('Kiswahili'));
    await tester.pump();
    // The local cache already says Kiswahili, but the app stays English
    // and shows that it is saving, with the options locked.
    expect(session.language, 'sw');
    expect(find.text('Settings'), findsOneWidget);
    expect(find.text('Saving your language…'), findsOneWidget);
    await tester.tap(find.text('English'));
    await tester.pump();
    expect(session.saved, isEmpty);
    // The server accepts: now the app switches.
    session.server!.complete();
    await tester.pumpAndSettle();
    expect(session.saved, ['sw']);
    expect(find.text('Mipangilio'), findsOneWidget);
    expect(find.text('Inahifadhi lugha yako…'), findsNothing);
  });

  testWidgets('THE ORIGINAL BUG: a refused save (permission-denied) keeps '
      'the previous language and says it was refused, not "connection"', (
    tester,
  ) async {
    await pump(tester);
    session.server = Completer<void>();
    session.refuseWith = const PermissionDeniedException(
      'You do not have permission to do that.',
    );
    await tester.tap(find.text('Kiswahili'));
    await tester.pump();
    expect(find.text('Settings'), findsOneWidget);
    session.server!.complete();
    await tester.pumpAndSettle();
    expect(find.text('Settings'), findsOneWidget);
    expect(find.textContaining("this account isn't allowed"), findsOneWidget);
    expect(find.textContaining('connection'), findsNothing);
    expect(languages.deviceLanguage, isNull);
    // Still English after a later profile snapshot.
    session.refreshProfile();
    await tester.pumpAndSettle();
    expect(find.text('Settings'), findsOneWidget);
  });

  testWidgets('a network failure keeps the previous language and says so', (
    tester,
  ) async {
    await pump(tester);
    session.refuseWith = const NetworkException('Network error.');
    await tester.tap(find.text('Kiswahili'));
    await tester.pumpAndSettle();
    expect(find.text('Settings'), findsOneWidget);
    expect(find.textContaining("You're offline"), findsOneWidget);
  });

  testWidgets('any other failure: a plain "try again", previous language '
      'kept', (tester) async {
    await pump(tester);
    session.refuseWith = const DataException('Something went wrong.');
    await tester.tap(find.text('Kiswahili'));
    await tester.pumpAndSettle();
    expect(find.text('Settings'), findsOneWidget);
    expect(
      find.text("Couldn't save your language. Please try again."),
      findsOneWidget,
    );
  });

  testWidgets('the saved language stays after later profile refreshes', (
    tester,
  ) async {
    await pump(tester);
    await tester.tap(find.text('Kiswahili'));
    await tester.pumpAndSettle();
    for (var i = 0; i < 3; i++) {
      session.refreshProfile();
      await tester.pumpAndSettle();
      expect(find.text('Mipangilio'), findsOneWidget);
    }
  });

  testWidgets('session change mid-save: the next person never inherits it, '
      'and it is not remembered on the device', (tester) async {
    await pump(tester);
    session.server = Completer<void>();
    await tester.tap(find.text('Kiswahili'));
    await tester.pump();
    // Someone else signs in on this device before the server answers.
    session.uid = 'uid-2';
    session.language = null;
    session.refreshProfile();
    await tester.pump();
    session.server!.complete();
    await tester.pumpAndSettle();
    expect(find.text('Settings'), findsOneWidget);
    expect(languages.deviceLanguage, isNull);
  });

  testWidgets('the language options are plain text: no symbols', (
    tester,
  ) async {
    await pump(tester);
    expect(find.byIcon(Icons.translate), findsNothing);
    final rows = find.ancestor(
      of: find.text('Kiswahili'),
      matching: find.byType(InkWell),
    );
    expect(
      find.descendant(of: rows.first, matching: find.byType(Icon)),
      findsOneWidget,
      reason: 'only the selection circle',
    );
  });

  testWidgets('Kiswahili Settings fits a 320px phone', (tester) async {
    await pump(tester, language: 'sw', width: 320);
    expect(tester.takeException(), isNull);
    expect(find.text('Mipangilio'), findsOneWidget);
  });
}
