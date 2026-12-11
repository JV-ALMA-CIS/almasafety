import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:jva_safety/core/errors/app_exception.dart';
import 'package:jva_safety/core/services/session_controller.dart';
import 'package:jva_safety/features/authentication/domain/account_status.dart';
import 'package:jva_safety/features/authentication/domain/user_profile.dart';
import 'package:jva_safety/features/authentication/presentation/access_denied_screen.dart';
import 'package:jva_safety/features/authentication/presentation/pending_approval_screen.dart';

import '../../helpers/test_locale.dart';

/// A session in a fixed account state.
class _StatusSession extends SessionController {
  _StatusSession(this._fixed, {this.name, this.error});

  final AuthStatus _fixed;
  final String? name;
  final AppException? error;

  @override
  AuthStatus get status => _fixed;

  @override
  UserProfile? get profile => name == null
      ? null
      : UserProfile(
          uid: 'uid-1',
          name: name!,
          email: 'user@example.com',
          accountStatus: AccountStatus.pending,
        );

  @override
  AppException? get lastError => error;
}

void main() {
  Widget wrap(Widget child) {
    return ChangeNotifierProvider<SessionController>(
      create: (_) => SessionController(),
      child: MaterialApp(
        locale: TestLocale.locale,
        supportedLocales: TestLocale.supported,
        localizationsDelegates: TestLocale.delegates,
        builder: TestLocale.builder,
        home: child,
      ),
    );
  }

  group('PendingApprovalScreen', () {
    testWidgets('explains that the account is awaiting review', (tester) async {
      await tester.pumpWidget(wrap(const PendingApprovalScreen()));

      expect(find.text('Account Pending Approval'), findsOneWidget);
      expect(find.textContaining('waiting for review'), findsOneWidget);
    });

    testWidgets('tells the user access arrives without re-signing in', (
      tester,
    ) async {
      // The profile is streamed, so approval takes effect live; the copy
      // must match that behaviour or users will pointlessly re-login.
      await tester.pumpWidget(wrap(const PendingApprovalScreen()));

      expect(find.textContaining('automatically once that happens'), findsOne);
    });

    testWidgets('offers sign-out and nothing that advances the account', (
      tester,
    ) async {
      await tester.pumpWidget(wrap(const PendingApprovalScreen()));

      expect(find.widgetWithText(OutlinedButton, 'Sign out'), findsOneWidget);

      // No affordance that could approve, retry approval, or self-assign.
      for (final forbidden in ['Approve', 'Activate', 'Retry', 'Continue']) {
        expect(
          find.textContaining(forbidden),
          findsNothing,
          reason: 'a pending user must not be offered "$forbidden"',
        );
      }
    });

    testWidgets('sign-out meets the 48px field touch target', (tester) async {
      await tester.pumpWidget(wrap(const PendingApprovalScreen()));

      final button = tester.getSize(
        find.widgetWithText(OutlinedButton, 'Sign out'),
      );

      expect(button.height, greaterThanOrEqualTo(48));
    });

    testWidgets('lays out without overflow on a small mobile viewport', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(wrap(const PendingApprovalScreen()));
      await tester.pump();

      expect(tester.takeException(), isNull);
    });
  });

  group('AccessDeniedScreen', () {
    testWidgets('renders without crashing and offers sign-out', (tester) async {
      // With Firebase unavailable the session sits in `loading`, which maps
      // to the generic fallback copy — the screen must still render.
      await tester.pumpWidget(wrap(const AccessDeniedScreen()));

      expect(find.widgetWithText(OutlinedButton, 'Sign out'), findsOneWidget);
    });

    testWidgets('never tells a user their account is merely pending', (
      tester,
    ) async {
      // Pending users are routed to PendingApprovalScreen instead; this
      // screen is only for suspended, rejected and profile-missing states.
      await tester.pumpWidget(wrap(const AccessDeniedScreen()));

      expect(find.text('Account Pending Approval'), findsNothing);
    });
  });

  group('in Kiswahili at 320px with larger text', () {
    final sw = TestLocale.sw;

    Widget inState(Widget child, SessionController session) =>
        ChangeNotifierProvider<SessionController>.value(
          value: session,
          child: MaterialApp(
            locale: TestLocale.locale,
            supportedLocales: TestLocale.supported,
            localizationsDelegates: TestLocale.delegates,
            builder: TestLocale.builder,
            home: child,
          ),
        );

    void kiswahili(WidgetTester tester) {
      TestLocale.use(const Locale('sw'), scale: 1.3);
      TestLocale.narrowPhone(tester, height: 1400);
    }

    testWidgets('a pending account is thanked by name and told what happens '
        'next', (tester) async {
      kiswahili(tester);
      await tester.pumpWidget(
        inState(
          const PendingApprovalScreen(),
          _StatusSession(AuthStatus.pending, name: 'Amina Otieno'),
        ),
      );
      expect(tester.takeException(), isNull);
      expect(find.text(sw.pendSubtitle), findsOneWidget);
      expect(find.text(sw.pendTitle), findsOneWidget);
      expect(find.text(sw.pendBodyNamed('Amina Otieno')), findsOneWidget);
      expect(find.text(sw.pendNext), findsOneWidget);
      expect(
        find.widgetWithText(OutlinedButton, sw.authSignOut),
        findsOneWidget,
      );
    });

    testWidgets('a pending account with no name', (tester) async {
      kiswahili(tester);
      await tester.pumpWidget(
        inState(
          const PendingApprovalScreen(),
          _StatusSession(AuthStatus.pending),
        ),
      );
      expect(find.text(sw.pendBody), findsOneWidget);
    });

    for (final (status, title, body) in [
      (AuthStatus.suspended, sw.deniedSuspendedTitle, sw.deniedSuspendedBody),
      (AuthStatus.rejected, sw.deniedRejectedTitle, sw.deniedRejectedBody),
      (AuthStatus.profileMissing, sw.deniedProfileTitle, sw.deniedProfileBody),
      (AuthStatus.error, sw.deniedErrorTitle, sw.deniedErrorBody),
      (AuthStatus.loading, sw.deniedTitle, sw.deniedBody),
    ]) {
      testWidgets('access denied: ${status.name}', (tester) async {
        kiswahili(tester);
        await tester.pumpWidget(
          inState(const AccessDeniedScreen(), _StatusSession(status)),
        );
        expect(tester.takeException(), isNull);
        expect(find.text(title), findsOneWidget);
        expect(find.text(body), findsOneWidget);
        expect(
          find.widgetWithText(OutlinedButton, sw.authSignOut),
          findsOneWidget,
        );
      });
    }

    testWidgets('access denied after a failure explains the failure', (
      tester,
    ) async {
      kiswahili(tester);
      await tester.pumpWidget(
        inState(
          const AccessDeniedScreen(),
          _StatusSession(
            AuthStatus.error,
            error: const DataException(
              'Something went wrong loading your profile. Please try again.',
            ),
          ),
        ),
      );
      expect(find.text(sw.deniedErrorTitle), findsOneWidget);
      expect(find.text(sw.authProfileLoadFailed), findsOneWidget);
    });

    for (final (message, expected) in [
      ('Failed to load your profile.', sw.sessionProfileLoadFailed),
      ('Sign-out failed. Please try again.', sw.sessionSignOutFailed),
    ]) {
      testWidgets('a session failure is shown in Kiswahili, never raw: '
          '$message', (tester) async {
        kiswahili(tester);
        await tester.pumpWidget(
          inState(
            const AccessDeniedScreen(),
            _StatusSession(AuthStatus.error, error: DataException(message)),
          ),
        );
        expect(find.text(expected), findsOneWidget);
        expect(find.text(message), findsNothing);
        expect(tester.takeException(), isNull);
      });
    }
  });

  testWidgets('English shows the session failure word for word', (
    tester,
  ) async {
    await tester.pumpWidget(
      ChangeNotifierProvider<SessionController>.value(
        value: _StatusSession(
          AuthStatus.error,
          error: const DataException('Sign-out failed. Please try again.'),
        ),
        child: const MaterialApp(home: AccessDeniedScreen()),
      ),
    );
    expect(find.text('Sign-out failed. Please try again.'), findsOneWidget);
  });
}
