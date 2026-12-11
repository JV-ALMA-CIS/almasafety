import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:jva_safety/core/services/session_controller.dart';
import 'package:jva_safety/core/services/theme_controller.dart';
import 'package:jva_safety/features/authentication/domain/account_status.dart';
import 'package:jva_safety/features/authentication/domain/app_role.dart';
import 'package:jva_safety/features/authentication/domain/membership.dart';
import 'package:jva_safety/features/authentication/domain/user_profile.dart';
import 'package:jva_safety/l10n/l10n.dart';
import 'package:jva_safety/routing/app_routes.dart';
import 'package:jva_safety/routing/app_shell.dart';

class _FakeSession extends SessionController {
  _FakeSession(AppRole role)
    : _profile = UserProfile(
        uid: 'uid-1',
        name: 'Test User',
        email: 'test@example.com',
        accountStatus: AccountStatus.active,
        platformRole: role == AppRole.admin ? role : null,
        preferredLanguage: 'sw',
      ),
      _membership = role == AppRole.admin
          ? null
          : Membership(
              organizationId: 'org-a',
              role: role,
              status: MembershipStatus.active,
              siteIds: role == AppRole.safetyOfficer ? const [] : const ['s1'],
            );

  final UserProfile _profile;
  final Membership? _membership;

  @override
  UserProfile? get profile => _profile;

  @override
  List<Membership> get memberships => const [];

  // Null keeps the live-Firebase notification bell out of the test.
  @override
  String? get activeOrganizationId => null;

  @override
  Membership? get activeMembership => _membership;
}

/// PHASE 3b — the shell (menu, phone tabs, page title, role badge) in
/// Kiswahili for every role, on a narrow phone and on a desktop, with
/// large text: everything translated, nothing overflowing.
void main() {
  late GoRouter router;

  Widget wrap(AppRole role, {double textScale = 1}) {
    router = GoRouter(
      initialLocation: AppRoutes.dashboard,
      routes: [
        ShellRoute(
          builder: (context, state, child) => AppShell(child: child),
          routes: [
            for (final path in [
              AppRoutes.dashboard,
              AppRoutes.settings,
              AppRoutes.reportSafetyIssue,
            ])
              GoRoute(
                path: path,
                builder: (context, state) => const Scaffold(body: SizedBox()),
              ),
          ],
        ),
      ],
    );
    addTearDown(router.dispose);
    SharedPreferences.setMockInitialValues({});
    return MultiProvider(
      providers: [
        ChangeNotifierProvider<SessionController>(
          create: (_) => _FakeSession(role),
        ),
        ChangeNotifierProvider<ThemeController>(
          create: (_) => ThemeController(),
        ),
      ],
      child: MaterialApp.router(
        routerConfig: router,
        locale: const Locale('sw'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: appLocalizationsDelegates,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
      ),
    );
  }

  void setSize(WidgetTester tester, Size size) {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  /// Every text on screen that is still one of the English menu names.
  List<String> untranslated(WidgetTester tester) {
    final sw = lookupAppLocalizations(const Locale('sw'));
    return [
      for (final text in tester.widgetList<Text>(find.byType(Text)))
        if (text.data != null && localizedNavLabel(sw, text.data!) != text.data)
          text.data!,
    ];
  }

  const roleBadges = {
    AppRole.admin: 'Msimamizi wa mfumo',
    AppRole.siteManager: 'Meneja wa eneo',
    AppRole.safetyOfficer: 'Afisa wa usalama',
    AppRole.foreman: 'Fomeni / Msimamizi wa eneo',
    AppRole.worker: 'Mfanyakazi',
  };

  for (final role in AppRole.values) {
    group('${role.label} in Kiswahili', () {
      testWidgets('narrow phone (320px), large text: title, tabs and menu '
          'translated, no overflow', (tester) async {
        setSize(tester, const Size(320, 640));
        await tester.pumpWidget(wrap(role, textScale: 1.3));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        // Page title and phone tabs.
        expect(
          find.descendant(
            of: find.byType(AppBar),
            matching: find.text('Dashibodi'),
          ),
          findsOneWidget,
        );
        final tabs = tester
            .widgetList<NavigationDestination>(
              find.byType(NavigationDestination),
            )
            .map((d) => d.label)
            .toList();
        expect(tabs, isNotEmpty);
        expect(tabs, contains('Mwanzo'));

        // The menu.
        await tester.tap(find.byIcon(Icons.menu));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.text(roleBadges[role]!), findsOneWidget);
        // Scroll the whole (lazily built) menu, checking every screenful,
        // down to Settings at the bottom.
        final menu = find.descendant(
          of: find.byType(Drawer),
          matching: find.byType(Scrollable),
        );
        final settings = find.descendant(
          of: find.byType(Drawer),
          matching: find.text('Mipangilio'),
        );
        for (var i = 0; i < 30 && settings.evaluate().isEmpty; i++) {
          expect(untranslated(tester), isEmpty);
          await tester.drag(menu.first, const Offset(0, -200));
          await tester.pumpAndSettle();
        }
        expect(settings, findsOneWidget);
        expect(untranslated(tester), isEmpty);
        expect(tester.takeException(), isNull);
      });

      testWidgets('desktop: the persistent menu is translated, no overflow', (
        tester,
      ) async {
        setSize(tester, const Size(1280, 800));
        await tester.pumpWidget(wrap(role));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.text(roleBadges[role]!), findsOneWidget);
        expect(untranslated(tester), isEmpty);
      });
    });
  }
}
