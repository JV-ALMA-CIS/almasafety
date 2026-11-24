import 'package:flutter_test/flutter_test.dart';
import 'package:jva_safety/features/authentication/domain/app_role.dart';
import 'package:jva_safety/features/authentication/domain/membership.dart';

/// Phase 1: a `safetyOfficer` membership document parses into a usable
/// [Membership], while unknown roles — including the historical
/// `safetyManager` value — still fail closed (no membership at all).
void main() {
  Map<String, dynamic> doc(String role, {String status = 'active'}) => {
    'organizationId': 'org-jv',
    'role': role,
    'siteIds': <String>[],
    'status': status,
  };

  test('an active safetyOfficer membership parses with empty siteIds', () {
    final membership = Membership.fromMap('org-jv', doc('safetyOfficer'));
    expect(membership, isNotNull);
    expect(membership!.role, AppRole.safetyOfficer);
    expect(membership.status, MembershipStatus.active);
    expect(membership.siteIds, isEmpty);
    expect(membership.organizationId, 'org-jv');
  });

  test('a suspended safetyOfficer membership keeps its suspended status', () {
    final membership = Membership.fromMap(
      'org-jv',
      doc('safetyOfficer', status: 'suspended'),
    );
    expect(membership!.status, MembershipStatus.suspended);
  });

  test('unknown roles, including safetyManager, still fail closed', () {
    expect(Membership.fromMap('org-jv', doc('safetyManager')), isNull);
    expect(Membership.fromMap('org-jv', doc('superintendent')), isNull);
    expect(Membership.fromMap('org-jv', doc('')), isNull);
  });

  test('existing roles still parse exactly as before', () {
    for (final role in ['siteManager', 'foreman', 'worker']) {
      expect(Membership.fromMap('org-jv', doc(role))!.role.id, role);
    }
  });
}
