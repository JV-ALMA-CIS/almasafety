import 'package:flutter_test/flutter_test.dart';
import 'package:jva_safety/features/authentication/domain/app_role.dart';

void main() {
  group('AppRole.canReviewPendingAccounts', () {
    test('grants review authority to Admin', () {
      expect(AppRole.admin.canReviewPendingAccounts, isTrue);
    });

    test('grants review authority to Site Manager', () {
      expect(AppRole.siteManager.canReviewPendingAccounts, isTrue);
    });

    test('grants review authority to Foreman, scoped to their own site(s)', () {
      // §16 grants Foreman approval authority over Workers on their own
      // assigned site(s) — unlike the old model's excluded siteSupervisor.
      expect(AppRole.foreman.canReviewPendingAccounts, isTrue);
    });

    test('Worker can never review pending accounts', () {
      expect(AppRole.worker.canReviewPendingAccounts, isFalse);
    });

    test('canAssignRole mirrors canReviewPendingAccounts exactly', () {
      for (final role in AppRole.values) {
        expect(role.canAssignRole, role.canReviewPendingAccounts);
      }
    });
  });

  group('AppRole.canReviewDailySafetyMeetings', () {
    test('grants review authority to Site Manager — never the system-only '
        'Admin (R1)', () {
      expect(AppRole.admin.canReviewDailySafetyMeetings, isFalse);
      expect(AppRole.siteManager.canReviewDailySafetyMeetings, isTrue);
    });

    test('withholds review authority from Foreman', () {
      // PROJECT_CONTEXT.md §16/§21/§22A: the Foreman's role is to conduct
      // and record Daily Safety Meetings in their own Meeting Workspace, not
      // to review other Foremen's meetings in the read-only Administrator
      // meeting list — that belongs to siteManager/admin only.
      expect(AppRole.foreman.canReviewDailySafetyMeetings, isFalse);
    });

    test('Worker cannot review daily safety meetings organization-wide', () {
      expect(AppRole.worker.canReviewDailySafetyMeetings, isFalse);
    });
  });

  group('AppRole.tryFromId', () {
    test('parses every known role by its stored id', () {
      for (final role in AppRole.values) {
        expect(AppRole.tryFromId(role.id), role);
      }
    });

    test('returns null for an unknown or null id', () {
      expect(AppRole.tryFromId('platformOwner'), isNull);
      expect(AppRole.tryFromId(null), isNull);
      expect(AppRole.tryFromId(''), isNull);
    });
  });

  group('AppRole.label', () {
    test('every role has a distinct, human-readable label', () {
      final labels = AppRole.values.map((r) => r.label).toSet();
      expect(labels, hasLength(AppRole.values.length));
    });
  });

  group('AppRole.isPlatformLevel', () {
    test('is true only for Admin', () {
      for (final role in AppRole.values) {
        expect(
          role.isPlatformLevel,
          role == AppRole.admin,
          reason:
              '$role isPlatformLevel should be '
              '${role == AppRole.admin}',
        );
      }
    });
  });

  group('AppRole capability getters for the new 4-role model', () {
    test('canCreateOrganization is granted to admin and siteManager only', () {
      expect(AppRole.admin.canCreateOrganization, isTrue);
      expect(AppRole.siteManager.canCreateOrganization, isTrue);
      expect(AppRole.foreman.canCreateOrganization, isFalse);
      expect(AppRole.worker.canCreateOrganization, isFalse);
    });

    test('R1: no role manages the non-video learning library — not even '
        'the system-only Admin', () {
      for (final role in AppRole.values) {
        expect(role.canManageSafetyLearningLibrary, isFalse);
      }
    });

    test('R1: canManageSafetyMeetingPointLibrary is Site Manager only — '
        'never the system-only Admin', () {
      for (final role in AppRole.values) {
        expect(
          role.canManageSafetyMeetingPointLibrary,
          role == AppRole.siteManager,
        );
      }
    });

    test('canApproveForemen is granted to admin and siteManager only', () {
      expect(AppRole.admin.canApproveForemen, isTrue);
      expect(AppRole.siteManager.canApproveForemen, isTrue);
      expect(AppRole.foreman.canApproveForemen, isFalse);
      expect(AppRole.worker.canApproveForemen, isFalse);
    });

    test('canApproveWorkers is granted to admin, siteManager and foreman', () {
      expect(AppRole.admin.canApproveWorkers, isTrue);
      expect(AppRole.siteManager.canApproveWorkers, isTrue);
      expect(AppRole.foreman.canApproveWorkers, isTrue);
      expect(AppRole.worker.canApproveWorkers, isFalse);
    });

    test('canManageOrgContent is granted to admin and siteManager only', () {
      expect(AppRole.admin.canManageOrgContent, isTrue);
      expect(AppRole.siteManager.canManageOrgContent, isTrue);
      expect(AppRole.foreman.canManageOrgContent, isFalse);
      expect(AppRole.worker.canManageOrgContent, isFalse);
    });
  });

  // Was "exactly four values" before the Safety Officer role was added
  // (Phase 1); still pins the full set so no role can appear unnoticed.
  test('AppRole has exactly five values', () {
    expect(AppRole.values, hasLength(5));
    expect(
      AppRole.values,
      containsAll(<AppRole>[
        AppRole.admin,
        AppRole.siteManager,
        AppRole.foreman,
        AppRole.worker,
        AppRole.safetyOfficer,
      ]),
    );
  });

  group('AppRole.safetyOfficer', () {
    test('is stored as "safetyOfficer" and labelled "Safety Officer"', () {
      expect(AppRole.safetyOfficer.id, 'safetyOfficer');
      expect(AppRole.safetyOfficer.label, 'Safety Officer');
      expect(AppRole.tryFromId('safetyOfficer'), AppRole.safetyOfficer);
    });

    test('the historical safetyManager value is NOT mapped to it', () {
      expect(AppRole.tryFromId('safetyManager'), isNull);
      expect(AppRole.tryFromId('SafetyOfficer'), isNull);
      expect(AppRole.tryFromId('safety_officer'), isNull);
    });

    test('holds none of the existing capability flags', () {
      const role = AppRole.safetyOfficer;
      expect(role.isPlatformLevel, isFalse);
      expect(role.canReviewPendingAccounts, isFalse);
      expect(role.canAssignRole, isFalse);
      expect(role.isAuthorizedReviewerRole, isFalse);
      expect(role.canReviewDailySafetyMeetings, isFalse);
      expect(role.canCreateOrganization, isFalse);
      expect(role.canManageSafetyLearningLibrary, isFalse);
      expect(role.canAuthorSafetyVideos, isFalse);
      expect(role.canManageSafetyMeetingPointLibrary, isFalse);
      expect(role.canApproveForemen, isFalse);
      expect(role.canApproveWorkers, isFalse);
      expect(role.canManageOrgContent, isFalse);
    });

    test('canOverseeSafety (Phase 2): Site Manager and Safety Officer only '
        '— never the system-only Admin (R1)', () {
      expect(AppRole.admin.canOverseeSafety, isFalse);
      expect(AppRole.siteManager.canOverseeSafety, isTrue);
      expect(AppRole.safetyOfficer.canOverseeSafety, isTrue);
      expect(AppRole.foreman.canOverseeSafety, isFalse);
      expect(AppRole.worker.canOverseeSafety, isFalse);
      // Holding it grants the Safety Officer no management authority.
      expect(AppRole.safetyOfficer.canManageOrgContent, isFalse);
      expect(AppRole.safetyOfficer.canReviewPendingAccounts, isFalse);
    });

    test('existing roles keep their capability flags; R1 removes the '
        "system-only Admin's safety flags", () {
      // [admin, siteManager, foreman, worker]
      List<bool> flags(bool Function(AppRole) f) => [
        f(AppRole.admin),
        f(AppRole.siteManager),
        f(AppRole.foreman),
        f(AppRole.worker),
      ];
      expect(flags((r) => r.canReviewPendingAccounts), [
        true,
        true,
        true,
        false,
      ]);
      expect(flags((r) => r.canReviewDailySafetyMeetings), [
        false,
        true,
        false,
        false,
      ]);
      expect(flags((r) => r.canCreateOrganization), [true, true, false, false]);
      expect(flags((r) => r.canAuthorSafetyVideos), [
        false,
        true,
        false,
        false,
      ]);
      expect(flags((r) => r.canApproveForemen), [true, true, false, false]);
      expect(flags((r) => r.canApproveWorkers), [true, true, true, false]);
      expect(flags((r) => r.canManageOrgContent), [true, true, false, false]);
    });
  });
}
