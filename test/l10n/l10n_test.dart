import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jva_safety/features/authentication/domain/account_status.dart';
import 'package:jva_safety/features/authentication/domain/app_role.dart';
import 'package:jva_safety/features/authentication/domain/user_profile.dart';
import 'package:jva_safety/core/services/language_controller.dart';
import 'package:jva_safety/core/services/session_controller.dart';
import 'package:jva_safety/core/widgets/responsive_scaffold.dart';
import 'package:jva_safety/l10n/l10n.dart';
import 'package:jva_safety/routing/app_routes.dart';
import 'package:jva_safety/routing/app_shell.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// PHASE 3b — the English/Kiswahili foundation.
void main() {
  final en = lookupAppLocalizations(const Locale('en'));
  final sw = lookupAppLocalizations(const Locale('sw'));

  Map<String, dynamic> arb(String name) =>
      jsonDecode(File('lib/l10n/$name').readAsStringSync())
          as Map<String, dynamic>;

  group('resources', () {
    test('English and Kiswahili define exactly the same keys, none empty', () {
      Set<String> keys(Map<String, dynamic> m) =>
          m.keys.where((k) => !k.startsWith('@')).toSet();
      final english = arb('app_en.arb');
      final kiswahili = arb('app_sw.arb');
      expect(keys(kiswahili), keys(english));
      for (final file in [english, kiswahili]) {
        for (final key in keys(file)) {
          expect((file[key] as String).trim(), isNotEmpty, reason: key);
        }
      }
    });

    test('only English and Kiswahili are supported', () {
      expect(AppLocalizations.supportedLocales.map((l) => l.languageCode), {
        'en',
        'sw',
      });
    });
  });

  group('fallback', () {
    test('an unknown or missing language code means English', () {
      expect(AppLanguage.fromCode(null), AppLanguage.english);
      expect(AppLanguage.fromCode('fr'), AppLanguage.english);
      expect(AppLanguage.fromCode('sw'), AppLanguage.kiswahili);
    });

    test('a navigation label with no translation shows in English, never '
        'as a key', () {
      expect(localizedNavLabel(sw, 'Brand New Page'), 'Brand New Page');
      expect(localizedNavLabel(sw, 'Hazards'), 'Hatari');
      expect(localizedNavLabel(en, 'Hazards'), 'Hazards');
    });

    testWidgets('with no localisation in scope, strings are English', (
      tester,
    ) async {
      late String text;
      await tester.pumpWidget(
        Builder(
          builder: (context) {
            text = context.l10n.navSettings;
            return const SizedBox();
          },
        ),
      );
      expect(text, 'Settings');
    });
  });

  group('every role\'s navigation is translated', () {
    // Every label a role can see: menus, phone tabs and page titles.
    List<String> labelsOf(List<NavSection> sections) => [
      for (final section in sections) ...[
        ?section.title,
        for (final entry in section.entries) entry.label,
      ],
    ];

    final labelSets = <String, List<String>>{
      'Admin': [
        ...labelsOf(AppShell.systemAdministratorSections),
        for (final tab in AppShell.systemAdministratorTabs) tab.label,
      ],
      'Safety Officer': [
        ...labelsOf(AppShell.safetyOfficerSections(active: true)),
        for (final tab in AppShell.safetyOfficerTabs) tab.label,
      ],
      'Site Manager tabs': [
        for (final tab in AppShell.tabsFor(
          canManageOrgContent: true,
          isForeman: false,
        ))
          tab.label,
      ],
      'Foreman tabs': [
        for (final tab in AppShell.tabsFor(
          canManageOrgContent: false,
          isForeman: true,
        ))
          tab.label,
      ],
      'Worker tabs': [
        for (final tab in AppShell.tabsFor(
          canManageOrgContent: false,
          isForeman: false,
        ))
          tab.label,
      ],
      'Page titles': [
        for (final route in [
          AppRoutes.dashboard,
          AppRoutes.projects,
          AppRoutes.hazards,
          AppRoutes.incidents,
          AppRoutes.inspections,
          AppRoutes.riskAssessments,
          AppRoutes.manHours,
          AppRoutes.correctiveActions,
          AppRoutes.safetyAlerts,
          AppRoutes.notifications,
          AppRoutes.dailySafetyMeetings,
          AppRoutes.safetyMeetings,
          AppRoutes.briefings,
          AppRoutes.reportSafetyIssue,
          AppRoutes.stopWork,
          AppRoutes.administration,
          AppRoutes.pendingApprovals,
          AppRoutes.workers,
          AppRoutes.settings,
        ])
          AppShell.titleFor(route),
      ],
    };

    for (final MapEntry(key: name, value: labels) in labelSets.entries) {
      test(name, () {
        expect(labels, isNotEmpty);
        for (final label in labels) {
          expect(
            localizedNavLabel(sw, label),
            isNot(label),
            reason: '"$label" has no Kiswahili translation',
          );
        }
      });
    }

    test('all five role names are translated', () {
      for (final role in AppRole.values) {
        expect(localizedRole(en, role), role.label);
        expect(localizedRole(sw, role), isNot(role.label));
      }
    });
  });

  group('language preference', () {
    UserProfile profileWith(String? code) => UserProfile(
      uid: 'u1',
      name: 'U',
      email: 'u@example.com',
      accountStatus: AccountStatus.active,
      preferredLanguage: code,
    );

    test('reads a supported code; anything else reads as "not chosen"', () {
      Map<String, dynamic> data(Object? code) => {
        'accountStatus': 'active',
        'preferredLanguage': code,
      };
      expect(UserProfile.fromMap('u', data('sw')).preferredLanguage, 'sw');
      expect(UserProfile.fromMap('u', data('en')).preferredLanguage, 'en');
      expect(UserProfile.fromMap('u', data('fr')).preferredLanguage, isNull);
      expect(UserProfile.fromMap('u', data(42)).preferredLanguage, isNull);
      expect(
        UserProfile.fromMap('u', {'accountStatus': 'active'}).preferredLanguage,
        isNull,
      );
    });

    test('the save payload carries only the language and updatedAt, and '
        'refuses an unsupported code', () {
      expect(UserProfile.preferredLanguagePayload('sw').keys.toSet(), {
        'preferredLanguage',
        'updatedAt',
      });
      expect(
        () => UserProfile.preferredLanguagePayload('fr'),
        throwsArgumentError,
      );
    });

    test('a profile keeps its language through copyWith', () {
      expect(profileWith('sw').copyWith(name: 'V').preferredLanguage, 'sw');
    });

    test('signed in: the profile decides; a new user (no choice) gets '
        'English even if this device last showed Kiswahili', () async {
      SharedPreferences.setMockInitialValues({'appLanguage': 'sw'});
      final controller = LanguageController();
      addTearDown(controller.dispose);
      await Future<void>.delayed(Duration.zero);
      expect(controller.deviceLanguage, AppLanguage.kiswahili);
      expect(controller.languageFor(null), AppLanguage.kiswahili);
      expect(controller.languageFor(profileWith(null)), AppLanguage.english);
      expect(controller.languageFor(profileWith('sw')), AppLanguage.kiswahili);
      expect(controller.languageFor(profileWith('en')), AppLanguage.english);
    });

    test('not signed in, nothing remembered: English', () async {
      SharedPreferences.setMockInitialValues({});
      final controller = LanguageController();
      addTearDown(controller.dispose);
      await Future<void>.delayed(Duration.zero);
      expect(controller.languageFor(null), AppLanguage.english);
    });

    test('the device copy persists across restarts', () async {
      SharedPreferences.setMockInitialValues({});
      final first = LanguageController();
      first.rememberOnDevice(AppLanguage.kiswahili);
      await Future<void>.delayed(Duration.zero);
      first.dispose();
      final second = LanguageController();
      addTearDown(second.dispose);
      await Future<void>.delayed(Duration.zero);
      expect(second.deviceLanguage, AppLanguage.kiswahili);
    });
  });

  group('LanguageController.save', () {
    test('signed out: nothing is saved', () async {
      SharedPreferences.setMockInitialValues({});
      final controller = LanguageController();
      addTearDown(controller.dispose);
      expect(
        await controller.save(_SaveSession(null), AppLanguage.kiswahili),
        LanguageSaveOutcome.notSignedIn,
      );
    });

    test('one save at a time: a second choice while saving is refused, '
        'and the confirmed language is held for that person only', () async {
      SharedPreferences.setMockInitialValues({});
      final controller = LanguageController();
      addTearDown(controller.dispose);
      final session = _SaveSession('u1')..server = Completer<void>();
      final first = controller.save(session, AppLanguage.kiswahili);
      expect(controller.savingFor(session.profile), AppLanguage.kiswahili);
      expect(
        await controller.save(session, AppLanguage.english),
        LanguageSaveOutcome.busy,
      );
      // Held: still English for u1 while saving; another person unaffected.
      expect(controller.languageFor(session.profile), AppLanguage.english);
      expect(
        controller.languageFor(_SaveSession('u2', language: 'sw').profile),
        AppLanguage.kiswahili,
      );
      session.server!.complete();
      expect(await first, LanguageSaveOutcome.saved);
      expect(controller.savingFor(session.profile), isNull);
      expect(controller.languageFor(session.profile), AppLanguage.kiswahili);
      expect(controller.deviceLanguage, AppLanguage.kiswahili);
    });
  });
}

class _SaveSession extends SessionController {
  _SaveSession(this.uid, {this.language});

  final String? uid;
  String? language;
  Completer<void>? server;

  @override
  UserProfile? get profile => uid == null
      ? null
      : UserProfile(
          uid: uid!,
          name: 'U',
          email: 'u@example.com',
          accountStatus: AccountStatus.active,
          preferredLanguage: language,
        );

  @override
  Future<void> setPreferredLanguage(String code) async {
    await server?.future;
    language = code;
  }
}
