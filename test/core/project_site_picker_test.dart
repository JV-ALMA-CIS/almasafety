import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jva_safety/core/services/firestore_service.dart';
import 'package:jva_safety/core/services/project_scope.dart';
import 'package:jva_safety/core/widgets/project_site_picker.dart';
import 'package:provider/provider.dart';
import 'package:jva_safety/features/organizations/data/project_repository.dart';
import 'package:jva_safety/features/organizations/domain/organization_record_status.dart';
import 'package:jva_safety/features/organizations/domain/site.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../helpers/test_locale.dart';

const _org = 'org-alpha';

Site _site(String id, String projectId, String name) => Site(
  id: id,
  organizationId: _org,
  projectId: projectId,
  name: name,
  code: id.toUpperCase(),
  status: OrganizationRecordStatus.active,
);

void main() {
  testWidgets('project-first: single-site project hides the site list '
      'and reports its site; multi-site project filters sites', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final firestore = FakeFirebaseFirestore();
    await firestore.doc('organizations/$_org/projects/p-1').set({
      'organizationId': _org,
      'name': 'Alpha Project',
      'code': 'AP',
      'status': 'active',
    });
    await firestore.doc('organizations/$_org/projects/p-2').set({
      'organizationId': _org,
      'name': 'Beta Project',
      'code': 'BP',
      'status': 'active',
    });
    final sites = [
      _site('s-1', 'p-1', 'Alpha Site'),
      _site('s-2', 'p-2', 'Beta Site One'),
      _site('s-3', 'p-2', 'Beta Site Two'),
    ];
    final reported = <String?>[];
    await tester.pumpWidget(
      ChangeNotifierProvider<ProjectScope>(
        create: (_) => ProjectScope(),
        child: MaterialApp(
          locale: TestLocale.locale,
          supportedLocales: TestLocale.supported,
          localizationsDelegates: TestLocale.delegates,
          builder: TestLocale.builder,
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) => ProjectSitePicker(
                organizationId: _org,
                uid: 'sm-1',
                sites: sites,
                selectedSiteId: reported.isEmpty ? null : reported.last,
                projectRepository: ProjectRepository(
                  firestoreService: FirestoreService(firestore: firestore),
                  organizationId: _org,
                ),
                onSiteChanged: (v) => setState(() => reported.add(v)),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // No project chosen yet: both projects offered, all sites listed.
    expect(find.text('Alpha Project'), findsOneWidget);
    expect(find.text('Beta Project'), findsOneWidget);
    expect(find.text('Alpha Site'), findsOneWidget);

    // Beta has two sites: choosing it filters the site list to Beta's.
    await tester.tap(find.text('Beta Project'));
    await tester.pumpAndSettle();
    expect(find.text('Beta Site One'), findsOneWidget);
    expect(find.text('Beta Site Two'), findsOneWidget);
    expect(find.text('Alpha Site'), findsNothing);

    // Alpha has one site: choosing it hides the site list entirely
    // and reports Alpha's site automatically.
    await tester.tap(find.text('Alpha Project'));
    await tester.pumpAndSettle();
    expect(find.text('Alpha Site'), findsNothing);
    expect(reported, contains('s-1'));
  });
}
