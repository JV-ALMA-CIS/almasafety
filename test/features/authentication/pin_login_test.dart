import 'dart:async';
import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:jva_safety/core/services/auth_service.dart';
import 'package:jva_safety/core/services/pin_login_service.dart';
import 'package:jva_safety/core/services/session_controller.dart';
import 'package:jva_safety/features/authentication/domain/account_status.dart';
import 'package:jva_safety/features/authentication/domain/user_profile.dart';
import 'package:jva_safety/features/authentication/presentation/login_screen.dart';
import 'package:jva_safety/features/authentication/presentation/pin_widgets.dart';
import 'package:jva_safety/routing/app_routes.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/test_locale.dart';

class _Auth extends AuthService {
  final List<String> tokens = [];
  final List<String> passwords = [];

  @override
  Stream<User?> authStateChanges() => const Stream.empty();

  @override
  Future<void> signInWithToken(String token) async => tokens.add(token);

  @override
  Future<void> confirmPassword(String password) async =>
      passwords.add(password);
}

/// The real device memory; only the server calls are faked.
class _Pins extends PinLoginService {
  PinProblem? problem;
  bool needsPassword = false;
  _Auth? auth;
  final List<(String, String)> tries = [];
  final List<String> chosen = [];

  @override
  Future<String> signInToken(PinAccount account, String pin) async {
    tries.add((account.uid, pin));
    final failure = problem;
    if (failure != null) throw PinLoginException(failure);
    return 'token-${account.uid}';
  }

  @override
  Future<void> setPin({
    required String uid,
    required String name,
    required String pin,
  }) async {
    if (needsPassword && auth!.passwords.isEmpty) {
      throw const PinLoginException(PinProblem.passwordNeeded);
    }
    chosen.add(pin);
  }
}

class _Session extends SessionController {
  _Session({required super.authService, required super.pinLogin});

  @override
  UserProfile? get profile => const UserProfile(
    uid: 'uid-1',
    name: 'Amina',
    email: 'amina@example.com',
    accountStatus: AccountStatus.active,
  );

  // The profile above stands in for a signed-in person.
  @override
  Future<void> setPin(String pin, {String? password}) async {
    if (password != null) {
      await (pinLogin as _Pins).auth!.confirmPassword(password);
    }
    await pinLogin.setPin(uid: 'uid-1', name: 'Amina', pin: pin);
  }
}

void main() {
  late _Auth auth;
  late _Pins pins;

  void remember(List<String> names) {
    SharedPreferences.setMockInitialValues({
      'pin_login_accounts': jsonEncode([
        for (final name in names)
          {
            'uid': 'uid-$name',
            'name': name,
            'deviceId': 'd-$name',
            'deviceSecret': 's-$name',
          },
      ]),
    });
  }

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    auth = _Auth();
    pins = _Pins()..auth = auth;
  });

  Widget wrap(Widget child, {SessionController? session}) =>
      ChangeNotifierProvider<SessionController>(
        create: (_) =>
            session ?? SessionController(authService: auth, pinLogin: pins),
        child: MaterialApp.router(
          locale: TestLocale.locale,
          supportedLocales: TestLocale.supported,
          localizationsDelegates: TestLocale.delegates,
          builder: TestLocale.builder,
          routerConfig: GoRouter(
            initialLocation: AppRoutes.login,
            routes: [GoRoute(path: AppRoutes.login, builder: (_, _) => child)],
          ),
        ),
      );

  Future<void> open(WidgetTester tester) async {
    tester.view.physicalSize = const Size(400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(wrap(const LoginScreen()));
    await tester.pumpAndSettle();
  }

  group('sign-in page', () {
    testWidgets('a new device asks for email and password and says PIN comes '
        'next', (tester) async {
      await open(tester);
      expect(find.widgetWithText(TextFormField, 'Email'), findsOneWidget);
      expect(find.textContaining('Next time you can use'), findsOneWidget);
      expect(find.text('Use my PIN'), findsNothing);
    });

    testWidgets('one remembered person: four digits sign them in, no button', (
      tester,
    ) async {
      remember(['Amina']);
      await open(tester);
      expect(find.text('Amina, enter your PIN'), findsOneWidget);
      expect(find.widgetWithText(TextFormField, 'Email'), findsNothing);

      await tester.enterText(find.byType(TextField), '198');
      await tester.pump();
      expect(pins.tries, isEmpty);
      await tester.enterText(find.byType(TextField), '1987');
      await tester.pumpAndSettle();
      expect(pins.tries, [('uid-Amina', '1987')]);
      expect(auth.tokens, ['token-uid-Amina']);
    });

    testWidgets('several people on one phone: tap your name first', (
      tester,
    ) async {
      remember(['Amina', 'Brian']);
      await open(tester);
      expect(find.byType(TextField), findsNothing);
      await tester.tap(find.text('Brian'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '2001');
      await tester.pumpAndSettle();
      expect(pins.tries, [('uid-Brian', '2001')]);
    });

    testWidgets('a wrong PIN clears the box for another try', (tester) async {
      remember(['Amina']);
      pins.problem = PinProblem.wrongPin;
      await open(tester);
      await tester.enterText(find.byType(TextField), '5555');
      await tester.pumpAndSettle();
      expect(find.text('That PIN is not right. Try again.'), findsOneWidget);
      expect(auth.tokens, isEmpty);

      pins.problem = null;
      await tester.enterText(find.byType(TextField), '1987');
      await tester.pumpAndSettle();
      expect(auth.tokens, ['token-uid-Amina']);
    });

    testWidgets('when the server wants the password, the password form opens '
        'and says why', (tester) async {
      remember(['Amina']);
      pins.problem = PinProblem.passwordNeeded;
      await open(tester);
      await tester.enterText(find.byType(TextField), '1987');
      await tester.pumpAndSettle();
      expect(find.widgetWithText(TextFormField, 'Email'), findsOneWidget);
      expect(
        find.textContaining('Use your email and password this time'),
        findsOneWidget,
      );
      expect(await pins.accounts(), isEmpty);
    });

    testWidgets('both ways are always one tap apart', (tester) async {
      remember(['Amina']);
      await open(tester);
      await tester.tap(find.text('Use email and password'));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(TextFormField, 'Email'), findsOneWidget);
      await tester.ensureVisible(find.text('Use my PIN'));
      await tester.tap(find.text('Use my PIN'));
      await tester.pumpAndSettle();
      expect(find.text('Amina, enter your PIN'), findsOneWidget);
    });

    testWidgets('a person can be taken off the device', (tester) async {
      remember(['Amina', 'Brian']);
      await open(tester);
      await tester.tap(find.byTooltip('Remove Brian from this device'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(TextButton, 'Remove'));
      await tester.pumpAndSettle();
      expect((await pins.accounts()).map((a) => a.name), ['Amina']);
      expect(find.text('Amina, enter your PIN'), findsOneWidget);
    });
  });

  group('choosing a PIN from the dashboard card', () {
    Future<void> openPrompt(WidgetTester tester) async {
      await tester.pumpWidget(
        wrap(
          const Scaffold(body: PinPrompt()),
          session: _Session(authService: auth, pinLogin: pins),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('asks for the password only when it is needed', (tester) async {
      pins.needsPassword = true;
      await openPrompt(tester);
      await tester.tap(find.text('Choose my PIN'));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(TextFormField, 'Password'), findsNothing);
      await tester.enterText(find.byType(TextFormField), '1987');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(pins.chosen, isEmpty);

      await tester.enterText(
        find.widgetWithText(TextFormField, 'Password'),
        'password-1',
      );
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(auth.passwords, ['password-1']);
      expect(pins.chosen, ['1987']);
      expect(find.text('Choose my PIN'), findsNothing);
      expect(find.textContaining('Your PIN is ready'), findsOneWidget);
    });

    testWidgets('closing it is remembered', (tester) async {
      await openPrompt(tester);
      await tester.tap(find.byTooltip('Close'));
      await tester.pumpAndSettle();
      expect(find.text('Choose my PIN'), findsNothing);
      await tester.pumpWidget(const SizedBox());
      await openPrompt(tester);
      expect(find.text('Choose my PIN'), findsNothing);
    });

    testWidgets('never shown to someone who already has one here', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({
        'pin_login_accounts': jsonEncode([
          {
            'uid': 'uid-1',
            'name': 'Amina',
            'deviceId': 'd',
            'deviceSecret': 's',
          },
        ]),
      });
      await openPrompt(tester);
      expect(find.text('Choose my PIN'), findsNothing);
    });
  });

  test('damaged device memory falls back to the password', () async {
    for (final bad in ['not json', '{}', '[{"uid": 5}]', '[null]']) {
      SharedPreferences.setMockInitialValues({'pin_login_accounts': bad});
      expect(await pins.accounts(), isEmpty, reason: bad);
    }
  });

  test('obvious PINs match the server list; years of birth are allowed', () {
    for (final pin in ['0000', '9999', '1234', '4321', '7890', '0987']) {
      expect(isObviousPin(pin), isTrue, reason: pin);
    }
    for (final pin in ['1987', '2001', '1990', '2468']) {
      expect(isObviousPin(pin), isFalse, reason: pin);
    }
  });
}
