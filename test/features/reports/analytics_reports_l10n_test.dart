import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:jva_safety/core/errors/app_exception.dart';
import 'package:jva_safety/core/services/firestore_service.dart';
import 'package:jva_safety/core/services/session_controller.dart';
import 'package:jva_safety/features/analytics/data/analytics_repository.dart';
import 'package:jva_safety/features/analytics/domain/analytics_dashboard.dart';
import 'package:jva_safety/features/analytics/domain/attendance_metrics.dart';
import 'package:jva_safety/features/analytics/domain/concern_metrics.dart';
import 'package:jva_safety/features/analytics/domain/corrective_action_metrics.dart';
import 'package:jva_safety/features/analytics/domain/safety_alert_metrics.dart';
import 'package:jva_safety/features/analytics/domain/safety_meeting_metrics.dart';
import 'package:jva_safety/features/analytics/presentation/analytics_screen.dart';
import 'package:jva_safety/features/authentication/domain/account_status.dart';
import 'package:jva_safety/features/authentication/domain/app_role.dart';
import 'package:jva_safety/features/authentication/domain/membership.dart';
import 'package:jva_safety/features/authentication/domain/user_profile.dart';
import 'package:jva_safety/features/corrective_actions/domain/corrective_action_status.dart';
import 'package:jva_safety/features/daily_safety_meetings/domain/daily_safety_meeting_status.dart';
import 'package:jva_safety/features/daily_safety_meetings/domain/meeting_concern_category.dart';
import 'package:jva_safety/features/organizations/data/organization_repository.dart';
import 'package:jva_safety/features/organizations/data/project_repository.dart';
import 'package:jva_safety/features/organizations/data/site_repository.dart';
import 'package:jva_safety/features/reports/data/reports_repository.dart';
import 'package:jva_safety/features/reports/domain/corrective_action_report_row.dart';
import 'package:jva_safety/features/reports/domain/daily_safety_meeting_report_row.dart';
import 'package:jva_safety/features/reports/domain/report_category.dart';
import 'package:jva_safety/features/reports/domain/safety_alert_report_row.dart';
import 'package:jva_safety/features/reports/presentation/reports_screen.dart';
import 'package:jva_safety/features/safety_alerts/domain/safety_alert_category.dart';
import 'package:jva_safety/features/safety_alerts/domain/safety_alert_severity.dart';
import 'package:jva_safety/features/safety_alerts/domain/safety_alert_status.dart';
import 'package:jva_safety/l10n/l10n.dart';
import 'package:jva_safety/l10n/safety_labels.dart';

import '../../helpers/test_locale.dart';

class _Session extends SessionController {
  _Session(AppRole role)
    : _profile = UserProfile(
        uid: 'uid-1',
        name: 'Test User',
        email: 'user@example.com',
        accountStatus: AccountStatus.active,
        platformRole: role == AppRole.admin ? role : null,
      ),
      _membership = role == AppRole.admin
          ? null
          : Membership(
              organizationId: 'alpha',
              role: role,
              status: MembershipStatus.active,
            );

  final UserProfile _profile;
  final Membership? _membership;

  @override
  UserProfile? get profile => _profile;

  @override
  String? get activeOrganizationId => _membership?.organizationId;

  @override
  Membership? get activeMembership => _membership;
}

final _due = DateTime(2026, 11, 2);

class _StubReports extends ReportsRepository {
  _StubReports(FakeFirebaseFirestore db, {this.empty = false, this.failure})
    : super(
        firestoreService: FirestoreService(firestore: db),
        organizationId: 'alpha',
      );

  final bool empty;
  final AppException? failure;

  @override
  Future<List<DailySafetyMeetingReportRow>> buildDailySafetyMeetingReport({
    String? projectId,
    String? siteId,
    DateTime? from,
    DateTime? to,
  }) async {
    if (failure != null) throw failure!;
    if (empty) return const [];
    return const [
      DailySafetyMeetingReportRow(
        meetingId: 'm1',
        projectId: 'p1',
        projectName: 'Rosslyn Works',
        siteId: 's1',
        siteName: 'Rosslyn Site',
        date: '2026-11-03',
        status: DailySafetyMeetingStatus.completed,
        foremanId: 'uid-foreman',
        activityCount: 3,
        meetingPointCount: 4,
        presentCount: 12,
        absentCount: 1,
        concernCount: 2,
        correctiveActionCount: 1,
      ),
    ];
  }

  @override
  Future<List<SafetyAlertReportRow>> buildSafetyAlertsReport({
    String? siteId,
    DateTime? from,
    DateTime? to,
  }) async => [
    SafetyAlertReportRow(
      alertId: 'a1',
      siteId: 's1',
      siteName: 'Rosslyn Site',
      severity: SafetyAlertSeverity.high,
      category: SafetyAlertCategory.weather,
      status: SafetyAlertStatus.resolved,
      createdAt: DateTime(2026, 11, 1),
      resolvedAt: DateTime(2026, 11, 2),
    ),
  ];

  @override
  Future<List<CorrectiveActionReportRow>> buildCorrectiveActionsReport({
    String? siteId,
    DateTime? from,
    DateTime? to,
  }) async => [
    CorrectiveActionReportRow(
      actionId: 'c1',
      siteId: 's1',
      siteName: 'Rosslyn Site',
      title: 'Fix the scaffold tag',
      assignedTo: 'uid-2',
      assignedToName: 'Amina Otieno',
      dueDate: _due,
      status: CorrectiveActionStatus.inProgress,
    ),
  ];
}

class _StubAnalytics extends AnalyticsRepository {
  _StubAnalytics(FakeFirebaseFirestore db, {this.empty = false, this.failure})
    : super(
        firestoreService: FirestoreService(firestore: db),
        organizationId: 'alpha',
      );

  final bool empty;
  final AppException? failure;

  @override
  Future<AnalyticsDashboard> build({
    String? projectId,
    String? siteId,
    DateTime? from,
    DateTime? to,
  }) async {
    if (failure != null) throw failure!;
    return AnalyticsDashboard(
      meetings: SafetyMeetingMetrics(
        completedCount: empty ? 0 : 5,
        inProgressCount: empty ? 0 : 1,
        bySite: empty ? const {} : const {'Rosslyn Site': 6},
        byDate: empty ? const {} : const {'2026-11-03': 6},
      ),
      attendance: const AttendanceMetrics(presentCount: 12, absentCount: 3),
      concerns: const ConcernMetrics(
        totalCount: 2,
        openCount: 1,
        byCategory: {
          MeetingConcernCategory.safety: 1,
          MeetingConcernCategory.equipment: 1,
        },
      ),
      correctiveActions: CorrectiveActionMetrics(
        totalCount: empty ? 0 : 4,
        openCount: 1,
        inProgressCount: 1,
        completedCount: 1,
        overdueCount: 1,
      ),
      safetyAlerts: SafetyAlertMetrics(
        activeCount: empty ? 0 : 1,
        acknowledgedCount: 0,
        resolvedCount: empty ? 0 : 2,
        bySeverity: const {SafetyAlertSeverity.high: 3},
        byCategory: const {SafetyAlertCategory.weather: 3},
      ),
    );
  }
}

void main() {
  late FakeFirebaseFirestore firestore;
  final sw = TestLocale.sw;
  final en = lookupAppLocalizations(const Locale('en'));

  setUp(() async {
    firestore = FakeFirebaseFirestore();
    await firestore.doc('organizations/alpha').set({
      'name': 'Org alpha',
      'code': 'CODE-alpha',
      'status': 'active',
      'createdAt': Timestamp.now(),
      'updatedAt': Timestamp.now(),
    });
  });

  Widget app(AppRole role, Widget screen) =>
      ChangeNotifierProvider<SessionController>(
        create: (_) => _Session(role),
        child: MaterialApp(
          locale: TestLocale.locale,
          supportedLocales: TestLocale.supported,
          localizationsDelegates: TestLocale.delegates,
          builder: TestLocale.builder,
          home: Scaffold(body: screen),
        ),
      );

  Future<void> pumpReports(
    WidgetTester tester,
    AppRole role, {
    bool empty = false,
    AppException? failure,
    Locale locale = const Locale('sw'),
  }) async {
    TestLocale.use(locale, scale: 1.3);
    TestLocale.narrowPhone(tester);
    await tester.pumpWidget(
      app(
        role,
        ReportsScreen(
          repository: _StubReports(firestore, empty: empty, failure: failure),
          projectRepository: ProjectRepository(
            firestoreService: FirestoreService(firestore: firestore),
            organizationId: 'alpha',
          ),
          siteRepository: SiteRepository(
            firestoreService: FirestoreService(firestore: firestore),
            organizationId: 'alpha',
          ),
          organizationRepository: OrganizationRepository(
            firestoreService: FirestoreService(firestore: firestore),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> pumpAnalytics(
    WidgetTester tester,
    AppRole role, {
    bool empty = false,
    AppException? failure,
    Locale locale = const Locale('sw'),
  }) async {
    TestLocale.use(locale, scale: 1.3);
    TestLocale.narrowPhone(tester, height: 4000);
    await tester.pumpWidget(
      app(
        role,
        AnalyticsScreen(
          repository: _StubAnalytics(firestore, empty: empty, failure: failure),
          projectRepository: ProjectRepository(
            firestoreService: FirestoreService(firestore: firestore),
            organizationId: 'alpha',
          ),
          siteRepository: SiteRepository(
            firestoreService: FirestoreService(firestore: firestore),
            organizationId: 'alpha',
          ),
          organizationRepository: OrganizationRepository(
            firestoreService: FirestoreService(firestore: firestore),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tapText(WidgetTester tester, String text) async {
    await tester.ensureVisible(find.text(text).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text(text).first);
    await tester.pumpAndSettle();
  }

  group('Reports in Kiswahili at 320px and 1.3x text (PHASE 3c)', () {
    for (final role in [AppRole.admin, AppRole.siteManager]) {
      testWidgets('${role.name}: filters, the meetings report and its rows', (
        tester,
      ) async {
        await pumpReports(tester, role);
        expect(find.text(sw.navReports), findsOneWidget);
        expect(
          find.text(sw.repSubtitle(sw.navDailySafetyMeetings)),
          findsOneWidget,
        );
        expect(find.text(sw.repReport), findsOneWidget);
        for (final c in ReportCategory.values) {
          expect(find.text(localizedReportCategory(sw, c)), findsWidgets);
        }
        expect(find.text(sw.dsmProject), findsOneWidget);
        expect(find.text(sw.dsmAllProjects), findsOneWidget);
        expect(find.text(sw.commonSite), findsOneWidget);
        expect(find.text(sw.smAllSites), findsOneWidget);
        expect(find.text(sw.anDateRange), findsOneWidget);
        expect(find.text(sw.anAllDates), findsOneWidget);
        expect(find.text('Generate Report'), findsNothing);
        expect(tester.takeException(), isNull);

        await tapText(tester, sw.repGenerate);
        expect(find.text(sw.navMeetings), findsOneWidget);
        expect(find.text(sw.fdConcerns), findsOneWidget);
        // Once as a report type, once as the summary card.
        expect(find.text(sw.navCorrectiveActions), findsNWidgets(2));
        // Names and ids are shown as stored.
        expect(find.text('Rosslyn Works · Rosslyn Site'), findsOneWidget);
        expect(
          find.text(
            '2026-11-03 · '
            '${localizedDailyMeetingStatus(sw, DailySafetyMeetingStatus.completed)}',
          ),
          findsOneWidget,
        );
        expect(find.text(sw.repForeman('uid-foreman')), findsOneWidget);
        expect(find.text(sw.repActivitiesPoints(3, 4)), findsOneWidget);
        expect(find.text(sw.repAttendance(12, 1)), findsOneWidget);
        expect(find.text(sw.repConcernsActions(2, 1)), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('the Safety Alerts report', (tester) async {
      await pumpReports(tester, AppRole.siteManager);
      await tapText(tester, sw.navSafetyAlerts);
      expect(find.text(sw.repSubtitle(sw.navSafetyAlerts)), findsOneWidget);
      // The project filter belongs to the meetings report only.
      expect(find.text(sw.dsmProject), findsNothing);
      await tapText(tester, sw.repGenerate);
      expect(find.text(sw.anTotal), findsOneWidget);
      expect(find.text(sw.anActive), findsOneWidget);
      expect(find.text(sw.anResolved), findsOneWidget);
      expect(
        find.text(
          '${localizedAlertSeverity(sw, SafetyAlertSeverity.high)} · '
          '${localizedAlertCategory(sw, SafetyAlertCategory.weather)} · '
          '${localizedAlertStatus(sw, SafetyAlertStatus.resolved)}',
        ),
        findsOneWidget,
      );
      expect(
        find.text(
          '${sw.repCreated('2026-11-01')} · ${sw.repResolvedOn('2026-11-02')}',
        ),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('the Corrective Actions report, with an overdue row', (
      tester,
    ) async {
      await pumpReports(tester, AppRole.siteManager);
      await tapText(tester, sw.navCorrectiveActions);
      await tapText(tester, sw.repGenerate);
      expect(find.text(sw.anOverdue), findsNWidgets(2));
      expect(find.text(sw.anCompleted), findsOneWidget);
      expect(find.text('Fix the scaffold tag'), findsOneWidget);
      expect(find.text(sw.repAssigned('Amina Otieno')), findsOneWidget);
      expect(
        find.text(
          '${sw.repDue('2026-11-02')} · '
          '${localizedCorrectiveActionStatus(sw, CorrectiveActionStatus.inProgress)}',
        ),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('no results', (tester) async {
      await pumpReports(tester, AppRole.siteManager, empty: true);
      await tapText(tester, sw.repGenerate);
      expect(find.text(sw.repEmpty), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    for (final (failure, expected) in [
      (const DataException('A data error occurred.'), sw.loadErrorGeneric),
      (
        const PermissionDeniedException('You do not have permission.'),
        sw.errorPermissionDenied,
      ),
      (
        const NetworkException('Firestore is currently unavailable.'),
        sw.errorNetwork,
      ),
    ]) {
      testWidgets('a failure is shown in Kiswahili, never raw: '
          '${failure.message}', (tester) async {
        await pumpReports(tester, AppRole.siteManager, failure: failure);
        await tapText(tester, sw.repGenerate);
        expect(find.text(expected), findsOneWidget);
        expect(find.text(failure.message), findsNothing);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('a worker is refused in Kiswahili', (tester) async {
      await pumpReports(tester, AppRole.worker);
      expect(find.text(sw.repNoAccess), findsOneWidget);
    });

    testWidgets('English is unchanged', (tester) async {
      await pumpReports(
        tester,
        AppRole.siteManager,
        locale: const Locale('en'),
      );
      expect(find.text('Reports'), findsOneWidget);
      expect(
        find.text('Generate a report on Daily Safety Meetings.'),
        findsOneWidget,
      );
      await tapText(tester, 'Generate Report');
      expect(find.text('Foreman: uid-foreman'), findsOneWidget);
      expect(find.text('3 activities · 4 meeting points'), findsOneWidget);
      expect(find.text('Attendance: 12 present, 1 absent'), findsOneWidget);
      expect(find.text('2 concerns · 1 corrective actions'), findsOneWidget);
      expect(find.text('2026-11-03 · Completed'), findsOneWidget);
      await tapText(tester, 'Corrective Actions');
      await tapText(tester, 'Generate Report');
      expect(find.text('Assigned: Amina Otieno'), findsOneWidget);
      expect(find.text('Due 2026-11-02 · In Progress'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('Analytics in Kiswahili at 320px and 1.3x text (PHASE 3c)', () {
    for (final role in [AppRole.admin, AppRole.siteManager]) {
      testWidgets('${role.name}: filters, empty state and the dashboard', (
        tester,
      ) async {
        await pumpAnalytics(tester, role);
        expect(find.text(sw.navAnalytics), findsOneWidget);
        expect(find.text(sw.anSubtitle), findsOneWidget);
        expect(find.text(sw.dsmAllProjects), findsOneWidget);
        expect(find.text(sw.anAllDates), findsOneWidget);
        expect(find.text(sw.anEmpty), findsOneWidget);
        expect(tester.takeException(), isNull);

        await tapText(tester, sw.commonRefresh);
        for (final title in [
          sw.anSafetyMeetings,
          sw.anAttendance,
          sw.fdConcerns,
          sw.navCorrectiveActions,
          sw.navSafetyAlerts,
          sw.anMeetingsBySite,
          sw.anMeetingsByDate,
          sw.anPresent,
          sw.anAbsent,
          sw.anAttendancePercent,
          sw.anConcernsByCategory,
          sw.anCompletionRate,
          sw.anOverdue,
          sw.anAcknowledged,
          sw.anAlertsBySeverity,
          sw.anAlertsByCategory,
          localizedConcernCategory(sw, MeetingConcernCategory.equipment),
          localizedAlertSeverity(sw, SafetyAlertSeverity.high),
          localizedAlertCategory(sw, SafetyAlertCategory.weather),
        ]) {
          expect(find.text(title), findsWidgets, reason: title);
        }
        // Site names and dates are data, shown as stored.
        expect(find.text('Rosslyn Site'), findsOneWidget);
        expect(find.text('2026-11-03'), findsOneWidget);
        expect(find.text('80%'), findsOneWidget);
        for (final english in ['Attendance', 'Total', 'Overdue', 'Refresh']) {
          expect(find.text(english), findsNothing, reason: english);
        }
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('no data for the filters', (tester) async {
      await pumpAnalytics(tester, AppRole.siteManager, empty: true);
      await tapText(tester, sw.commonRefresh);
      expect(find.text(sw.anNoData), findsOneWidget);
    });

    testWidgets('an unknown failure shows the general Kiswahili message', (
      tester,
    ) async {
      const failure = DataException('A data error occurred.');
      await pumpAnalytics(tester, AppRole.siteManager, failure: failure);
      await tapText(tester, sw.commonRefresh);
      expect(find.text(sw.loadErrorGeneric), findsOneWidget);
      expect(find.text(failure.message), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a worker is refused in Kiswahili', (tester) async {
      await pumpAnalytics(tester, AppRole.worker);
      expect(find.text(sw.anNoAccess), findsOneWidget);
    });

    testWidgets('English is unchanged', (tester) async {
      await pumpAnalytics(
        tester,
        AppRole.siteManager,
        locale: const Locale('en'),
      );
      expect(find.text('Analytics'), findsOneWidget);
      expect(
        find.text('Choose your filters and tap Refresh to load the dashboard.'),
        findsOneWidget,
      );
      await tapText(tester, 'Refresh');
      for (final text in [
        'Safety Meetings',
        'Attendance %',
        'Concerns by category',
        'Equipment',
        'Completion Rate',
        'Alerts by severity',
        'High',
        'Weather',
      ]) {
        expect(find.text(text), findsWidgets, reason: text);
      }
      expect(tester.takeException(), isNull);
    });
  });

  group('helpers (PHASE 3c)', () {
    test('report categories: English is the model label', () {
      for (final c in ReportCategory.values) {
        expect(localizedReportCategory(en, c), c.label);
        expect(localizedReportCategory(sw, c), isNot(c.label));
      }
    });

    test('errors: English word for word; Kiswahili never raw', () {
      const raw = DataException('Some Firestore detail.');
      expect(localizedReportError(en, raw), raw.message);
      expect(localizedReportError(sw, raw), sw.loadErrorGeneric);
      expect(
        localizedReportError(sw, const AuthException('x')),
        sw.errorSignIn,
      );
    });
  });
}
