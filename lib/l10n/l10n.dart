import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import '../features/authentication/domain/app_role.dart';
import '../features/authentication/domain/officer_title.dart';
import 'generated/app_localizations.dart';

export 'generated/app_localizations.dart';

/// PHASE 3b — the app's languages. English is the default and the
/// fallback; Kiswahili is the second language.
enum AppLanguage {
  english('en', 'English'),
  kiswahili('sw', 'Kiswahili');

  const AppLanguage(this.code, this.nativeName);

  /// The code stored on the profile (`preferredLanguage`).
  final String code;

  /// Always shown in its own language, so anyone can find theirs.
  final String nativeName;

  Locale get locale => Locale(code);

  /// The language for [code]; English for null or anything unknown.
  static AppLanguage fromCode(String? code) => values.firstWhere(
    (language) => language.code == code,
    orElse: () => english,
  );
}

/// Everything [MaterialApp] needs for English and Kiswahili: the app's
/// own strings plus Flutter's Material, Cupertino and widget strings.
const List<LocalizationsDelegate<Object>> appLocalizationsDelegates = [
  AppLocalizations.delegate,
  GlobalMaterialLocalizations.delegate,
  GlobalWidgetsLocalizations.delegate,
  GlobalCupertinoLocalizations.delegate,
];

/// The app's strings for [context]: the active language's, or English
/// when no localisation is in scope (a bare widget under test). Never
/// null, so no screen can show a raw key.
AppLocalizations l10nOf(BuildContext context) =>
    AppLocalizations.of(context) ?? lookupAppLocalizations(const Locale('en'));

extension AppLocalizationsContext on BuildContext {
  /// Shorthand for [l10nOf].
  AppLocalizations get l10n => l10nOf(this);
}

/// The role's name in the active language — [AppRole.label] stays the
/// English name used in records and tests.
///
/// A Safety Officer is named with their [title] when the Admin has set one.
String localizedRole(
  AppLocalizations l10n,
  AppRole role, [
  OfficerTitle? title,
]) => switch (role) {
  AppRole.admin => l10n.roleAdmin,
  AppRole.siteManager => l10n.roleSiteManager,
  AppRole.foreman => l10n.roleForeman,
  AppRole.worker => l10n.roleWorker,
  AppRole.safetyOfficer => switch (title) {
    OfficerTitle.ssho => l10n.officerSsho,
    OfficerTitle.siteEngineer => l10n.officerSiteEngineer,
    null => l10n.roleSafetyOfficer,
  },
};

/// A navigation label (menu entry, section title, phone tab or page title)
/// in the active language.
///
/// The menus are built from constant English labels — they also identify
/// the entries in tests — so they are translated here, where they are
/// drawn. A label without a translation is shown in English, never as a
/// key.
String localizedNavLabel(AppLocalizations l10n, String english) =>
    switch (english) {
      'Dashboard' => l10n.navDashboard,
      'Home' => l10n.navHome,
      'Projects' => l10n.navProjects,
      'Sites' => l10n.navSites,
      'Site Workers' => l10n.navSiteWorkers,
      'Safety Videos' => l10n.navSafetyVideos,
      'Safety Video Library' => l10n.navSafetyVideoLibrary,
      'Briefings' => l10n.navBriefings,
      'Crew Briefings' => l10n.navCrewBriefings,
      'Project Induction' => l10n.navProjectInduction,
      'Report a Safety Issue' => l10n.navReportSafetyIssue,
      'Stop Work' => l10n.navStopWork,
      'Report Issue' => l10n.navReportIssueTab,
      'Hazards' => l10n.navHazards,
      'Incidents' => l10n.navIncidents,
      'Inspections' => l10n.navInspections,
      'Risk Assessments' => l10n.navRiskAssessments,
      'Risk Assessments (AHA)' => l10n.navRiskAssessmentsAha,
      'Monthly Man-Hours' => l10n.navManHours,
      'Corrective Actions' => l10n.navCorrectiveActions,
      'Safety Alerts' => l10n.navSafetyAlerts,
      'Notifications' => l10n.navNotifications,
      'Daily Safety Meetings' => l10n.navDailySafetyMeetings,
      'Weekly & Monthly Meetings' => l10n.navWeeklyMonthlyMeetings,
      'Safety Meeting Points' => l10n.navSafetyMeetingPoints,
      'Meetings' => l10n.navMeetings,
      'Analytics' => l10n.navAnalytics,
      'Insights' => l10n.navInsights,
      'Reports' => l10n.navReports,
      'Administration' => l10n.navAdministration,
      'Admin' => l10n.navAdmin,
      'Pending Approvals' => l10n.navPendingApprovals,
      'Approvals' => l10n.navApprovals,
      'Active Users' => l10n.navActiveUsers,
      'Suspended Users' => l10n.navSuspendedUsers,
      'My Workers' => l10n.navMyWorkers,
      'Settings' => l10n.navSettings,
      'Operations' => l10n.navOperations,
      'Schedules & Make-safe' => l10n.navSchedulesMakeSafe,
      'Learning Concerns' => l10n.navLearningConcerns,
      'Safety Plan Reviews' => l10n.navSafetyPlanReviews,
      'Safety' => l10n.navSafety,
      'Meetings & Learning' => l10n.navMeetingsLearning,
      'Projects & Sites' => l10n.navProjectsSites,
      'Safety Plans' => l10n.navSafetyPlans,
      'Work' => l10n.navWork,
      'Work Schedule' => l10n.navWorkSchedule,
      'Weekly Planner' => l10n.navWeeklyPlanner,
      'This Week on Site' => l10n.navThisWeekOnSite,
      'Reviews' => l10n.navReviews,
      'Plan Reviews' => l10n.navPlanReviews,
      _ => english,
    };
