import 'package:flutter_test/flutter_test.dart';
import 'package:jva_safety/features/authentication/domain/account_status.dart';
import 'package:jva_safety/features/authentication/domain/app_role.dart';
import 'package:jva_safety/features/authentication/domain/membership.dart';
import 'package:jva_safety/features/authentication/domain/organization_user.dart';

/// `OrganizationUser.isAssignableForCorrectiveAction` — the UI-side mirror
/// of the server's `assigneeEligibility` (corrective_action_callable.ts).
/// Filtering only; the server enforces the same rule from stored records.
void main() {
  OrganizationUser person({
    AppRole? role = AppRole.worker,
    MembershipStatus? membershipStatus = MembershipStatus.active,
    AccountStatus accountStatus = AccountStatus.active,
  }) => OrganizationUser(
    uid: 'u1',
    name: 'Test Person',
    email: 'u1@example.com',
    accountStatus: accountStatus,
    role: role,
    membershipStatus: membershipStatus,
    organizationId: 'org-jv',
    siteIds: const ['site-1'],
  );

  test(
    'active Worker, Foreman and Site Manager memberships are assignable',
    () {
      for (final role in [
        AppRole.worker,
        AppRole.foreman,
        AppRole.siteManager,
      ]) {
        expect(
          person(role: role).isAssignableForCorrectiveAction,
          isTrue,
          reason: role.name,
        );
      }
    },
  );

  test('a Safety Officer is never assignable', () {
    expect(
      person(role: AppRole.safetyOfficer).isAssignableForCorrectiveAction,
      isFalse,
    );
  });

  test('a suspended membership is not assignable', () {
    expect(
      person(
        membershipStatus: MembershipStatus.suspended,
      ).isAssignableForCorrectiveAction,
      isFalse,
    );
  });

  test('an inactive account is not assignable', () {
    for (final status in [
      AccountStatus.suspended,
      AccountStatus.rejected,
      AccountStatus.pending,
    ]) {
      expect(
        person(accountStatus: status).isAssignableForCorrectiveAction,
        isFalse,
        reason: status.name,
      );
    }
  });

  test('missing information is not treated as assignable', () {
    // No membership status reported.
    expect(
      person(membershipStatus: null).isAssignableForCorrectiveAction,
      isFalse,
    );
    // An unrecognised role parses as null.
    expect(person(role: null).isAssignableForCorrectiveAction, isFalse);
    // The parsed callable row with neither field.
    final parsed = OrganizationUser.fromCallable(const {
      'uid': 'u2',
      'name': 'Parsed',
      'email': 'u2@example.com',
      'accountStatus': 'active',
    });
    expect(parsed.isAssignableForCorrectiveAction, isFalse);
  });

  test('an admin membership is not assignable (allowlist, not denylist)', () {
    expect(
      person(role: AppRole.admin).isAssignableForCorrectiveAction,
      isFalse,
    );
  });

  test('the role allowlist is exactly Site Manager, Foreman and Worker', () {
    expect(AppRole.values.where((r) => r.canHoldCorrectiveActionWork).toSet(), {
      AppRole.siteManager,
      AppRole.foreman,
      AppRole.worker,
    });
  });

  group('parsed callable rows with a stored role that is not allowlisted', () {
    OrganizationUser parse(Object? role, {bool includeRole = true}) =>
        OrganizationUser.fromCallable({
          'uid': 'u3',
          'name': 'Parsed',
          'email': 'u3@example.com',
          'accountStatus': 'active',
          'membershipStatus': 'active',
          'organizationId': 'org-jv',
          'siteIds': const ['site-1'],
          if (includeRole) 'role': role,
        });

    test('control: an active parsed Worker row is assignable', () {
      expect(parse('worker').isAssignableForCorrectiveAction, isTrue);
    });

    for (final (label, role, include) in <(String, Object?, bool)>[
      ('missing', null, false),
      ('null', null, true),
      ('empty', '', true),
      ('legacy safetyManager', 'safetyManager', true),
      ('admin', 'admin', true),
      ('safetyOfficer', 'safetyOfficer', true),
      ('misspelled (wrong case)', 'Worker', true),
      ('unrecognised', 'wroker', true),
    ]) {
      test('$label role is not assignable', () {
        expect(
          parse(role, includeRole: include).isAssignableForCorrectiveAction,
          isFalse,
        );
      });
    }
  });
}
