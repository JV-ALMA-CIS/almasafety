import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'core/constants/app_constants.dart';
import 'core/services/auth_service.dart';
import 'core/services/foreground_notifications.dart';
import 'core/services/language_controller.dart';
import 'core/services/project_scope.dart';
import 'core/services/notification_tap_handler.dart';
import 'core/services/session_controller.dart';
import 'core/services/theme_controller.dart';
import 'core/theme/app_theme.dart';
import 'core/widgets/app_scroll_behavior.dart';
import 'features/authentication/domain/user_profile.dart';
import 'features/notifications/data/notification_service.dart';
import 'l10n/l10n.dart';
import 'routing/app_router.dart';

/// Root widget: wires up app-wide providers, theme, and the router.
class JvaSafetyApp extends StatelessWidget {
  const JvaSafetyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        Provider(create: (_) => AuthService()),
        // The session owns the auth-state and profile subscriptions, and is
        // disposed by the provider when the app tears down.
        ChangeNotifierProvider(
          create: (context) =>
              SessionController(authService: context.read<AuthService>()),
        ),
        // The device's own light/dark/system override — independent of
        // SessionController (available before auth resolves, not tied to
        // any signed-in uid) — see ThemeController's doc comment for why
        // this exists (Firefox's own "Theme" setting does not change what
        // prefers-color-scheme reports to a web page, only the OS setting
        // does; this gives users an in-app way around that).
        ChangeNotifierProvider(create: (_) => ThemeController()),
        // PHASE 3b: the app language — see LanguageController.
        ChangeNotifierProvider(create: (_) => LanguageController()),
        // The remembered project choice (project-first screens).
        ChangeNotifierProvider(create: (_) => ProjectScope()),
      ],
      child: const _RoutedApp(),
    );
  }
}

/// Owns the one [GoRouter] for the app's lifetime.
///
/// The router must outlive rebuilds: a new router starts again at its
/// initial location, so building one inside `build` sent the user back to
/// the Dashboard (and closed any open screen) every time the theme changed.
class _RoutedApp extends StatefulWidget {
  const _RoutedApp();

  @override
  State<_RoutedApp> createState() => _RoutedAppState();
}

class _RoutedAppState extends State<_RoutedApp> {
  late final GoRouter _router = appRouterFrom(context);

  /// A tapped push notification opens its page (installed app only).
  late final NotificationTapHandler _notificationTaps = NotificationTapHandler(
    session: context.read<SessionController>(),
    go: _router.go,
    // P2a: a push tap opens and clicks through (telemetry only).
    recordOpen: (data, tappedAt) {
      final org = data['organizationId'];
      final id = data['notificationId'];
      if (org is! String || id is! String) return;
      unawaited(
        NotificationService().recordInteraction(
          organizationId: org,
          notificationId: id,
          clicked: true,
          source: 'push',
          capturedAt: tappedAt,
        ),
      );
    },
  );

  final _messengerKey = GlobalKey<ScaffoldMessengerState>();

  /// A push arriving while the app is open still pops up.
  late final ForegroundNotifications _foregroundNotifications =
      ForegroundNotifications(messengerKey: _messengerKey, go: _router.go);

  @override
  void initState() {
    super.initState();
    _notificationTaps.start();
    _foregroundNotifications.start();
  }

  @override
  void dispose() {
    _notificationTaps.dispose();
    _foregroundNotifications.dispose();
    _router.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<ThemeController>();
    final textFactor = controller.textSize.factor;
    final languages = context.watch<LanguageController>();
    final profile = context.select<SessionController, UserProfile?>(
      (session) => session.profile,
    );
    final language = languages.languageFor(profile);
    // A signed-in person's own choice is remembered on this device, so the
    // next sign-in screen opens in it too.
    if (profile?.preferredLanguage != null &&
        languages.deviceLanguage != language) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => languages.rememberOnDevice(language),
      );
    }
    return MaterialApp.router(
      title: AppConstants.appName,
      // PHASE 3b: English and Kiswahili. Anything without a Kiswahili
      // translation falls back to English (see lib/l10n/README.md).
      locale: language.locale,
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: appLocalizationsDelegates,
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light,
      darkTheme: AppTheme.dark,
      themeMode: controller.mode,
      routerConfig: _router,
      scrollBehavior: const AppScrollBehavior(),
      scaffoldMessengerKey: _messengerKey,
      // Settings → Text size, on top of the device's own setting. Always
      // wrapped (even at 1x) so changing it never rebuilds open screens.
      builder: (context, child) {
        final media = MediaQuery.of(context);
        return MediaQuery(
          data: media.copyWith(
            textScaler: TextScaler.linear(
              media.textScaler.scale(1) * textFactor,
            ),
          ),
          child: child!,
        );
      },
    );
  }
}
