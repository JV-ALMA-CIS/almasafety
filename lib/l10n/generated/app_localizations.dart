import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart' as intl;

import 'app_localizations_en.dart';
import 'app_localizations_sw.dart';

// ignore_for_file: type=lint

/// Callers can lookup localized strings with an instance of AppLocalizations
/// returned by `AppLocalizations.of(context)`.
///
/// Applications need to include `AppLocalizations.delegate()` in their app's
/// `localizationDelegates` list, and the locales they support in the app's
/// `supportedLocales` list. For example:
///
/// ```dart
/// import 'generated/app_localizations.dart';
///
/// return MaterialApp(
///   localizationsDelegates: AppLocalizations.localizationsDelegates,
///   supportedLocales: AppLocalizations.supportedLocales,
///   home: MyApplicationHome(),
/// );
/// ```
///
/// ## Update pubspec.yaml
///
/// Please make sure to update your pubspec.yaml to include the following
/// packages:
///
/// ```yaml
/// dependencies:
///   # Internationalization support.
///   flutter_localizations:
///     sdk: flutter
///   intl: any # Use the pinned version from flutter_localizations
///
///   # Rest of dependencies
/// ```
///
/// ## iOS Applications
///
/// iOS applications define key application metadata, including supported
/// locales, in an Info.plist file that is built into the application bundle.
/// To configure the locales supported by your app, you’ll need to edit this
/// file.
///
/// First, open your project’s ios/Runner.xcworkspace Xcode workspace file.
/// Then, in the Project Navigator, open the Info.plist file under the Runner
/// project’s Runner folder.
///
/// Next, select the Information Property List item, select Add Item from the
/// Editor menu, then select Localizations from the pop-up menu.
///
/// Select and expand the newly-created Localizations item then, for each
/// locale your application supports, add a new item and select the locale
/// you wish to add from the pop-up menu in the Value field. This list should
/// be consistent with the languages listed in the AppLocalizations.supportedLocales
/// property.
abstract class AppLocalizations {
  AppLocalizations(String locale)
    : localeName = intl.Intl.canonicalizedLocale(locale.toString());

  final String localeName;

  static AppLocalizations? of(BuildContext context) {
    return Localizations.of<AppLocalizations>(context, AppLocalizations);
  }

  static const LocalizationsDelegate<AppLocalizations> delegate =
      _AppLocalizationsDelegate();

  /// A list of this localizations delegate along with the default localizations
  /// delegates.
  ///
  /// Returns a list of localizations delegates containing this delegate along with
  /// GlobalMaterialLocalizations.delegate, GlobalCupertinoLocalizations.delegate,
  /// and GlobalWidgetsLocalizations.delegate.
  ///
  /// Additional delegates can be added by appending to this list in
  /// MaterialApp. This list does not have to be used at all if a custom list
  /// of delegates is preferred or required.
  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates =
      <LocalizationsDelegate<dynamic>>[
        delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
      ];

  /// A list of this localizations delegate's supported locales.
  static const List<Locale> supportedLocales = <Locale>[
    Locale('en'),
    Locale('sw'),
  ];

  /// App shell / navigation text.
  ///
  /// In en, this message translates to:
  /// **'Dashboard'**
  String get navDashboard;

  /// Phone bottom-bar tab: keep short.
  ///
  /// In en, this message translates to:
  /// **'Home'**
  String get navHome;

  /// App shell / navigation text.
  ///
  /// In en, this message translates to:
  /// **'Projects'**
  String get navProjects;

  /// App shell / navigation text.
  ///
  /// In en, this message translates to:
  /// **'Sites'**
  String get navSites;

  /// App shell / navigation text.
  ///
  /// In en, this message translates to:
  /// **'Site Workers'**
  String get navSiteWorkers;

  /// App shell / navigation text.
  ///
  /// In en, this message translates to:
  /// **'Safety Videos'**
  String get navSafetyVideos;

  /// App shell / navigation text.
  ///
  /// In en, this message translates to:
  /// **'Safety Video Library'**
  String get navSafetyVideoLibrary;

  /// App shell / navigation text.
  ///
  /// In en, this message translates to:
  /// **'Briefings'**
  String get navBriefings;

  /// App shell / navigation text.
  ///
  /// In en, this message translates to:
  /// **'Crew Briefings'**
  String get navCrewBriefings;

  /// App shell / navigation text.
  ///
  /// In en, this message translates to:
  /// **'Report a Safety Issue'**
  String get navReportSafetyIssue;

  /// Stop Work screens.
  ///
  /// In en, this message translates to:
  /// **'Stop Work'**
  String get navStopWork;

  /// Phone bottom-bar tab: keep short (about 14 characters).
  ///
  /// In en, this message translates to:
  /// **'Report Issue'**
  String get navReportIssueTab;

  /// App shell / navigation text.
  ///
  /// In en, this message translates to:
  /// **'Hazards'**
  String get navHazards;

  /// App shell / navigation text.
  ///
  /// In en, this message translates to:
  /// **'Incidents'**
  String get navIncidents;

  /// App shell / navigation text.
  ///
  /// In en, this message translates to:
  /// **'Inspections'**
  String get navInspections;

  /// App shell / navigation text.
  ///
  /// In en, this message translates to:
  /// **'Risk Assessments'**
  String get navRiskAssessments;

  /// App shell / navigation text.
  ///
  /// In en, this message translates to:
  /// **'Risk Assessments (AHA)'**
  String get navRiskAssessmentsAha;

  /// App shell / navigation text.
  ///
  /// In en, this message translates to:
  /// **'Monthly Man-Hours'**
  String get navManHours;

  /// App shell / navigation text.
  ///
  /// In en, this message translates to:
  /// **'Corrective Actions'**
  String get navCorrectiveActions;

  /// App shell / navigation text.
  ///
  /// In en, this message translates to:
  /// **'Safety Alerts'**
  String get navSafetyAlerts;

  /// App shell / navigation text.
  ///
  /// In en, this message translates to:
  /// **'Notifications'**
  String get navNotifications;

  /// App shell / navigation text.
  ///
  /// In en, this message translates to:
  /// **'Daily Safety Meetings'**
  String get navDailySafetyMeetings;

  /// App shell / navigation text.
  ///
  /// In en, this message translates to:
  /// **'Weekly & Monthly Meetings'**
  String get navWeeklyMonthlyMeetings;

  /// App shell / navigation text.
  ///
  /// In en, this message translates to:
  /// **'Safety Meeting Points'**
  String get navSafetyMeetingPoints;

  /// Phone bottom-bar tab: keep short.
  ///
  /// In en, this message translates to:
  /// **'Meetings'**
  String get navMeetings;

  /// App shell / navigation text.
  ///
  /// In en, this message translates to:
  /// **'Analytics'**
  String get navAnalytics;

  /// Phone bottom-bar tab: keep short.
  ///
  /// In en, this message translates to:
  /// **'Insights'**
  String get navInsights;

  /// App shell / navigation text.
  ///
  /// In en, this message translates to:
  /// **'Reports'**
  String get navReports;

  /// App shell / navigation text.
  ///
  /// In en, this message translates to:
  /// **'Administration'**
  String get navAdministration;

  /// App shell / navigation text.
  ///
  /// In en, this message translates to:
  /// **'Admin'**
  String get navAdmin;

  /// App shell / navigation text.
  ///
  /// In en, this message translates to:
  /// **'Pending Approvals'**
  String get navPendingApprovals;

  /// Phone bottom-bar tab: keep short.
  ///
  /// In en, this message translates to:
  /// **'Approvals'**
  String get navApprovals;

  /// App shell / navigation text.
  ///
  /// In en, this message translates to:
  /// **'Active Users'**
  String get navActiveUsers;

  /// App shell / navigation text.
  ///
  /// In en, this message translates to:
  /// **'Suspended Users'**
  String get navSuspendedUsers;

  /// App shell / navigation text.
  ///
  /// In en, this message translates to:
  /// **'My Workers'**
  String get navMyWorkers;

  /// App shell / navigation text.
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get navSettings;

  /// App shell / navigation text.
  ///
  /// In en, this message translates to:
  /// **'Operations'**
  String get navOperations;

  /// App shell / navigation text.
  ///
  /// In en, this message translates to:
  /// **'Schedules & Make-safe'**
  String get navSchedulesMakeSafe;

  /// App shell / navigation text.
  ///
  /// In en, this message translates to:
  /// **'Learning Concerns'**
  String get navLearningConcerns;

  /// App shell / navigation text.
  ///
  /// In en, this message translates to:
  /// **'Safety Plan Reviews'**
  String get navSafetyPlanReviews;

  /// App shell / navigation text.
  ///
  /// In en, this message translates to:
  /// **'Safety'**
  String get navSafety;

  /// App shell / navigation text.
  ///
  /// In en, this message translates to:
  /// **'Meetings & Learning'**
  String get navMeetingsLearning;

  /// App shell / navigation text.
  ///
  /// In en, this message translates to:
  /// **'Projects & Sites'**
  String get navProjectsSites;

  /// App shell / navigation text.
  ///
  /// In en, this message translates to:
  /// **'Safety Plans'**
  String get navSafetyPlans;

  /// App shell / navigation text.
  ///
  /// In en, this message translates to:
  /// **'Work'**
  String get navWork;

  /// App shell / navigation text.
  ///
  /// In en, this message translates to:
  /// **'Work Schedule'**
  String get navWorkSchedule;

  /// App shell / navigation text.
  ///
  /// In en, this message translates to:
  /// **'Admin'**
  String get roleAdmin;

  /// App shell / navigation text.
  ///
  /// In en, this message translates to:
  /// **'Site Manager'**
  String get roleSiteManager;

  /// App shell / navigation text.
  ///
  /// In en, this message translates to:
  /// **'Foreman / Site Supervisor'**
  String get roleForeman;

  /// App shell / navigation text.
  ///
  /// In en, this message translates to:
  /// **'Worker'**
  String get roleWorker;

  /// App shell / navigation text.
  ///
  /// In en, this message translates to:
  /// **'Safety Officer'**
  String get roleSafetyOfficer;

  /// Titles of the Safety Officer role (same permissions).
  ///
  /// In en, this message translates to:
  /// **'Safety Officer (SSHO)'**
  String get officerSsho;

  /// Titles of the Safety Officer role (same permissions).
  ///
  /// In en, this message translates to:
  /// **'Safety Officer (Site Engineer)'**
  String get officerSiteEngineer;

  /// Titles of the Safety Officer role (same permissions).
  ///
  /// In en, this message translates to:
  /// **'Title (both do the same Safety Officer work)'**
  String get officerTitleLabel;

  /// Titles of the Safety Officer role (same permissions).
  ///
  /// In en, this message translates to:
  /// **'Set title'**
  String get officerTitleSet;

  /// Titles of the Safety Officer role (same permissions).
  ///
  /// In en, this message translates to:
  /// **'{name} is now shown as {title}.'**
  String officerTitleSaved(String name, String title);

  /// Titles of the Safety Officer role (same permissions).
  ///
  /// In en, this message translates to:
  /// **'Choose SSHO or Site Engineer.'**
  String get officerTitleRequired;

  /// App shell / navigation text.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get actionCancel;

  /// App shell / navigation text.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get actionSave;

  /// App shell / navigation text.
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get actionClose;

  /// App shell / navigation text.
  ///
  /// In en, this message translates to:
  /// **'Try again'**
  String get actionRetry;

  /// App shell / navigation text.
  ///
  /// In en, this message translates to:
  /// **'Send'**
  String get actionSend;

  /// App shell / navigation text.
  ///
  /// In en, this message translates to:
  /// **'Sign Out'**
  String get actionSignOut;

  /// App shell / navigation text.
  ///
  /// In en, this message translates to:
  /// **'Loading…'**
  String get commonLoading;

  /// App shell / navigation text.
  ///
  /// In en, this message translates to:
  /// **'Notifications'**
  String get shellNotificationsTooltip;

  /// App shell / navigation text.
  ///
  /// In en, this message translates to:
  /// **'Your account, how the app looks, and this device.'**
  String get settingsSubtitle;

  /// App shell / navigation text.
  ///
  /// In en, this message translates to:
  /// **'Account'**
  String get settingsAccount;

  /// App shell / navigation text.
  ///
  /// In en, this message translates to:
  /// **'Unnamed account'**
  String get settingsUnnamedAccount;

  /// App shell / navigation text.
  ///
  /// In en, this message translates to:
  /// **'Appearance'**
  String get settingsAppearance;

  /// App shell / navigation text.
  ///
  /// In en, this message translates to:
  /// **'Text size'**
  String get settingsTextSize;

  /// App shell / navigation text.
  ///
  /// In en, this message translates to:
  /// **'Notifications'**
  String get settingsNotifications;

  /// App shell / navigation text.
  ///
  /// In en, this message translates to:
  /// **'Saved on this phone'**
  String get settingsSavedOnPhone;

  /// App shell / navigation text.
  ///
  /// In en, this message translates to:
  /// **'Help & about'**
  String get settingsHelpAbout;

  /// App shell / navigation text.
  ///
  /// In en, this message translates to:
  /// **'Same as this device'**
  String get appearanceSystem;

  /// App shell / navigation text.
  ///
  /// In en, this message translates to:
  /// **'Light'**
  String get appearanceLight;

  /// App shell / navigation text.
  ///
  /// In en, this message translates to:
  /// **'Dark'**
  String get appearanceDark;

  /// App shell / navigation text.
  ///
  /// In en, this message translates to:
  /// **'Normal'**
  String get textSizeNormal;

  /// App shell / navigation text.
  ///
  /// In en, this message translates to:
  /// **'Large'**
  String get textSizeLarge;

  /// App shell / navigation text.
  ///
  /// In en, this message translates to:
  /// **'Easier to read outdoors'**
  String get textSizeLargeHint;

  /// App shell / navigation text.
  ///
  /// In en, this message translates to:
  /// **'Language'**
  String get settingsLanguage;

  /// Operational records are never translated.
  ///
  /// In en, this message translates to:
  /// **'Menus and buttons use this language on every device you sign in to. Reports and records keep the language they were written in.'**
  String get settingsLanguageHint;

  /// App text.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t save your language. Please try again.'**
  String get settingsLanguageSaveFailed;

  /// Always shown in its own language.
  ///
  /// In en, this message translates to:
  /// **'English'**
  String get languageEnglish;

  /// Always shown in its own language.
  ///
  /// In en, this message translates to:
  /// **'Kiswahili'**
  String get languageKiswahili;

  /// App shell / navigation text.
  ///
  /// In en, this message translates to:
  /// **'Sign out?'**
  String get signOutConfirmTitle;

  /// App shell / navigation text.
  ///
  /// In en, this message translates to:
  /// **'To sign in again you will need your PIN, or your email and password. Entries saved on this phone and not yet sent stay on this phone.'**
  String get signOutConfirmBody;

  /// App text.
  ///
  /// In en, this message translates to:
  /// **'Saving your language…'**
  String get settingsLanguageSaving;

  /// Shown when the server refuses the save (permission-denied).
  ///
  /// In en, this message translates to:
  /// **'Your language wasn\'t saved: this account isn\'t allowed to change it yet. Please tell your administrator.'**
  String get settingsLanguageSaveDenied;

  /// App text.
  ///
  /// In en, this message translates to:
  /// **'You\'re offline, so your language wasn\'t saved. Try again when you have signal.'**
  String get settingsLanguageSaveOffline;

  /// App text.
  ///
  /// In en, this message translates to:
  /// **'Sign in again to choose your language.'**
  String get settingsLanguageSaveSignedOut;

  /// App text.
  ///
  /// In en, this message translates to:
  /// **'See all'**
  String get commonSeeAll;

  /// App text.
  ///
  /// In en, this message translates to:
  /// **'Retry'**
  String get commonRetry;

  /// App text.
  ///
  /// In en, this message translates to:
  /// **'Refresh'**
  String get commonRefresh;

  /// App text.
  ///
  /// In en, this message translates to:
  /// **'Your account is not yet assigned to an organization.'**
  String get dashNoOrganization;

  /// App text.
  ///
  /// In en, this message translates to:
  /// **'You have not been assigned to a site yet.'**
  String get dashNoSite;

  /// App text.
  ///
  /// In en, this message translates to:
  /// **'Your dashboard will appear once you are assigned to an organization.'**
  String get dashNoOrganizationYet;

  /// App text.
  ///
  /// In en, this message translates to:
  /// **'What\'s Due'**
  String get dashWhatsDue;

  /// App text.
  ///
  /// In en, this message translates to:
  /// **'Today\'s Meeting'**
  String get dashTodaysMeeting;

  /// App text.
  ///
  /// In en, this message translates to:
  /// **'Pre-Start Check'**
  String get dashPreStartCheck;

  /// App text.
  ///
  /// In en, this message translates to:
  /// **'My Briefings'**
  String get dashMyBriefings;

  /// App text.
  ///
  /// In en, this message translates to:
  /// **'All briefings'**
  String get dashAllBriefings;

  /// App text.
  ///
  /// In en, this message translates to:
  /// **'No active work sites are assigned to your account.'**
  String get dashNoActiveSites;

  /// App text.
  ///
  /// In en, this message translates to:
  /// **'My Safety Reports'**
  String get dashMySafetyReports;

  /// App text.
  ///
  /// In en, this message translates to:
  /// **'My Corrective Actions'**
  String get dashMyCorrectiveActions;

  /// KPI label under a number.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{action open} other{actions open}}'**
  String dashActionsOpen(int count);

  /// App text.
  ///
  /// In en, this message translates to:
  /// **'No meeting started today.'**
  String get dashNoMeetingToday;

  /// App text.
  ///
  /// In en, this message translates to:
  /// **'Today\'s meeting is complete.'**
  String get dashMeetingComplete;

  /// App text.
  ///
  /// In en, this message translates to:
  /// **'Today\'s meeting is in progress.'**
  String get dashMeetingInProgress;

  /// App text.
  ///
  /// In en, this message translates to:
  /// **'Start'**
  String get dashStart;

  /// App text.
  ///
  /// In en, this message translates to:
  /// **'View'**
  String get dashView;

  /// App text.
  ///
  /// In en, this message translates to:
  /// **'Resume'**
  String get dashResume;

  /// App text.
  ///
  /// In en, this message translates to:
  /// **'Crew Pre-Start Checks'**
  String get dashCrewPreStartChecks;

  /// App text.
  ///
  /// In en, this message translates to:
  /// **'Crew Safety Briefings'**
  String get dashCrewSafetyBriefings;

  /// App text.
  ///
  /// In en, this message translates to:
  /// **'Site Workers'**
  String get dashSiteWorkers;

  /// KPI label under a number.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{worker} other{workers}}'**
  String dashWorkers(int count);

  /// App text.
  ///
  /// In en, this message translates to:
  /// **'Safety Reports'**
  String get dashSafetyReports;

  /// App text.
  ///
  /// In en, this message translates to:
  /// **'Corrective Actions'**
  String get dashCorrectiveActions;

  /// App text.
  ///
  /// In en, this message translates to:
  /// **'assigned to you'**
  String get dashAssignedToYou;

  /// App text.
  ///
  /// In en, this message translates to:
  /// **'open on your sites'**
  String get dashOpenOnYourSites;

  /// App text.
  ///
  /// In en, this message translates to:
  /// **'Quick Actions'**
  String get dashQuickActions;

  /// App text.
  ///
  /// In en, this message translates to:
  /// **'My Workers'**
  String get dashMyWorkers;

  /// App text.
  ///
  /// In en, this message translates to:
  /// **'Site KPIs'**
  String get dashSiteKpis;

  /// App text.
  ///
  /// In en, this message translates to:
  /// **'meetings'**
  String get dashKpiMeetings;

  /// App text.
  ///
  /// In en, this message translates to:
  /// **'present'**
  String get dashKpiPresent;

  /// App text.
  ///
  /// In en, this message translates to:
  /// **'open concerns'**
  String get dashKpiOpenConcerns;

  /// App text.
  ///
  /// In en, this message translates to:
  /// **'Briefing Compliance'**
  String get dashBriefingCompliance;

  /// App text.
  ///
  /// In en, this message translates to:
  /// **'View briefing compliance'**
  String get dashViewBriefingCompliance;

  /// App text.
  ///
  /// In en, this message translates to:
  /// **'Video and in-person briefings by site, activity and person.'**
  String get dashBriefingComplianceHint;

  /// App text.
  ///
  /// In en, this message translates to:
  /// **'open'**
  String get dashKpiOpen;

  /// App text.
  ///
  /// In en, this message translates to:
  /// **'overdue'**
  String get dashKpiOverdue;

  /// App text.
  ///
  /// In en, this message translates to:
  /// **'completed'**
  String get dashKpiCompleted;

  /// App text.
  ///
  /// In en, this message translates to:
  /// **'in progress'**
  String get dashKpiInProgress;

  /// App text.
  ///
  /// In en, this message translates to:
  /// **'Meetings'**
  String get dashMeetings;

  /// App text.
  ///
  /// In en, this message translates to:
  /// **'Attention Required'**
  String get dashAttentionRequired;

  /// App text.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 incident is waiting for investigation.} other{{count} incidents are waiting for investigation.}}'**
  String dashIncidentsToInvestigate(int count);

  /// App text.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 corrective action is overdue.} other{{count} corrective actions are overdue.}}'**
  String dashActionsOverdue(int count);

  /// App text.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 hazard is still open.} other{{count} hazards are still open.}}'**
  String dashHazardsOpen(int count);

  /// App text.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 meeting concern is still open.} other{{count} meeting concerns are still open.}}'**
  String dashConcernsOpen(int count);

  /// App text.
  ///
  /// In en, this message translates to:
  /// **'Nothing needs attention right now.'**
  String get dashNothingNeedsAttention;

  /// App text.
  ///
  /// In en, this message translates to:
  /// **'Read-only safety oversight across every JV project and site'**
  String get dashSoSubtitle;

  /// App text.
  ///
  /// In en, this message translates to:
  /// **'Your Safety Officer membership is not linked to an organization yet.'**
  String get dashSoNoOrganization;

  /// App text.
  ///
  /// In en, this message translates to:
  /// **'Safety overview'**
  String get dashSafetyOverview;

  /// App text.
  ///
  /// In en, this message translates to:
  /// **'open hazards'**
  String get dashKpiOpenHazards;

  /// App text.
  ///
  /// In en, this message translates to:
  /// **'open incidents'**
  String get dashKpiOpenIncidents;

  /// App text.
  ///
  /// In en, this message translates to:
  /// **'open corrective actions'**
  String get dashKpiOpenCorrectiveActions;

  /// App text.
  ///
  /// In en, this message translates to:
  /// **'overdue actions'**
  String get dashKpiOverdueActions;

  /// App text.
  ///
  /// In en, this message translates to:
  /// **'awaiting verification'**
  String get dashKpiAwaitingVerification;

  /// App text.
  ///
  /// In en, this message translates to:
  /// **'active alerts'**
  String get dashKpiActiveAlerts;

  /// App text.
  ///
  /// In en, this message translates to:
  /// **'Today\'s Pre-Start'**
  String get dashTodaysPreStart;

  /// App text.
  ///
  /// In en, this message translates to:
  /// **'Could not load sites.'**
  String get dashCouldNotLoadSites;

  /// App text.
  ///
  /// In en, this message translates to:
  /// **'No active sites yet.'**
  String get dashNoActiveSitesYet;

  /// App text.
  ///
  /// In en, this message translates to:
  /// **'Site'**
  String get dashSite;

  /// App text.
  ///
  /// In en, this message translates to:
  /// **'Projects & sites'**
  String get dashProjectsSites;

  /// App text.
  ///
  /// In en, this message translates to:
  /// **'Browse every JV project and site'**
  String get dashBrowseProjects;

  /// App text.
  ///
  /// In en, this message translates to:
  /// **'Sites, activities and their safety records — read only.'**
  String get dashBrowseProjectsHint;

  /// App text.
  ///
  /// In en, this message translates to:
  /// **'Your Safety Officer access is currently suspended. Please contact an administrator.'**
  String get dashSoSuspended;

  /// App text.
  ///
  /// In en, this message translates to:
  /// **'JV ALMA CIS — system administration'**
  String get dashAdminSubtitle;

  /// App text.
  ///
  /// In en, this message translates to:
  /// **'System administration'**
  String get dashSystemAdministration;

  /// App text.
  ///
  /// In en, this message translates to:
  /// **'Pending Approvals'**
  String get dashPendingApprovals;

  /// App text.
  ///
  /// In en, this message translates to:
  /// **'Review new accounts and assign their role.'**
  String get dashPendingApprovalsHint;

  /// App text.
  ///
  /// In en, this message translates to:
  /// **'Users'**
  String get dashUsers;

  /// App text.
  ///
  /// In en, this message translates to:
  /// **'Active and suspended accounts, roles and memberships.'**
  String get dashUsersHint;

  /// App text.
  ///
  /// In en, this message translates to:
  /// **'Projects & Sites'**
  String get dashProjectsAndSites;

  /// App text.
  ///
  /// In en, this message translates to:
  /// **'Organization structure and who works at each site.'**
  String get dashProjectsAndSitesHint;

  /// App text.
  ///
  /// In en, this message translates to:
  /// **'Safety records are not part of this role'**
  String get dashAdminNoSafetyTitle;

  /// App text.
  ///
  /// In en, this message translates to:
  /// **'Site Managers, Foremen, Workers and Safety Officers run and verify site safety. The Admin account manages the platform only.'**
  String get dashAdminNoSafetyBody;

  /// App text.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{open hazard} other{open hazards}}'**
  String reportsOpenHazards(int count);

  /// Near-miss: an event that could have caused harm but did not.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{open near-miss} other{open near-misses}}'**
  String reportsOpenNearMisses(int count);

  /// App text.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{open incident} other{open incidents}}'**
  String reportsOpenIncidents(int count);

  /// App text.
  ///
  /// In en, this message translates to:
  /// **'to investigate'**
  String get reportsToInvestigate;

  /// App text.
  ///
  /// In en, this message translates to:
  /// **'Nothing due — you\'re up to date'**
  String get dueNothing;

  /// App text.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 incident reporting step OVERDUE} other{{count} incident reporting steps OVERDUE}}'**
  String dueIncidentStepsOverdue(int count);

  /// App text.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 incident needs a reporting level} other{{count} incidents need a reporting level}}'**
  String dueIncidentLevelNotSet(int count);

  /// App text.
  ///
  /// In en, this message translates to:
  /// **'Decide who must be told and by when.'**
  String get dueIncidentLevelNotSetDetail;

  /// App text.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 incident reporting step due within 24 hours} other{{count} incident reporting steps due within 24 hours}}'**
  String dueIncidentStepsDueSoon(int count);

  /// App text.
  ///
  /// In en, this message translates to:
  /// **'Man-hours for {month} not entered'**
  String dueManHoursNotEntered(String month);

  /// App text.
  ///
  /// In en, this message translates to:
  /// **'{month} man-hours not yet reported to the Safety Office'**
  String dueManHoursNotReported(String month);

  /// App text.
  ///
  /// In en, this message translates to:
  /// **'due {date}'**
  String dueOn(String date);

  /// App text.
  ///
  /// In en, this message translates to:
  /// **'OVERDUE - was due {date}'**
  String dueOverdueWasDue(String date);

  /// App text.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 inspection awaiting your sign-off} other{{count} inspections awaiting your sign-off}}'**
  String dueInspectionsToSignOff(int count);

  /// App text.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{You have 1 inspection still in progress} other{You have {count} inspections still in progress}}'**
  String dueInspectionsInProgress(int count);

  /// App text.
  ///
  /// In en, this message translates to:
  /// **'Daily inspection not done today'**
  String get dueDailyInspectionNotDone;

  /// App text.
  ///
  /// In en, this message translates to:
  /// **'Weekly employee safety meeting not recorded this week'**
  String get dueWeeklyMeetingNotHeld;

  /// App text.
  ///
  /// In en, this message translates to:
  /// **'Monthly supervisory meeting not recorded this month'**
  String get dueMonthlyMeetingNotHeld;

  /// App text.
  ///
  /// In en, this message translates to:
  /// **'Every Thursday, 08:00'**
  String get dueWeeklySchedule;

  /// App text.
  ///
  /// In en, this message translates to:
  /// **'One Thursday a month, 08:30'**
  String get dueMonthlySchedule;

  /// App text.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 risk assessment (AHA) waiting for your acceptance} other{{count} risk assessments (AHA) waiting for your acceptance}}'**
  String dueAhasToAccept(int count);

  /// App text.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 open inspection deficiency} other{{count} open inspection deficiencies}}'**
  String dueOpenDeficiencies(int count);

  /// App text.
  ///
  /// In en, this message translates to:
  /// **'Track them in the Deficiency Log.'**
  String get dueOpenDeficienciesDetail;

  /// App text.
  ///
  /// In en, this message translates to:
  /// **'Your Pre-Start Check could not be sent'**
  String get preStartNotSent;

  /// App text.
  ///
  /// In en, this message translates to:
  /// **'Do it again'**
  String get preStartDoAgain;

  /// App text.
  ///
  /// In en, this message translates to:
  /// **'Pre-Start Check done - saved on this phone. It will be sent automatically when the signal comes back.'**
  String get preStartSavedOffline;

  /// App text.
  ///
  /// In en, this message translates to:
  /// **'Do your Pre-Start Check'**
  String get preStartDoYourCheck;

  /// App text.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 quick question before you start work.} other{{count} quick questions before you start work.}}'**
  String preStartQuestions(int count);

  /// {site} is the site's own name, shown as written.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 quick question before you start work at {site}.} other{{count} quick questions before you start work at {site}.}}'**
  String preStartQuestionsAtSite(int count, String site);

  /// App text.
  ///
  /// In en, this message translates to:
  /// **'Start Check'**
  String get preStartStartCheck;

  /// App text.
  ///
  /// In en, this message translates to:
  /// **'Fixed'**
  String get preStartFixed;

  /// App text.
  ///
  /// In en, this message translates to:
  /// **'Not fixed'**
  String get preStartNotFixed;

  /// App text.
  ///
  /// In en, this message translates to:
  /// **'Could not load Pre-Start Checks.'**
  String get preStartCouldNotLoad;

  /// App text.
  ///
  /// In en, this message translates to:
  /// **'No workers are assigned to active activities at this site.'**
  String get preStartNoWorkers;

  /// App text.
  ///
  /// In en, this message translates to:
  /// **'{done} of {total} checked in'**
  String preStartCheckedIn(int done, int total);

  /// App text.
  ///
  /// In en, this message translates to:
  /// **'{count} Not done'**
  String preStartNotDoneCount(int count);

  /// App text.
  ///
  /// In en, this message translates to:
  /// **'Not done yet'**
  String get preStartNotDoneYet;

  /// Site signal word; kept as GO in Kiswahili pending native review.
  ///
  /// In en, this message translates to:
  /// **'GO'**
  String get preStartOutcomeGo;

  /// App text.
  ///
  /// In en, this message translates to:
  /// **'GO corrected'**
  String get preStartOutcomeGoCorrected;

  /// Site signal word; kept as STOP in Kiswahili pending native review.
  ///
  /// In en, this message translates to:
  /// **'STOP'**
  String get preStartOutcomeStop;

  /// App text.
  ///
  /// In en, this message translates to:
  /// **'You are not yet assigned to a site.'**
  String get meetingCardNoSite;

  /// App text.
  ///
  /// In en, this message translates to:
  /// **'No meeting recorded at your site today.'**
  String get meetingCardNoMeeting;

  /// App text.
  ///
  /// In en, this message translates to:
  /// **'You haven\'t been marked present yet.'**
  String get meetingCardNotMarked;

  /// App text.
  ///
  /// In en, this message translates to:
  /// **'You\'re marked present.'**
  String get meetingCardPresent;

  /// App text.
  ///
  /// In en, this message translates to:
  /// **'You were marked absent.'**
  String get meetingCardAbsent;

  /// App text.
  ///
  /// In en, this message translates to:
  /// **'Meeting completed'**
  String get meetingCardCompleted;

  /// App text.
  ///
  /// In en, this message translates to:
  /// **'Meeting in progress'**
  String get meetingCardInProgress;

  /// App text.
  ///
  /// In en, this message translates to:
  /// **'Notifications are blocked on this device. Allow them for this app in your browser or phone settings so safety alerts reach you.'**
  String get notifyBlocked;

  /// App text.
  ///
  /// In en, this message translates to:
  /// **'To get notifications on this iPhone, add the app to your Home Screen: tap Share, then Add to Home Screen, and open it from there.'**
  String get notifyIphone;

  /// App text.
  ///
  /// In en, this message translates to:
  /// **'Turn on notifications so incidents, actions assigned to you and sign-offs reach you even when the app is closed.'**
  String get notifyTurnOnPrompt;

  /// App text.
  ///
  /// In en, this message translates to:
  /// **'Turn on notifications'**
  String get notifyTurnOn;

  /// App text.
  ///
  /// In en, this message translates to:
  /// **'Get alerts on this computer'**
  String get notifyDesktopTitle;

  /// App text.
  ///
  /// In en, this message translates to:
  /// **'Pop-ups like new emails in Outlook, even when you are in another program — three quick settings.'**
  String get notifyDesktopBody;

  /// App text.
  ///
  /// In en, this message translates to:
  /// **'Show me how'**
  String get notifyShowMeHow;

  /// App text.
  ///
  /// In en, this message translates to:
  /// **'Got it'**
  String get notifyGotIt;

  /// App text.
  ///
  /// In en, this message translates to:
  /// **'Safe to start work.'**
  String get preStartOutcomeGoDescription;

  /// App text.
  ///
  /// In en, this message translates to:
  /// **'A problem was found and fixed.'**
  String get preStartOutcomeGoCorrectedDescription;

  /// App text.
  ///
  /// In en, this message translates to:
  /// **'Do not start until the problem is dealt with.'**
  String get preStartOutcomeStopDescription;

  /// App text.
  ///
  /// In en, this message translates to:
  /// **'Crew: {outcome}'**
  String preStartCrewOutcome(String outcome);

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get commonCancel;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'unknown'**
  String get commonUnknown;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Unknown site'**
  String get commonUnknownSite;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Photo attached'**
  String get commonPhotoAttached;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'a team member'**
  String get commonATeamMember;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Details'**
  String get commonDetails;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Site'**
  String get commonSite;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Location'**
  String get commonLocation;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Type'**
  String get commonType;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'You don\'t have permission to do this.'**
  String get errorPermissionDenied;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'No connection. Check your signal and try again.'**
  String get errorNetwork;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Please sign in again.'**
  String get errorSignIn;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'This app needs an update before it can do this.'**
  String get errorUpdateRequired;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'{minutes} min'**
  String timeMinutes(int minutes);

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'{hours} h'**
  String timeHours(int hours);

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'{days} days'**
  String timeDays(int days);

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'{amount} ago'**
  String timeAgo(String amount);

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'in {amount}'**
  String timeIn(String amount);

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Hazard'**
  String get hazardKindHazard;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Near-miss'**
  String get hazardKindNearMiss;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Something could happen'**
  String get hazardPromptHazard;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Something nearly happened'**
  String get hazardPromptNearMiss;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Working at Height'**
  String get hazardCategoryWorkingAtHeight;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Electrical'**
  String get hazardCategoryElectrical;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Equipment'**
  String get hazardCategoryEquipment;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'PPE'**
  String get hazardCategoryPpe;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Housekeeping'**
  String get hazardCategoryHousekeeping;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Environment'**
  String get hazardCategoryEnvironment;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Chemical'**
  String get hazardCategoryChemical;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Fire'**
  String get hazardCategoryFire;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Other'**
  String get hazardCategoryOther;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Reported'**
  String get hazardStatusReported;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Acknowledged'**
  String get hazardStatusAcknowledged;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Corrective Action Created'**
  String get hazardStatusCorrectiveActionCreated;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Closed'**
  String get hazardStatusClosed;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Someone was hurt'**
  String get incidentTypeInjury;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Something was damaged'**
  String get incidentTypePropertyDamage;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Spill or pollution'**
  String get incidentTypeEnvironmental;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Dangerous event'**
  String get incidentTypeDangerousOccurrence;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Something else'**
  String get incidentTypeOther;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Any injury, even first aid only'**
  String get incidentTypeHintInjury;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Equipment, vehicle, structure or materials damaged'**
  String get incidentTypeHintPropertyDamage;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Fuel, oil or chemical spill, dust, waste'**
  String get incidentTypeHintEnvironmental;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'e.g. scaffold collapse, crane failure, fire — even if nobody was hurt'**
  String get incidentTypeHintDangerousOccurrence;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Doesn\'t fit the above — describe it below'**
  String get incidentTypeHintOther;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Minor'**
  String get incidentSeverityMinor;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Moderate'**
  String get incidentSeverityModerate;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Serious'**
  String get incidentSeveritySerious;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'First aid only, or minor damage'**
  String get incidentSeverityGuidanceMinor;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Medical treatment, or work stopped'**
  String get incidentSeverityGuidanceModerate;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Lost time, hospital, or major damage'**
  String get incidentSeverityGuidanceSerious;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Reported'**
  String get incidentStatusReported;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Under Investigation'**
  String get incidentStatusUnderInvestigation;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Closed'**
  String get incidentStatusClosed;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Immediate notification'**
  String get reportingLevelImmediate;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Lost time or major damage'**
  String get reportingLevelLostTime;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Medical treatment, no lost time'**
  String get reportingLevelMedical;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Minor property damage'**
  String get reportingLevelMinorDamage;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'First aid only / no damage'**
  String get reportingLevelFirstAid;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Fatality, permanent disability, 3 or more people admitted to hospital, or damage of \$200,000 or more. Phone at once and seal off the site.'**
  String get reportingLevelDescImmediate;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Time off work beyond the day or shift it happened, or damage of \$2,000 – \$200,000. 24-hour notice; ENG Form 3394 within 5 days.'**
  String get reportingLevelDescLostTime;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Medical treatment but no time off work. 24-hour notice and an email record within 24 hours.'**
  String get reportingLevelDescMedical;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Property damage under \$2,000. Email record within 24 hours.'**
  String get reportingLevelDescMinorDamage;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'First aid only, or nobody hurt and nothing damaged. Tell the COR.'**
  String get reportingLevelDescFirstAid;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Tell the client\'s representative (COR)'**
  String get reportingStepNotifyCor;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Immediate phone notification to the Safety Office (via the COR)'**
  String get reportingStepImmediatePhone;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Seal off the site and wait for the board of investigation'**
  String get reportingStepSealSite;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'24-hour notification (phone and/or email)'**
  String get reportingStepNotify24h;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Documented by email to the Safety Office'**
  String get reportingStepEmail24h;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'ENG Form 3394 accident investigation report submitted'**
  String get reportingStepForm3394;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Open'**
  String get caStatusOpen;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'In Progress'**
  String get caStatusInProgress;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Submitted for Review'**
  String get caStatusSubmittedForReview;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Completed'**
  String get caStatusCompleted;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Overdue'**
  String get caStatusOverdue;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Photo of the finished work'**
  String get caEvidencePhoto;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Written confirmation'**
  String get caEvidenceConfirmation;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'At least one photo must be attached'**
  String get caEvidencePhotoHint;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'e.g. \"Guard rail fitted and inspected\"'**
  String get caEvidenceConfirmationHint;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Closed'**
  String get progressClosed;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Awaiting review'**
  String get progressAwaitingReview;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Waiting for investigation'**
  String get progressWaitingInvestigation;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Under investigation'**
  String get progressUnderInvestigation;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Ready to close'**
  String get progressReadyToClose;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Actions in progress ({done}/{total} done)'**
  String progressActionsInProgress(int done, int total);

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Being fixed'**
  String get progressBeingFixed;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Reported'**
  String get progressReported;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Acknowledged'**
  String get progressAcknowledged;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'What are you reporting? Pick the one that fits best.'**
  String get issueSubtitle;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Something COULD happen'**
  String get issueCouldTitle;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'e.g. missing guard rail, exposed wire, oil on the floor, someone without a hard hat'**
  String get issueCouldExamples;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Something NEARLY happened'**
  String get issueNearlyTitle;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Nobody hurt, nothing damaged — e.g. a tool fell and just missed someone'**
  String get issueNearlyExamples;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Something ACTUALLY happened'**
  String get issueActuallyTitle;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Someone hurt, or something damaged, spilled or on fire'**
  String get issueActuallyExamples;

  /// Report a Safety Issue: stop work choice
  ///
  /// In en, this message translates to:
  /// **'Work must STOP now'**
  String get issueStopTitle;

  /// Report a Safety Issue: stop work choice
  ///
  /// In en, this message translates to:
  /// **'Anyone can stop unsafe work. Stop it first, then record it here.'**
  String get issueStopExamples;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Not sure? Pick the closest one — a supervisor reviews every report. If someone is hurt, get help first.'**
  String get issueNotSure;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Something wrong, nearly happened, or happened'**
  String get issueButtonSubtitle;

  /// The Emergency button and its screens.
  ///
  /// In en, this message translates to:
  /// **'EMERGENCY'**
  String get sosTitle;

  /// The Emergency button and its screens.
  ///
  /// In en, this message translates to:
  /// **'Fire, falling roof, burst water, storm: alert everyone now'**
  String get sosButtonSubtitle;

  /// The Emergency button and its screens.
  ///
  /// In en, this message translates to:
  /// **'Everyone on the site is alerted at once. Get to safety first.'**
  String get sosHeaderSubtitle;

  /// The Emergency button and its screens.
  ///
  /// In en, this message translates to:
  /// **'What is happening?'**
  String get sosWhat;

  /// The Emergency button and its screens.
  ///
  /// In en, this message translates to:
  /// **'Fire'**
  String get sosFire;

  /// The Emergency button and its screens.
  ///
  /// In en, this message translates to:
  /// **'Falling roof or structure'**
  String get sosCollapse;

  /// The Emergency button and its screens.
  ///
  /// In en, this message translates to:
  /// **'Burst water or flood'**
  String get sosWater;

  /// The Emergency button and its screens.
  ///
  /// In en, this message translates to:
  /// **'Storm or hail'**
  String get sosStorm;

  /// The Emergency button and its screens.
  ///
  /// In en, this message translates to:
  /// **'Electrical danger'**
  String get sosElectrical;

  /// The Emergency button and its screens.
  ///
  /// In en, this message translates to:
  /// **'Another danger'**
  String get sosOther;

  /// The Emergency button and its screens.
  ///
  /// In en, this message translates to:
  /// **'Where, and is anyone trapped or hurt? (you can skip this)'**
  String get sosDetails;

  /// The Emergency button and its screens.
  ///
  /// In en, this message translates to:
  /// **'e.g. Second floor, near the stairs'**
  String get sosDetailsHint;

  /// The Emergency button and its screens.
  ///
  /// In en, this message translates to:
  /// **'ALERT EVERYONE NOW'**
  String get sosSend;

  /// The Emergency button and its screens.
  ///
  /// In en, this message translates to:
  /// **'Choose what is happening and the site.'**
  String get sosChoose;

  /// The Emergency button and its screens.
  ///
  /// In en, this message translates to:
  /// **'Everyone on the site is being alerted'**
  String get sosSent;

  /// The Emergency button and its screens.
  ///
  /// In en, this message translates to:
  /// **'Also warn people by voice or siren: some may have no phone. Work is stopped until a Safety Officer says it is safe.'**
  String get sosSentBody;

  /// The Emergency button and its screens.
  ///
  /// In en, this message translates to:
  /// **'NO SIGNAL: nobody has been alerted yet. Shout or sound the siren now, and call for help. This is saved and will be sent by itself when there is signal.'**
  String get sosOffline;

  /// The Emergency button and its screens.
  ///
  /// In en, this message translates to:
  /// **'The alert was NOT sent. Shout or sound the siren now, then try again.'**
  String get sosNotSent;

  /// The Emergency button and its screens.
  ///
  /// In en, this message translates to:
  /// **'Also raised by {name}'**
  String sosAlsoRaised(String name);

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Could not load your sites. Please try again.'**
  String get siteLoadFailed;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'There are no sites to report at yet.'**
  String get siteNoneToReport;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Report a Hazard'**
  String get hzReportTitle;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Hazard reporting is available once you are assigned to a site.'**
  String get hzNoSite;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'No signal - your report is saved on this phone and will be sent automatically when the signal comes back. If it is dangerous right now, tell your Foreman in person.'**
  String get hzSavedOffline;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Could not capture a photo. You can still submit without one.'**
  String get hzPhotoFailed;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Please fill in the required fields.'**
  String get hzFillRequired;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Choose a site to load its published plan hazards.'**
  String get hzChooseSiteForPlan;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Could not load this site’s plan hazards.'**
  String get hzPlanLoadFailed;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'{message} You can still report without linking a plan hazard.'**
  String hzPlanErrorContinue(String message);

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Refresh published plan hazards'**
  String get hzRefreshPlan;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'This site has no published Safety Plan baseline yet.'**
  String get hzNoBaseline;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'No verified hazards are available in this site’s published plan.'**
  String get hzNoVerifiedHazards;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Related Safety Plan hazard (optional)'**
  String get hzRelatedPlanHazard;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'(site-wide)'**
  String get hzSiteWide;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'This links the report to this project’s verified requirement. Describe what you observed below; the plan item itself is not changed.'**
  String get hzPlanLinkHint;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Tell us what you saw. A photo helps but is not required.'**
  String get hzSubtitleHazard;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Tell us what nearly happened. A photo helps but is not required.'**
  String get hzSubtitleNearMiss;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Safety Plan requirements'**
  String get hzSectionPlan;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'What happened?'**
  String get hzSectionWhatHappened;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Category'**
  String get hzSectionCategory;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Description'**
  String get hzSectionDescription;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'What is the hazard?'**
  String get hzHintHazard;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'What nearly happened?'**
  String get hzHintNearMiss;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'A description is required.'**
  String get hzDescriptionRequired;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Location (optional)'**
  String get hzSectionLocation;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'e.g. East wing, 3rd floor'**
  String get hzLocationHint;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Photo (optional)'**
  String get hzSectionPhoto;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Submit Report'**
  String get hzSubmit;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Something actually happened — someone hurt or something damaged'**
  String get hzIncidentLink;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Remove photo'**
  String get hzRemovePhoto;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Add Photo'**
  String get hzAddPhoto;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'{kind} Reported'**
  String hzReportedTitle(String kind);

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Thank you. Your report has been submitted and will be reviewed.'**
  String get hzThanks;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Report Another'**
  String get hzReportAnother;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'My Hazard Reports'**
  String get hzMyTitle;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Hazards you have reported and their current status.'**
  String get hzMySubtitle;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'{count} open'**
  String hzOpenCount(int count);

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'{count} closed'**
  String hzClosedCount(int count);

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Could not load your hazard reports. Please try again.'**
  String get hzMyLoadFailed;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'You haven\'t reported any hazards yet.'**
  String get hzMyEmpty;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'A supervisor checked your report — no further work was needed. Thank you for reporting.'**
  String get hzOutcomeClosedText;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Seen by a supervisor'**
  String get hzOutcomeSeenTitle;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'They are deciding what needs to be done.'**
  String get hzOutcomeSeenText;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Waiting for a supervisor to look at it.'**
  String get hzOutcomeReportedText;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'A corrective action has been raised.'**
  String get hzOutcomeRaised;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Fixed: {title}'**
  String hzOutcomeFixedTitle(String title);

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Thank you for reporting — this hazard is now closed.'**
  String get hzOutcomeFixedThanks;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Being fixed: {title}'**
  String hzOutcomeBeingFixedTitle(String title);

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'The work is done and being checked by a supervisor.'**
  String get hzOutcomeChecking;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Assigned to {name} · due {date}'**
  String hzOutcomeAssigned(String name, String date);

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'All'**
  String get hzFilterAll;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Corrective Action'**
  String get hzFilterCorrectiveAction;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Close Hazard?'**
  String get hzCloseConfirmTitle;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'This closes the hazard directly, with no corrective action. This cannot be undone.'**
  String get hzCloseConfirmBody;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Close Hazard'**
  String get hzClose;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'From a reported hazard'**
  String get hzFromReported;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Hazard Management is available to Organization Administrators, Safety Managers and Foremen.'**
  String get hzMgmtUnavailable;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Hazard Management'**
  String get hzMgmtTitle;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'{count} hazards across every site'**
  String hzMgmtSubtitle(int count);

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'{count} {status}'**
  String hzStatusChip(int count, String status);

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'{count} near-misses'**
  String hzNearMissChip(int count);

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Could not load hazards. Please try again.'**
  String get hzLoadFailed;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'No hazards have been reported yet.'**
  String get hzNoneYet;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'No hazards match this filter.'**
  String get hzNoMatch;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Site: {site}'**
  String hzSiteLine(String site);

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Reported: {date}'**
  String hzReportedOn(String date);

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Found in: {name}'**
  String hzFoundIn(String name);

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Safety Plan v{version}: {details}'**
  String hzPlanContext(String version, String details);

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Acknowledge'**
  String get hzAcknowledge;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Create Corrective Action'**
  String get hzCreateCa;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Hazard Details'**
  String get hzDetailsTitle;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Could not load the hazard photo.'**
  String get hzPhotoLoadFailed;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Safety Plan'**
  String get hzSafetyPlan;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Version {version} · {details}'**
  String hzPlanVersion(String version, String details);

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Reported by'**
  String get hzReportedBy;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Reported at'**
  String get hzReportedAt;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Acknowledged by'**
  String get hzAcknowledgedBy;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Acknowledged at'**
  String get hzAcknowledgedAt;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Closed by'**
  String get hzClosedBy;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Closed at'**
  String get hzClosedAt;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Corrective Action'**
  String get hzLinkedCa;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Loading the linked corrective action…'**
  String get hzLoadingCa;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Status: {status} · Assigned: {name}'**
  String hzCaStatusLine(String status, String name);

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Tap to submit your evidence ›'**
  String get hzTapSubmitEvidence;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Tap to view ›'**
  String get hzTapView;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Tap to view or review ›'**
  String get hzTapViewReview;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Report an Incident'**
  String get incReportTitle;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Incident reporting is available once you are assigned to a site.'**
  String get incNoSite;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'No signal - your report is saved on this phone and will be sent automatically when the signal comes back. No one has been told yet: if someone is hurt, PHONE your Site Manager now.'**
  String get incSavedOffline;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Something actually happened. Make the area safe and get help first — then tell us here.'**
  String get incSubtitle;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'When'**
  String get incSectionWhen;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Change'**
  String get incChange;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'What happened?'**
  String get incDescriptionHint;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Who was hurt? (optional)'**
  String get incWhoHurt;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Name'**
  String get incNameHint;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'What was done straight away? (optional)'**
  String get incDoneStraightAway;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'e.g. First aid given, area cordoned off'**
  String get incDoneStraightAwayHint;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Submit Incident'**
  String get incSubmit;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Nobody hurt, nothing damaged?'**
  String get incNearMissTitle;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'That\'s a near-miss (e.g. a tool fell and narrowly missed someone) — report it here.'**
  String get incNearMissBody;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Incident Reported'**
  String get incReportedTitle;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Thank you. Your supervisor will review it and start an investigation.'**
  String get incThanks;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Done'**
  String get commonDone;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'In an emergency — {site}'**
  String emergencyTitle(String site);

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Add'**
  String get emergencyAdd;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Edit'**
  String get emergencyEdit;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'No emergency contacts yet. Add the nearest clinic, ambulance and emergency numbers, the assembly point and the first-aiders.'**
  String get emergencyNoneManager;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'No emergency contacts set for this site yet — ask your Site Manager.'**
  String get emergencyNoneWorker;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Assembly point: {place}'**
  String emergencyAssemblyPoint(String place);

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'First-aid kit: {place}'**
  String emergencyFirstAidKit(String place);

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'First-aiders: {names}'**
  String emergencyFirstAiders(String names);

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Open'**
  String get incFilterOpen;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Investigating'**
  String get incFilterInvestigating;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Incidents'**
  String get incTitleAll;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'My Incident Reports'**
  String get incTitleMine;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Everything that actually happened on site, and its investigation.'**
  String get incSubtitleAll;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Incidents you have reported and their status.'**
  String get incSubtitleMine;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Could not load incidents. Please try again.'**
  String get incLoadFailed;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'No incidents have been reported.'**
  String get incNoneYet;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'No incidents match this filter.'**
  String get incNoMatch;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Reporting not set'**
  String get incReportingNotSet;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Report overdue'**
  String get incReportOverdue;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Happened: {date}'**
  String incHappenedOn(String date);

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 corrective action} other{{count} corrective actions}}'**
  String incActionCount(int count);

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Incident Details'**
  String get incDetailsTitle;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Could not load this incident.'**
  String get incLoadOneFailed;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Could not load the incident photo.'**
  String get incPhotoLoadFailed;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Incident'**
  String get incEyebrow;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'You'**
  String get incYou;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Submitted for review.'**
  String get incSubmittedForReview;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'How serious was it?'**
  String get incHowSerious;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'From an incident investigation'**
  String get incFromInvestigation;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Happened'**
  String get incHappened;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Reported'**
  String get incReported;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Person hurt'**
  String get incPersonHurt;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Done straight away'**
  String get incDoneStraightAwayLabel;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Root cause'**
  String get incRootCause;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Closing notes'**
  String get incClosingNotes;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Closed'**
  String get incClosed;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Corrective Actions'**
  String get incCorrectiveActions;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Assigned to you'**
  String get incAssignedToYou;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Complete & Submit'**
  String get incCompleteSubmit;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Review submission'**
  String get incReviewSubmission;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Assigned: {name}'**
  String incAssignedLine(String name);

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Due: {date}'**
  String incDueLine(String date);

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Start Investigation'**
  String get incStartInvestigation;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Add Corrective Action'**
  String get incAddCa;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Close Incident'**
  String get incClose;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 corrective action must be completed before this incident can be closed.} other{{count} corrective actions must be completed before this incident can be closed.}}'**
  String incActionsBeforeClose(int count);

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Every reporting deadline must be done before this incident can be closed.'**
  String get incReportingBeforeClose;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Why did it happen?'**
  String get incRootCauseHint;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Closing notes (optional)'**
  String get incClosingNotesOptional;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Closing cannot be undone.'**
  String get incCloseCannotUndo;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Mark as done?'**
  String get incMarkDoneTitle;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Note (optional)'**
  String get incNoteOptional;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'e.g. who was told, reference number'**
  String get incNoteHint;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Mark done'**
  String get incMarkDone;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Undo'**
  String get incUndo;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Reporting deadlines'**
  String get incReportingDeadlines;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Reporting level not set'**
  String get incLevelNotSet;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Choose how serious it is to see who must be told and by when. The COR must be told as soon as it happens.'**
  String get incLevelNotSetEditable;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'A Site Manager sets this. The COR must be told as soon as it happens.'**
  String get incLevelNotSetReadOnly;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Set reporting level'**
  String get incSetLevel;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Change level'**
  String get incChangeLevel;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Done {time}'**
  String incStepDone(String time);

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'by {name}'**
  String incStepDoneBy(String name);

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Due immediately — not done yet'**
  String get incStepDueNow;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'OVERDUE — was due {time} ({relative})'**
  String incStepOverdue(String time, String relative);

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Due {time} ({relative})'**
  String incStepDue(String time, String relative);

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'How serious is it for reporting?'**
  String get incHowSeriousReporting;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Unknown person'**
  String get personUnknown;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Search by name'**
  String get personSearchHint;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'No one matches that name.'**
  String get personNoMatch;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Evidence required to complete'**
  String get caEvidenceRequiredTitle;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'The assignee must attach it before submitting'**
  String get caEvidenceRequiredOn;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Tick to ask for photos or a written confirmation'**
  String get caEvidenceRequiredOff;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'What evidence?'**
  String get caWhatEvidence;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Exactly what? (optional)'**
  String get caExactlyWhat;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'e.g. Photo of the new guard rail'**
  String get caExactlyWhatHint;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Create'**
  String get caCreate;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Corrective Action'**
  String get caFormTitle;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'New Corrective Action'**
  String get caNew;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'No due date yet'**
  String get caNoDueDate;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Due {date}'**
  String caDueChip(String date);

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'What needs doing'**
  String get caWhatNeedsDoing;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Title'**
  String get caTitleLabel;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Description'**
  String get caDescriptionLabel;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Who and when'**
  String get caWhoAndWhen;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'No eligible worker is assigned to this site yet.'**
  String get caNoEligible;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Choose a due date'**
  String get caChooseDueDate;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Corrective action updated.'**
  String get caUpdated;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Corrective Actions are available to Organization Administrators, Safety Managers and Site Managers.'**
  String get caUnavailable;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'{count} across every site'**
  String caAcrossSites(int count);

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Show'**
  String get caShow;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'No corrective actions recorded yet.'**
  String get caNoneYet;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'All corrective actions'**
  String get caAllActions;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Sent back: {feedback}'**
  String caSentBackLine(String feedback);

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Submitted — another reviewer must approve your own work.'**
  String get caSubmittedOwn;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Origin: incident investigation'**
  String get caOriginIncident;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Origin: reported hazard'**
  String get caOriginHazard;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Origin: daily safety meeting'**
  String get caOriginMeeting;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Move to:'**
  String get caMoveTo;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'My Corrective Actions'**
  String get caMyTitle;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Jobs you have been asked to do to fix safety issues.'**
  String get caMySubtitle;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'{count} to do'**
  String caToDoCount(int count);

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'{count} in review'**
  String caInReviewCount(int count);

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'{count} done'**
  String caDoneCount(int count);

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Could not load your corrective actions.'**
  String get caMyLoadFailed;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Nothing assigned to you'**
  String get caNothingAssigned;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'To do'**
  String get caSectionToDo;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Waiting for review'**
  String get caSectionWaiting;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Done'**
  String get caSectionDone;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Sent back'**
  String get caSentBack;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Late'**
  String get caLate;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'From an incident investigation'**
  String get caFromIncident;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'From a reported hazard'**
  String get caFromHazard;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'From a daily safety meeting'**
  String get caFromMeeting;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Completed {date}'**
  String caCompletedOn(String date);

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Asked by {name}'**
  String caAskedBy(String name);

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'a supervisor'**
  String get caASupervisor;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Evidence: {kinds}'**
  String caEvidenceLine(String kinds);

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Reviewer: {feedback}'**
  String caReviewerLine(String feedback);

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Submitted — waiting for a supervisor to check it.'**
  String get caWaitingSupervisor;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Marked overdue — ask your supervisor to reopen it.'**
  String get caMarkedOverdue;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Could not get that photo. Try again.'**
  String get caPhotoFailed;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Please add the evidence this action asks for.'**
  String get caAddEvidence;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Submit Action'**
  String get caSubmitTitle;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Complete & submit'**
  String get caCompleteSubmitEyebrow;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Sent back by the reviewer'**
  String get caSentBackByReviewer;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Evidence required'**
  String get caEvidenceRequired;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'What did you do? (required)'**
  String get caWhatDidYouDoRequired;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'What did you do? (optional)'**
  String get caWhatDidYouDoOptional;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'e.g. Fitted a new guard rail on level 3 and checked it with the foreman.'**
  String get caWhatDidYouDoHint;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Photos (at least one required)'**
  String get caPhotosRequired;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Photos (optional)'**
  String get caPhotosOptional;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Take photo'**
  String get caTakePhoto;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'From gallery'**
  String get caFromGallery;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Submit for Review'**
  String get caSubmitForReview;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Add at least one photo to submit.'**
  String get caNeedPhoto;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Write what you did to submit.'**
  String get caNeedNote;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Review Action'**
  String get caReviewTitle;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Could not load the photo.'**
  String get caPhotoLoadFailed;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Review submission'**
  String get caReviewSubmissionEyebrow;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Corrective action'**
  String get caEyebrow;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Assigned to'**
  String get caAssignedTo;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Assigned by'**
  String get caAssignedBy;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'A supervisor'**
  String get caASupervisorCap;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Due'**
  String get caDue;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'None'**
  String get caNone;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Instructions'**
  String get caInstructions;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Verified by'**
  String get caVerifiedBy;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Submitted evidence'**
  String get caSubmittedEvidence;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'This is assigned to you. Do the work, then submit your evidence here.'**
  String get caAssignedDoWork;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Nothing has been submitted yet.'**
  String get caNothingSubmitted;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Submitted'**
  String get caSubmitted;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'What was done'**
  String get caWhatWasDone;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'(no note)'**
  String get caNoNote;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'No photos attached.'**
  String get caNoPhotos;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Resubmit evidence'**
  String get caResubmit;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Submitted. Another reviewer must approve your own work.'**
  String get caSubmittedOwnReview;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Awaiting review by a Site Manager. You are viewing this record read-only.'**
  String get caAwaitingReadOnly;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Approve & complete'**
  String get caApprove;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'Send back'**
  String get caSendBack;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'What needs fixing? (shown to the assignee)'**
  String get caWhatNeedsFixing;

  /// Phase 3c: hazards, incidents and corrective actions.
  ///
  /// In en, this message translates to:
  /// **'e.g. Photo is blurry — please retake'**
  String get caWhatNeedsFixingHint;

  /// Phase 3c: inspections and the Deficiency Log.
  ///
  /// In en, this message translates to:
  /// **'Print / PDF'**
  String get commonPrintPdf;

  /// Phase 3c: inspections and the Deficiency Log.
  ///
  /// In en, this message translates to:
  /// **'OK'**
  String get commonOk;

  /// Phase 3c: inspections and the Deficiency Log.
  ///
  /// In en, this message translates to:
  /// **'You do not have access to this information. If you should, ask your Site Manager to check your role and site.'**
  String get loadErrorPermission;

  /// Phase 3c: inspections and the Deficiency Log.
  ///
  /// In en, this message translates to:
  /// **'Please sign in again.'**
  String get loadErrorSignIn;

  /// Phase 3c: inspections and the Deficiency Log.
  ///
  /// In en, this message translates to:
  /// **'No connection to JVA Safety. Check your signal and try again.'**
  String get loadErrorNoConnection;

  /// Phase 3c: inspections and the Deficiency Log.
  ///
  /// In en, this message translates to:
  /// **'This record no longer exists.'**
  String get loadErrorNotFound;

  /// Phase 3c: inspections and the Deficiency Log.
  ///
  /// In en, this message translates to:
  /// **'This information cannot be loaded yet. Please try again shortly.'**
  String get loadErrorNotYet;

  /// Phase 3c: inspections and the Deficiency Log.
  ///
  /// In en, this message translates to:
  /// **'JVA Safety is busy. Please try again.'**
  String get loadErrorBusy;

  /// Phase 3c: inspections and the Deficiency Log.
  ///
  /// In en, this message translates to:
  /// **'Could not load this. Please try again.'**
  String get loadErrorGeneric;

  /// Phase 3c: inspections and the Deficiency Log.
  ///
  /// In en, this message translates to:
  /// **'Daily inspection'**
  String get inspectionKindDaily;

  /// Phase 3c: inspections and the Deficiency Log.
  ///
  /// In en, this message translates to:
  /// **'Weekly walk-down'**
  String get inspectionKindWeekly;

  /// Phase 3c: inspections and the Deficiency Log.
  ///
  /// In en, this message translates to:
  /// **'Environmental check'**
  String get inspectionKindEnvironmental;

  /// Phase 3c: inspections and the Deficiency Log.
  ///
  /// In en, this message translates to:
  /// **'Welfare check'**
  String get inspectionKindWelfare;

  /// Phase 3c: inspections and the Deficiency Log.
  ///
  /// In en, this message translates to:
  /// **'Safety Plan controls'**
  String get inspectionKindPlanControls;

  /// Phase 3c: inspections and the Deficiency Log.
  ///
  /// In en, this message translates to:
  /// **'Other inspection'**
  String get inspectionKindOther;

  /// Phase 3c: inspections and the Deficiency Log.
  ///
  /// In en, this message translates to:
  /// **'OK'**
  String get inspectionResultOk;

  /// Phase 3c: inspections and the Deficiency Log.
  ///
  /// In en, this message translates to:
  /// **'Not OK'**
  String get inspectionResultNotOk;

  /// Phase 3c: inspections and the Deficiency Log.
  ///
  /// In en, this message translates to:
  /// **'N/A'**
  String get inspectionResultNa;

  /// Phase 3c: inspections and the Deficiency Log.
  ///
  /// In en, this message translates to:
  /// **'In progress'**
  String get inspectionStatusInProgress;

  /// Phase 3c: inspections and the Deficiency Log.
  ///
  /// In en, this message translates to:
  /// **'Awaiting sign-off'**
  String get inspectionStatusSubmitted;

  /// Phase 3c: inspections and the Deficiency Log.
  ///
  /// In en, this message translates to:
  /// **'Signed off'**
  String get inspectionStatusSignedOff;

  /// Phase 3c: inspections and the Deficiency Log.
  ///
  /// In en, this message translates to:
  /// **'Inspection submitted for sign-off.'**
  String get inspSubmittedSnack;

  /// Phase 3c: inspections and the Deficiency Log.
  ///
  /// In en, this message translates to:
  /// **'Inspections are carried out by Foremen, Site Managers and Safety Officers.'**
  String get inspUnavailable;

  /// Phase 3c: inspections and the Deficiency Log.
  ///
  /// In en, this message translates to:
  /// **'Daily site inspections and weekly HSE walk-downs, with deficiencies tracked until fixed.'**
  String get inspSubtitle;

  /// Phase 3c: inspections and the Deficiency Log.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, other{{count} in progress}}'**
  String inspInProgressCount(int count);

  /// Phase 3c: inspections and the Deficiency Log.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, other{{count} awaiting sign-off}}'**
  String inspAwaitingCount(int count);

  /// Phase 3c: inspections and the Deficiency Log.
  ///
  /// In en, this message translates to:
  /// **'Deficiency Log'**
  String get inspDeficiencyLog;

  /// Phase 3c: inspections and the Deficiency Log.
  ///
  /// In en, this message translates to:
  /// **'Inspections are written by the inspector: type the title, sections and subsections for what you actually inspected — there is no fixed checklist to tick.'**
  String get inspPlanNote;

  /// Phase 3c: inspections and the Deficiency Log.
  ///
  /// In en, this message translates to:
  /// **'Your inspections in progress'**
  String get inspYourInProgress;

  /// Phase 3c: inspections and the Deficiency Log.
  ///
  /// In en, this message translates to:
  /// **'Continue'**
  String get inspContinue;

  /// Phase 3c: inspections and the Deficiency Log.
  ///
  /// In en, this message translates to:
  /// **'Review & sign off'**
  String get inspReviewSignOff;

  /// Phase 3c: inspections and the Deficiency Log.
  ///
  /// In en, this message translates to:
  /// **'Recent inspections'**
  String get inspRecent;

  /// Phase 3c: inspections and the Deficiency Log.
  ///
  /// In en, this message translates to:
  /// **'No inspections submitted yet.'**
  String get inspNoneYet;

  /// Phase 3c: inspections and the Deficiency Log.
  ///
  /// In en, this message translates to:
  /// **'Start inspection'**
  String get inspStartInspection;

  /// Phase 3c: inspections and the Deficiency Log.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 deficiency} other{{count} deficiencies}}'**
  String inspDeficiencyCount(int count);

  /// Phase 3c: inspections and the Deficiency Log.
  ///
  /// In en, this message translates to:
  /// **'Inspector'**
  String get inspInspector;

  /// Phase 3c: inspections and the Deficiency Log.
  ///
  /// In en, this message translates to:
  /// **'{done} / {total} answered'**
  String inspAnswered(int done, int total);

  /// Phase 3c: inspections and the Deficiency Log.
  ///
  /// In en, this message translates to:
  /// **'{ok} OK · {notOk} Not OK · {na} N/A'**
  String inspScore(int ok, int notOk, int na);

  /// Phase 3c: inspections and the Deficiency Log.
  ///
  /// In en, this message translates to:
  /// **'Signed off by {name}'**
  String inspSignedOffBy(String name);

  /// Phase 3c: inspections and the Deficiency Log.
  ///
  /// In en, this message translates to:
  /// **'Start Inspection'**
  String get inspStartPageTitle;

  /// Phase 3c: inspections and the Deficiency Log.
  ///
  /// In en, this message translates to:
  /// **'Start an inspection'**
  String get inspStartHeader;

  /// Phase 3c: inspections and the Deficiency Log.
  ///
  /// In en, this message translates to:
  /// **'Choose the site, then type the inspection\'s title, sections and subsections.'**
  String get inspStartSubtitle;

  /// Phase 3c: inspections and the Deficiency Log.
  ///
  /// In en, this message translates to:
  /// **'Start'**
  String get inspStart;

  /// Phase 3c: inspections and the Deficiency Log.
  ///
  /// In en, this message translates to:
  /// **'Inspection Details'**
  String get inspDetailsTitle;

  /// Phase 3c: inspections and the Deficiency Log.
  ///
  /// In en, this message translates to:
  /// **'{count} OK'**
  String inspOkCount(int count);

  /// Phase 3c: inspections and the Deficiency Log.
  ///
  /// In en, this message translates to:
  /// **'{count} Not OK'**
  String inspNotOkCount(int count);

  /// Phase 3c: inspections and the Deficiency Log.
  ///
  /// In en, this message translates to:
  /// **'{count} N/A'**
  String inspNaCount(int count);

  /// Phase 3c: inspections and the Deficiency Log.
  ///
  /// In en, this message translates to:
  /// **'Sign off'**
  String get inspSignOff;

  /// Phase 3c: inspections and the Deficiency Log.
  ///
  /// In en, this message translates to:
  /// **'Deficiencies'**
  String get inspDeficiencies;

  /// Phase 3c: inspections and the Deficiency Log.
  ///
  /// In en, this message translates to:
  /// **'None — everything checked was OK.'**
  String get inspNoDeficiencies;

  /// Phase 3c: inspections and the Deficiency Log.
  ///
  /// In en, this message translates to:
  /// **'Tracked in Hazards until fixed (assign a corrective action there).'**
  String get inspTrackedInHazards;

  /// Phase 3c: inspections and the Deficiency Log.
  ///
  /// In en, this message translates to:
  /// **'Open Hazards'**
  String get inspOpenHazards;

  /// Phase 3c: inspections and the Deficiency Log.
  ///
  /// In en, this message translates to:
  /// **'Full checklist'**
  String get inspFullChecklist;

  /// Phase 3c: inspections and the Deficiency Log.
  ///
  /// In en, this message translates to:
  /// **'Sign off inspection'**
  String get inspSignOffTitle;

  /// Phase 3c: inspections and the Deficiency Log.
  ///
  /// In en, this message translates to:
  /// **'Comment (optional)'**
  String get inspCommentOptional;

  /// Phase 3c: inspections and the Deficiency Log.
  ///
  /// In en, this message translates to:
  /// **'e.g. Reviewed — deficiencies assigned'**
  String get inspCommentHint;

  /// Phase 3c: inspections and the Deficiency Log.
  ///
  /// In en, this message translates to:
  /// **'Inspection'**
  String get inspRunTitle;

  /// Phase 3c: inspections and the Deficiency Log.
  ///
  /// In en, this message translates to:
  /// **'Submit inspection?'**
  String get inspSubmitTitle;

  /// Phase 3c: inspections and the Deficiency Log.
  ///
  /// In en, this message translates to:
  /// **'Everything was OK. The inspection goes to the Safety Manager for sign-off.'**
  String get inspSubmitAllOk;

  /// Phase 3c: inspections and the Deficiency Log.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 deficiency will be recorded and tracked until fixed. The inspection goes to the Safety Manager for sign-off.} other{{count} deficiencies will be recorded and tracked until fixed. The inspection goes to the Safety Manager for sign-off.}}'**
  String inspSubmitWithDeficiencies(int count);

  /// Phase 3c: inspections and the Deficiency Log.
  ///
  /// In en, this message translates to:
  /// **'Keep checking'**
  String get inspKeepChecking;

  /// Phase 3c: inspections and the Deficiency Log.
  ///
  /// In en, this message translates to:
  /// **'Submit'**
  String get inspSubmit;

  /// Phase 3c: inspections and the Deficiency Log.
  ///
  /// In en, this message translates to:
  /// **'No signal - this inspection is saved on this phone and will be submitted automatically when the signal comes back.'**
  String get inspSavedOfflineSubmit;

  /// Phase 3c: inspections and the Deficiency Log.
  ///
  /// In en, this message translates to:
  /// **'Could not load this inspection.'**
  String get inspLoadFailed;

  /// Phase 3c: inspections and the Deficiency Log.
  ///
  /// In en, this message translates to:
  /// **'This inspection has been submitted.'**
  String get inspAlreadySubmitted;

  /// Phase 3c: inspections and the Deficiency Log.
  ///
  /// In en, this message translates to:
  /// **'{site} · tap ✅ OK, ❌ Not OK or N/A for each item.'**
  String inspRunSubtitle(String site);

  /// Phase 3c: inspections and the Deficiency Log.
  ///
  /// In en, this message translates to:
  /// **'No signal - your answers are saved on this phone and will be sent when the signal comes back. Keep going. Photos need signal.'**
  String get inspSavedOfflineAnswers;

  /// Phase 3c: inspections and the Deficiency Log.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, other{{count} Not OK need a note}}'**
  String inspNotesNeeded(int count);

  /// Phase 3c: inspections and the Deficiency Log.
  ///
  /// In en, this message translates to:
  /// **'Saving…'**
  String get inspSaving;

  /// Phase 3c: inspections and the Deficiency Log.
  ///
  /// In en, this message translates to:
  /// **'Saved'**
  String get inspSaved;

  /// Phase 3c: inspections and the Deficiency Log.
  ///
  /// In en, this message translates to:
  /// **'What is wrong? (required)'**
  String get inspWhatIsWrong;

  /// Phase 3c: inspections and the Deficiency Log.
  ///
  /// In en, this message translates to:
  /// **'e.g. Two workers not tied off on block 3'**
  String get inspWhatIsWrongHint;

  /// Phase 3c: inspections and the Deficiency Log.
  ///
  /// In en, this message translates to:
  /// **'Needed to submit'**
  String get inspNeededToSubmit;

  /// Phase 3c: inspections and the Deficiency Log.
  ///
  /// In en, this message translates to:
  /// **'Add photo'**
  String get inspAddPhoto;

  /// Phase 3c: inspections and the Deficiency Log.
  ///
  /// In en, this message translates to:
  /// **'Replace photo'**
  String get inspReplacePhoto;

  /// Phase 3c: inspections and the Deficiency Log.
  ///
  /// In en, this message translates to:
  /// **'Deficiencies found by inspections, tracked until fixed (Safety Plan, Section 7c).'**
  String get defSubtitle;

  /// Phase 3c: inspections and the Deficiency Log.
  ///
  /// In en, this message translates to:
  /// **'{count} open'**
  String defOpenCount(int count);

  /// Phase 3c: inspections and the Deficiency Log.
  ///
  /// In en, this message translates to:
  /// **'{count} corrected'**
  String defCorrectedCount(int count);

  /// Phase 3c: inspections and the Deficiency Log.
  ///
  /// In en, this message translates to:
  /// **'Open'**
  String get defFilterOpen;

  /// Phase 3c: inspections and the Deficiency Log.
  ///
  /// In en, this message translates to:
  /// **'No deficiencies to show'**
  String get defNone;

  /// Phase 3c: inspections and the Deficiency Log.
  ///
  /// In en, this message translates to:
  /// **'Identified: {date}'**
  String defIdentified(String date);

  /// Phase 3c: inspections and the Deficiency Log.
  ///
  /// In en, this message translates to:
  /// **'Responsible: {name}'**
  String defResponsible(String name);

  /// Phase 3c: inspections and the Deficiency Log.
  ///
  /// In en, this message translates to:
  /// **'Not assigned yet'**
  String get defNotAssigned;

  /// Phase 3c: inspections and the Deficiency Log.
  ///
  /// In en, this message translates to:
  /// **'Target date: {date}'**
  String defTargetDate(String date);

  /// Phase 3c: inspections and the Deficiency Log.
  ///
  /// In en, this message translates to:
  /// **'Resolved: {date}'**
  String defResolved(String date);

  /// Phase 3c: inspections and the Deficiency Log.
  ///
  /// In en, this message translates to:
  /// **'Not yet'**
  String get defNotYet;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Weekly safety meeting'**
  String get meetingKindWeekly;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Monthly project safety meeting'**
  String get meetingKindMonthly;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Every Thursday, 08:00'**
  String get meetingScheduleWeekly;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'One Thursday a month, 08:30'**
  String get meetingScheduleMonthly;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Site Manager, Safety Officer (SSHO) and Foreman'**
  String get meetingAudienceWeekly;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Project Manager, QA/QC, Site Manager and Safety Officer'**
  String get meetingAudienceMonthly;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Incidents reported this week (if any)'**
  String get meetingTopicWeekly1;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Incident reviews and investigation status'**
  String get meetingTopicWeekly2;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Corrective actions and lessons learned'**
  String get meetingTopicWeekly3;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Safety improvements and follow-up actions'**
  String get meetingTopicWeekly4;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'New or recurring site hazards'**
  String get meetingTopicWeekly5;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Incidents reported this month and their review status'**
  String get meetingTopicMonthly1;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Changes required to the Safety Plan or work controls'**
  String get meetingTopicMonthly2;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Corrective actions and improvements to approve'**
  String get meetingTopicMonthly3;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'In Progress'**
  String get dailyMeetingStatusInProgress;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Completed'**
  String get dailyMeetingStatusCompleted;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Present'**
  String get attendancePresent;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Late'**
  String get attendanceLate;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Absent'**
  String get attendanceAbsent;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Safety'**
  String get concernCategorySafety;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Equipment'**
  String get concernCategoryEquipment;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Environment'**
  String get concernCategoryEnvironment;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Worker'**
  String get concernCategoryWorker;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Other'**
  String get concernCategoryOther;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Handwritten notes'**
  String get evidenceTypeHandwrittenNotes;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Sign-in sheet'**
  String get evidenceTypeSignInSheet;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Briefing photo'**
  String get evidenceTypeBriefingPhoto;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Document'**
  String get evidenceTypeDocument;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Other'**
  String get evidenceTypeOther;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Briefed'**
  String get briefingSatisfied;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Briefing outstanding'**
  String get briefingRequired;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'No briefing on record'**
  String get briefingNone;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Daily Safety Meetings are led by the Safety Officer. The Foreman records attendance and the outcome; Site Managers and Safety Officers review them. This feature is not part of the system administration role.'**
  String get mtgAdminNotRole;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Your Safety Officer leads the Daily Safety Meeting for today\'s site operations and PPE. Your Foreman records attendance and the outcome. Your own Pre-Start Check and briefings are on your home screen.'**
  String get mtgWorkerInfo;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'No organisation has been set up yet. Set it up from Operations first.'**
  String get mtgOrgNotSetUp;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Could not load JV ALMA CIS. Please try again.'**
  String get mtgOrgLoadFailed;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Meeting Details'**
  String get mtgDetailsTitle;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'… concerns'**
  String get mtgConcernsCounting;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 concern} other{{count} concerns}}'**
  String mtgConcernCount(int count);

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Notes (optional)'**
  String get mtgNotesOptional;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Saved on this phone — it will be sent when the signal is back.'**
  String get fdSavedOffline;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'No signal: the meeting is saved on this phone and will be sent when the signal is back. You can record it now.'**
  String get fdStartedOffline;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Today\'s scheduled work'**
  String get fdTodaysWork;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Could not load today\'s schedule.'**
  String get fdLoadFailed;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Nothing is scheduled for you today.'**
  String get fdNothingToday;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, other{{count} open hazard(s) at this site}}'**
  String fdOpenHazards(int count);

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Start today\'s meeting'**
  String get fdStartMeeting;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Continue the meeting'**
  String get fdContinueMeeting;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'View the meeting'**
  String get fdViewMeeting;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Stop Work active'**
  String get fdStopWorkActive;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Make-safe only'**
  String get fdMakeSafeOnly;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'AHA: {title}'**
  String fdAha(String title);

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'PPE: {items}'**
  String fdPpe(String items);

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Pre-Start not done'**
  String get fdPreStartNotDone;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Pre-Start {outcome}'**
  String fdPreStart(String outcome);

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Today\'s meeting'**
  String get fdTodaysMeeting;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Today\'s meeting — {site}'**
  String fdTodaysMeetingAt(String site);

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Saved on this phone — waiting for signal'**
  String get fdWaitingSignal;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Returned for correction'**
  String get fdReturned;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'In progress'**
  String get fdInProgress;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'started {time}'**
  String fdStartedAt(String time);

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Completed'**
  String get fdCompletedState;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'submission {n}'**
  String fdSubmission(int n);

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'accepted'**
  String get fdAccepted;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Safety Officer-led site operations and PPE talk'**
  String get fdLedTitle;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'The Safety Officer leads with the Site Manager, Foreman and crew. Whoever led the talk — Foreman, Safety Officer or subcontractor — records attendance, the topics discussed (typed, with their subsections) and the outcome here.'**
  String get fdLedBody;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Not yet sent'**
  String get fdNotYetSent;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Everything you record is kept on this phone and sent in order when the signal is back. If it only reaches the server on a later day it is refused and shown as failed — never recorded against the wrong day.'**
  String get fdNotYetSentBody;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Your submission {n} is kept as it was. Correct the record and complete it again to resubmit.'**
  String fdResubmitNote(int n);

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Concerns'**
  String get fdConcerns;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'{count} recorded'**
  String fdConcernsRecorded(int count);

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Add concern'**
  String get fdAddConcern;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Complete the meeting'**
  String get fdCompleteMeeting;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Summary'**
  String get fdSummary;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'What was discussed and decided — not added yet.'**
  String get fdSummaryEmpty;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Summary saved.'**
  String get fdSummarySaved;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Add summary'**
  String get fdAddSummary;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Edit summary'**
  String get fdEditSummary;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Plan AHAs covered with the crew'**
  String get fdAhaTitle;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Cover at least one AHA of each scheduled activity before completing.'**
  String get fdAhaBody;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'AHA coverage saved.'**
  String get fdAhaSaved;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Crew attendance'**
  String get fdCrew;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'{done} of {total} attended'**
  String fdCrewAttended(int done, int total);

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'not recorded'**
  String get fdNotRecorded;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Record {name}'**
  String fdRecordPerson(String name);

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Brief late arrivals'**
  String get fdBriefLate;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Topics discussed'**
  String get fdTopics;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Add topic'**
  String get fdAddTopic;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Supplementary briefings'**
  String get fdSupp;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'A record of extra briefings given at this meeting. It does not count as watching a video or as a learning acknowledgement.'**
  String get fdSuppBody;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Late arrivals'**
  String get fdLateArrivals;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Record briefing'**
  String get fdRecordBriefing;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Attendance recorded.'**
  String get fdAttendanceRecorded;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Add a topic'**
  String get fdAddATopic;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Topic'**
  String get fdTopic;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'What was discussed (optional)'**
  String get fdTopicNote;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Topic added.'**
  String get fdTopicAdded;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Subsections'**
  String get fdSubsections;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Add subsection'**
  String get fdAddSubsection;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Type a subsection, e.g. under Scaffolding: ties, base plates…'**
  String get fdSubsectionHint;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Edit topic'**
  String get fdEditTopic;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Topic updated.'**
  String get fdTopicUpdated;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Topic removed.'**
  String get fdTopicRemoved;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Review submitted meetings'**
  String get fdReviewMeetings;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Attachment added.'**
  String get fdAttachmentAdded;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Subcontractor Safety Officer'**
  String get mtgSubcontractorSafetyOfficer;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Free-form inspection'**
  String get inspectionKindFreeform;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Inspection title'**
  String get inspFreeformTitle;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Section'**
  String get inspSection;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Add section'**
  String get inspAddSection;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Create inspection'**
  String get inspCreateFreeform;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'You can attach scans or photos of what you inspected (PDF or image, up to 10 MB each).'**
  String get inspAttachmentsHelp;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Add a concern'**
  String get fdAddAConcern;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Concern'**
  String get fdConcern;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Concern added.'**
  String get fdConcernAdded;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Record a supplementary briefing'**
  String get fdRecordSupp;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'What was briefed'**
  String get fdWhatBriefed;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Briefing recorded.'**
  String get fdBriefingRecorded;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'What they missed and were briefed on'**
  String get fdWhatMissed;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Late-arrival briefing recorded.'**
  String get fdLateRecorded;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Meeting completed.'**
  String get fdMeetingCompleted;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Meeting summary'**
  String get fdSummaryTitle;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'What was discussed and decided'**
  String get fdSummaryLabel;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'How late (optional)'**
  String get fdHowLate;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Why absent (optional)'**
  String get fdWhyAbsent;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Which activity?'**
  String get fdWhichActivity;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Activity (optional)'**
  String get fdActivityOptional;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Who was briefed?'**
  String get fdWhoBriefed;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Crew outcome'**
  String get fdCrewOutcome;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'What happened'**
  String get fdWhatHappened;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Complete'**
  String get fdComplete;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'You do not have permission to view daily safety meetings.'**
  String get dsmNoPermission;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Completed meetings'**
  String get dsmCompletedMeetings;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Project'**
  String get dsmProject;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'All projects'**
  String get dsmAllProjects;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Search projects'**
  String get dsmSearchProjects;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Unable to load daily safety meetings. Please try again.'**
  String get dsmLoadFailed;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'No daily safety meetings recorded yet.'**
  String get dsmNone;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'No daily safety meetings recorded yet for this project.'**
  String get dsmNoneProject;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Project: {project} · Foreman: {foreman}'**
  String dsmProjectForeman(String project, String foreman);

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'{activities} activities · {points} safety points · {concerns}'**
  String dsmCounts(int activities, int points, String concerns);

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'AHA covered: {list}'**
  String dsmAhaCovered(String list);

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Daily Safety Meeting'**
  String get dsmEyebrow;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'{count} activities'**
  String dsmActivitiesChip(int count);

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'{count} safety points'**
  String dsmPointsChip(int count);

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Meeting Information'**
  String get dsmInfo;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Organization'**
  String get dsmOrganization;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Date'**
  String get dsmDate;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Foreman'**
  String get dsmForeman;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Status'**
  String get dsmStatus;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Crew result'**
  String get dsmCrewResult;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Activities Discussed'**
  String get dsmActivities;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Scheduled · plan AHAs covered: {list}'**
  String dsmScheduledAhas(String list);

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'none'**
  String get dsmNoneWord;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'No activities recorded.'**
  String get dsmNoActivities;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Risk Assessments (AHA) Covered'**
  String get dsmAhas;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'No risk assessment recorded.'**
  String get dsmNoAha;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Revision {revision}'**
  String dsmRevision(int revision);

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Safety Points Covered'**
  String get dsmPoints;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'No safety points recorded.'**
  String get dsmNoPoints;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'(added by Foreman)'**
  String get dsmAddedByForeman;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'(added by Foreman, about {name})'**
  String dsmAddedByForemanAbout(String name);

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Attendance ({done}/{total})'**
  String dsmAttendance(int done, int total);

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'No attendance recorded.'**
  String get dsmNoAttendance;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Briefed in person on: {list}'**
  String dsmBriefedInPerson(String list);

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Supplementary briefings (meeting record, not learning evidence)'**
  String get dsmSupp;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Briefed: {names}'**
  String dsmBriefed(String names);

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'No concerns recorded.'**
  String get dsmNoConcerns;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'No corrective actions recorded.'**
  String get dsmNoActions;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'(assigned: {name})'**
  String dsmActionAssigned(String name);

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'{suggested} suggested at the start, {kept} kept.'**
  String dsmSuggested(int suggested, int kept);

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Not covered: {list}.'**
  String dsmNotCovered(String list);

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Added: {list}.'**
  String dsmAdded(String list);

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Evidence'**
  String get dsmEvidence;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'No evidence attached.'**
  String get dsmNoEvidence;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Expected meetings'**
  String get ovTitle;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'From the issued weekly schedule: one meeting per site, Foreman and scheduled day.'**
  String get ovBody;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Period'**
  String get ovPeriod;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Today'**
  String get ovToday;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Last 7 days'**
  String get ovLast7;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Last 28 days'**
  String get ovLast28;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Could not load meetings.'**
  String get ovLoadFailed;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'No scheduled work in this period.'**
  String get ovNone;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'missing'**
  String get ovShortMissing;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'overdue'**
  String get ovShortOverdue;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'returned'**
  String get ovShortReturned;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'not started'**
  String get ovShortNotStarted;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'in progress'**
  String get ovShortInProgress;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'awaiting review'**
  String get ovShortSubmitted;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'accepted'**
  String get ovShortAccepted;

  /// No description provided for @ovShortPublished.
  ///
  /// In en, this message translates to:
  /// **'published'**
  String get ovShortPublished;

  /// No description provided for @ovPublish.
  ///
  /// In en, this message translates to:
  /// **'Publish'**
  String get ovPublish;

  /// No description provided for @ovPublishedDone.
  ///
  /// In en, this message translates to:
  /// **'Published to the Site Manager.'**
  String get ovPublishedDone;

  /// Daily meeting oversight: the Safety Officer edits the summary.
  ///
  /// In en, this message translates to:
  /// **'Edit summary'**
  String get ovEditSummary;

  /// Files of a sent daily meeting.
  ///
  /// In en, this message translates to:
  /// **'Attachments and audio'**
  String get ovFiles;

  /// Files of a sent daily meeting.
  ///
  /// In en, this message translates to:
  /// **'No files yet.'**
  String get ovFilesNone;

  /// Files of a sent daily meeting.
  ///
  /// In en, this message translates to:
  /// **'Add document or photo'**
  String get ovFilesAdd;

  /// Files of a sent daily meeting.
  ///
  /// In en, this message translates to:
  /// **'Add audio'**
  String get ovFilesAddAudio;

  /// Files of a sent daily meeting.
  ///
  /// In en, this message translates to:
  /// **'Record on your phone first, then choose the recording here.'**
  String get ovFilesAudioHint;

  /// Files of a sent daily meeting.
  ///
  /// In en, this message translates to:
  /// **'Adding the file…'**
  String get ovFilesUploading;

  /// Files of a sent daily meeting.
  ///
  /// In en, this message translates to:
  /// **'File added.'**
  String get ovFilesAdded;

  /// Files of a sent daily meeting.
  ///
  /// In en, this message translates to:
  /// **'File removed.'**
  String get ovFilesRemoved;

  /// Files of a sent daily meeting.
  ///
  /// In en, this message translates to:
  /// **'That recording is larger than 20 MB.'**
  String get ovFilesAudioTooLarge;

  /// Files of a sent daily meeting.
  ///
  /// In en, this message translates to:
  /// **'The files could not be loaded.'**
  String get ovFilesLoadFailed;

  /// Files of a sent daily meeting.
  ///
  /// In en, this message translates to:
  /// **'That kind of file cannot be added here.'**
  String get ovFilesWrongType;

  /// Recording a daily meeting in the app (2026-12-17).
  ///
  /// In en, this message translates to:
  /// **'Record the meeting'**
  String get mrTitle;

  /// Recording a daily meeting in the app (2026-12-17).
  ///
  /// In en, this message translates to:
  /// **'Any language is fine. Keep the phone near the speaker.'**
  String get mrHint;

  /// Recording a daily meeting in the app (2026-12-17).
  ///
  /// In en, this message translates to:
  /// **'Recording… keep this page open.'**
  String get mrRecording;

  /// Recording a daily meeting in the app (2026-12-17).
  ///
  /// In en, this message translates to:
  /// **'Start recording'**
  String get mrStart;

  /// Recording a daily meeting in the app (2026-12-17).
  ///
  /// In en, this message translates to:
  /// **'Stop and add'**
  String get mrStop;

  /// Recording a daily meeting in the app (2026-12-17).
  ///
  /// In en, this message translates to:
  /// **'The microphone cannot be used. Allow it for this app in the phone or browser settings, or add an audio file instead.'**
  String get mrNoMicrophone;

  /// Recording a daily meeting in the app (2026-12-17).
  ///
  /// In en, this message translates to:
  /// **'Nothing was recorded. Please try again.'**
  String get mrFailed;

  /// Recording a daily meeting in the app (2026-12-17).
  ///
  /// In en, this message translates to:
  /// **'Take a photo of your notes'**
  String get mrTakePhoto;

  /// Recording a daily meeting in the app (2026-12-17).
  ///
  /// In en, this message translates to:
  /// **'Add an audio file'**
  String get mrAudioFile;

  /// Recording a daily meeting in the app (2026-12-17).
  ///
  /// In en, this message translates to:
  /// **'Notes on paper? Take a photo. Meeting held in another language? Record it or add the audio, and write a summary too so everyone can read it.'**
  String get mrEvidenceBody;

  /// Recording a daily meeting in the app (2026-12-17).
  ///
  /// In en, this message translates to:
  /// **'This meeting has audio. Write a short summary before you finish.'**
  String get mrSummaryNeeded;

  /// Recording a daily meeting in the app (2026-12-17).
  ///
  /// In en, this message translates to:
  /// **'Not sent yet — try again: {name}'**
  String mrSendAgain(String name);

  /// Daily meeting oversight: the Safety Officer edits the summary.
  ///
  /// In en, this message translates to:
  /// **'Summary of the meeting'**
  String get ovSummaryLabel;

  /// Daily meeting oversight: the Safety Officer edits the summary.
  ///
  /// In en, this message translates to:
  /// **'Summary saved. The Foreman\'s own version is kept.'**
  String get ovSummarySaved;

  /// Daily meeting oversight: the Safety Officer edits the summary.
  ///
  /// In en, this message translates to:
  /// **'No summary was written.'**
  String get ovNoSummary;

  /// No description provided for @ovStatePublished.
  ///
  /// In en, this message translates to:
  /// **'Published — awaiting Site Manager acceptance'**
  String get ovStatePublished;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Missing — no meeting recorded'**
  String get ovStateMissing;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Overdue — started but not completed'**
  String get ovStateOverdue;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Returned for correction'**
  String get ovStateReturned;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Due today — not started'**
  String get ovStateNotStarted;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'In progress'**
  String get ovStateInProgress;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Submitted — awaiting review'**
  String get ovStateSubmitted;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Resubmitted (submission {n}) — awaiting Safety Officer review'**
  String ovStateResubmitted(int n);

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Reviewed and accepted'**
  String get ovStateAccepted;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Foreman: {name}'**
  String ovForeman(String name);

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Returned: {reason}'**
  String ovReturnedReason(String reason);

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Return for correction'**
  String get ovReturnTitle;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'What must the Foreman correct?'**
  String get ovReturnLabel;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Return'**
  String get ovReturn;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Returned to the Foreman. The submission is kept.'**
  String get ovReturnedDone;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Accepted.'**
  String get ovAcceptedDone;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Accept'**
  String get ovAccept;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Enter a reason to continue.'**
  String get promptReasonRequired;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Weekly and monthly safety meetings are recorded by the Safety Officer.'**
  String get smUnavailable;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'{kind} recorded.'**
  String smRecorded(String kind);

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Weekly: Site Manager, Safety Officer (SSHO) and Foreman review incidents, reviews and improvements. Monthly: Project Manager, QA/QC, Site Manager and Safety Officer review incidents and required changes.'**
  String get smSubtitle;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Could not load the meetings. Please try again.'**
  String get smLoadFailed;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Past meetings'**
  String get smPast;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Weekly'**
  String get smWeekly;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Monthly'**
  String get smMonthly;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'No meetings recorded yet.'**
  String get smNone;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Held this week'**
  String get smHeldWeek;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Held this month'**
  String get smHeldMonth;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Not recorded this week'**
  String get smNotWeek;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Not recorded this month'**
  String get smNotMonth;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'All sites'**
  String get smAllSites;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'{count} attended'**
  String smAttendedCount(int count);

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Record meeting'**
  String get smRecordMeeting;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 subject} other{{count} subjects}}'**
  String smSubjectCount(int count);

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Run by {name}'**
  String smRunBy(String name);

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Unknown person'**
  String get smUnknownPerson;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Subjects covered'**
  String get smSubjects;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Attended'**
  String get smAttended;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'{name} (no account)'**
  String smNoAccount(String name);

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Concerns raised'**
  String get smConcernsRaised;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Notes'**
  String get smNotes;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'choose the site'**
  String get smMissingSite;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'tick at least one subject'**
  String get smMissingSubject;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'add who attended'**
  String get smMissingAttendee;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'To record it: {list}.'**
  String smToRecord(String list);

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Record this meeting?'**
  String get smConfirmTitle;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'{kind} on {date}, {count} attended. A recorded meeting is part of the safety record and can\'t be changed afterwards.'**
  String smConfirmBody(String kind, String date, int count);

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Check again'**
  String get smCheckAgain;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Record'**
  String get smRecord;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Record Meeting'**
  String get smRecordPageTitle;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Record {kind}'**
  String smRecordHeader(String kind);

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'{schedule} · {audience}. You are recorded as the person who ran it.'**
  String smRecordSubtitle(String schedule, String audience);

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'When was it held?'**
  String get smWhen;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Today · tap to change'**
  String get smTodayTap;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Tap to change'**
  String get smTapChange;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Supervisors from every site'**
  String get smAllSitesSub;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'One site'**
  String get smOneSite;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Tap each subject you talked about.'**
  String get smTapSubjects;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Another subject'**
  String get smAnotherSubject;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Add subject'**
  String get smAddSubject;

  /// Safety meetings: free-form subjects entered by the Safety Officer.
  ///
  /// In en, this message translates to:
  /// **'Write the subjects you covered — a title for each one, with its sub-points underneath.'**
  String get smSubjectsOwn;

  /// No description provided for @smSuggestedActivities.
  ///
  /// In en, this message translates to:
  /// **'Scheduled this week — tap to add as a subject:'**
  String get smSuggestedActivities;

  /// No description provided for @smTopicSafetyConcerns.
  ///
  /// In en, this message translates to:
  /// **'Safety concerns'**
  String get smTopicSafetyConcerns;

  /// No description provided for @smTopicHazards.
  ///
  /// In en, this message translates to:
  /// **'Hazards'**
  String get smTopicHazards;

  /// No description provided for @smTopicPpe.
  ///
  /// In en, this message translates to:
  /// **'PPE'**
  String get smTopicPpe;

  /// No description provided for @smTopicActionsTaken.
  ///
  /// In en, this message translates to:
  /// **'Actions taken'**
  String get smTopicActionsTaken;

  /// No description provided for @smTopicWorkActivities.
  ///
  /// In en, this message translates to:
  /// **'Work activities'**
  String get smTopicWorkActivities;

  /// Safety meetings: a sub-point under a subject.
  ///
  /// In en, this message translates to:
  /// **'Add point'**
  String get smAddPoint;

  /// Safety meetings: remove a subject from the form.
  ///
  /// In en, this message translates to:
  /// **'Remove subject'**
  String get smRemoveSubject;

  /// Monthly meeting notes written as minutes.
  ///
  /// In en, this message translates to:
  /// **'Minutes'**
  String get smMinutes;

  /// Monthly meeting minutes guidance.
  ///
  /// In en, this message translates to:
  /// **'The minutes: safety concerns, hazards, PPE, actions taken and work activities discussed and agreed.'**
  String get smMinutesHint;

  /// Monthly structured minutes: agenda items section.
  ///
  /// In en, this message translates to:
  /// **'Items discussed & decisions'**
  String get smMinutesItems;

  /// Monthly minutes: what was discussed under an item.
  ///
  /// In en, this message translates to:
  /// **'Discussed'**
  String get smMinutesDiscussed;

  /// Monthly minutes: what was decided under an item.
  ///
  /// In en, this message translates to:
  /// **'Decision'**
  String get smMinutesDecision;

  /// Monthly minutes: add an agenda item.
  ///
  /// In en, this message translates to:
  /// **'Add item'**
  String get smAddMinutesItem;

  /// Monthly minutes: agenda item title.
  ///
  /// In en, this message translates to:
  /// **'Item'**
  String get smMinutesItemTitle;

  /// Monthly minutes: what must be done.
  ///
  /// In en, this message translates to:
  /// **'Action'**
  String get smActionText;

  /// Monthly structured minutes: actions section.
  ///
  /// In en, this message translates to:
  /// **'Actions agreed'**
  String get smMinutesActions;

  /// Monthly minutes: the person responsible for an action.
  ///
  /// In en, this message translates to:
  /// **'Owner'**
  String get smActionOwner;

  /// Monthly minutes: an action's due date.
  ///
  /// In en, this message translates to:
  /// **'Due date'**
  String get smActionDue;

  /// Monthly minutes: add an action.
  ///
  /// In en, this message translates to:
  /// **'Add action'**
  String get smAddAction;

  /// Monthly minutes: matters arising.
  ///
  /// In en, this message translates to:
  /// **'Matters arising'**
  String get smMattersArising;

  /// Monthly minutes: the next meeting's date.
  ///
  /// In en, this message translates to:
  /// **'Next meeting'**
  String get smNextMeeting;

  /// Files attached to a safety meeting record.
  ///
  /// In en, this message translates to:
  /// **'Attachments'**
  String get smAttachmentsTitle;

  /// Attach a PDF or image to a safety meeting.
  ///
  /// In en, this message translates to:
  /// **'Add attachment'**
  String get smAddAttachment;

  /// Safety meeting attachments guidance.
  ///
  /// In en, this message translates to:
  /// **'Attach a signed paper attendance form, a photo, or a supporting document (PDF or image).'**
  String get smAttachmentsHelp;

  /// In-app attendee signatures for a monthly meeting.
  ///
  /// In en, this message translates to:
  /// **'Signatures'**
  String get smSignaturesTitle;

  /// Capture an attendee signature in the app.
  ///
  /// In en, this message translates to:
  /// **'Sign'**
  String get smSign;

  /// This attendee has signed in the app.
  ///
  /// In en, this message translates to:
  /// **'Signed'**
  String get smSigned;

  /// Signature pad dialog title.
  ///
  /// In en, this message translates to:
  /// **'Sign here'**
  String get smSignatureTitle;

  /// Clear the signature pad.
  ///
  /// In en, this message translates to:
  /// **'Clear'**
  String get smClearSignature;

  /// Capturing the drawn signature as an image failed.
  ///
  /// In en, this message translates to:
  /// **'The signature could not be captured. Please sign again.'**
  String get smSignatureFailed;

  /// A meeting attachment failed to open.
  ///
  /// In en, this message translates to:
  /// **'That attachment could not be opened.'**
  String get smOpenAttachmentFailed;

  /// A safety meeting attachment exceeded the size limit.
  ///
  /// In en, this message translates to:
  /// **'That attachment is larger than 10 MB.'**
  String get smAttachmentTooLarge;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Who attended?'**
  String get smWhoAttended;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Choose the site first to see its people.'**
  String get smChooseSiteFirst;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Nobody to list here — add people below by name.'**
  String get smNobody;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Clear all'**
  String get smClearAll;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Everyone listed attended'**
  String get smEveryoneAttended;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Search by name'**
  String get smSearchName;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Show {count} more from the organization'**
  String smShowMore(int count);

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Other attendees without accounts (add Project Manager and QA/QC names here):'**
  String get smOthersMonthly;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Other attendees without an account (visitors, subcontractors):'**
  String get smOthersWeekly;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Name'**
  String get smNameHint;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Add person'**
  String get smAddPerson;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Anything people raised. If something on site needs fixing, also report it with \"Report a Safety Issue\" so it is tracked.'**
  String get smConcernsHelp;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Remove'**
  String get smRemove;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Your account has no organization yet.'**
  String get ptNoOrg;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Could not load safety meeting points. Please try again.'**
  String get ptLoadFailed;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'No safety meeting points are available yet.'**
  String get ptNoneAvailable;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'You do not have permission to manage safety meeting points.'**
  String get ptNoPermission;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'No organisation has been set up yet.'**
  String get ptOrgNotSetUp;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Reusable topics and locations available for this organization\'s safety meetings.'**
  String get ptSubtitle;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Add meeting point'**
  String get ptAddTooltip;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'New Meeting Point'**
  String get ptNew;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'No safety meeting points yet.'**
  String get ptNone;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Activities: {list}'**
  String ptActivities(String list);

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Risks: {list}'**
  String ptRisks(String list);

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Edit'**
  String get ptEdit;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Deactivate'**
  String get ptDeactivate;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Activate'**
  String get ptActivate;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Other'**
  String get ptOtherGroup;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Create'**
  String get ptCreate;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Meeting Point'**
  String get ptPageTitle;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Edit meeting point'**
  String get ptEditEyebrow;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'New meeting point'**
  String get ptNewEyebrow;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Safety Meeting Point'**
  String get ptDefaultTitle;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Every activity'**
  String get ptEveryActivity;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 activity} other{{count} activities}}'**
  String ptActivityCount(int count);

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'About this point'**
  String get ptAbout;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Title'**
  String get ptTitleLabel;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'A title is required.'**
  String get ptTitleRequired;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Category'**
  String get ptCategory;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'A category is required.'**
  String get ptCategoryRequired;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Description'**
  String get ptDescription;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Applicable activities'**
  String get ptApplicable;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Leave all unchecked to apply to every activity.'**
  String get ptLeaveUnchecked;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'No activities exist yet in this organization.'**
  String get ptNoActivities;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Applicable risks'**
  String get ptRisksLabel;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Comma-separated risk ids or names.'**
  String get ptRisksHelp;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Status'**
  String get ptStatus;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Active'**
  String get ptActive;

  /// Phase 3c: daily, weekly and monthly meetings.
  ///
  /// In en, this message translates to:
  /// **'Inactive'**
  String get ptInactive;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Draft'**
  String get planStatusDraft;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'With the Safety Officer'**
  String get planStatusInReview;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Reviewed — ready to publish'**
  String get planStatusReviewed;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Published baseline'**
  String get planStatusPublished;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Superseded'**
  String get planStatusSuperseded;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Withdrawn'**
  String get planStatusWithdrawn;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Project pending confirmation'**
  String get spProjectPending;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Project details unavailable'**
  String get spProjectUnavailable;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Project: {name}'**
  String spProject(String name);

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Site not assigned'**
  String get spSiteNotAssigned;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Site details unavailable'**
  String get spSiteUnavailable;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Site: {name}'**
  String spSite(String name);

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Project/site details could not be loaded.'**
  String get spContextFailed;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Loading project and site…'**
  String get spContextLoading;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Current baseline v{version}'**
  String spCurrentBaseline(int version);

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Retry project/site details'**
  String get spRetryContext;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Open workspace'**
  String get spOpenWorkspace;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'v{version} · {status}'**
  String spVersionChip(int version, String status);

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'No revision has been started.'**
  String get spNoRevision;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Add the AHA to this existing plan version.'**
  String get spHintAddAha;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'This plan is published. Open its workspace to start an amendment before adding an AHA.'**
  String get spHintPublished;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'This version is with the Safety Officer. Add the AHA if it is returned for changes.'**
  String get spHintWithSo;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Open the plan workspace to start its first revision, then add the AHA here.'**
  String get spHintStart;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Safety Plans are managed by the Admin and reviewed by the Safety Officer.'**
  String get spNotRole;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Upload the Safety Plan, AHA and Gantt programme for review'**
  String get spSubAdmin;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Independent review of every plan version'**
  String get spSubSo;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Published site baselines'**
  String get spSubSm;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Upload Safety Documents'**
  String get spUploadDocs;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Ready to publish'**
  String get spReadyToPublish;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Awaiting your review'**
  String get spAwaitingYourReview;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'In progress'**
  String get spInProgress;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'No verified package is waiting to be published.'**
  String get spQueueEmptySm;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Nothing is waiting for your review. A plan version reaches you when the Admin submits it (plans still being prepared are listed below as \"Version in progress\").'**
  String get spQueueEmptySo;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'No plan version is in progress.'**
  String get spQueueEmptyAdmin;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Published plans by contract'**
  String get spPublishedByContract;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Plans by contract'**
  String get spByContract;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'No baseline has been published yet.'**
  String get spNoBaseline;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'No Safety Plan yet; create the project first on the Projects page, then create its plan.'**
  String get spNoPlanAdmin;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'No Safety Plan yet.'**
  String get spNoPlan;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Unassigned plans'**
  String get spUnassigned;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Contracts'**
  String get spContracts;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Contract folder'**
  String get spContractFolder;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'This contract folder has no Safety Plans yet.'**
  String get spFolderEmpty;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Choose a contract folder to see its Safety Plan, AHA, and available revisions.'**
  String get spChooseFolder;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 plan} other{{count} plans}}'**
  String spPlanCount(int count);

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Starting'**
  String get spStarting;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Safety Plan stored (no AHA yet). Extracting it now.'**
  String get spStoredNoAha;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Safety Plan and AHA stored. Extracting them now.'**
  String get spStoredWithAha;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'{title} · v{version}'**
  String spSummaryTitle(String title, int version);

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **' (amendment)'**
  String get spAmendmentSuffix;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'{active} items · {unverified} unverified · {disputed} disputed'**
  String spItemCounts(int active, int unverified, int disputed);

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, other{{count} open issue(s)}}'**
  String spOpenIssues(int count);

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Amendment impact not yet determined'**
  String get spImpactPending;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Create a new Safety Plan from documents'**
  String get piTitle;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'This creates a separate Safety Plan record. If the plan already exists, cancel and open it from its project folder to add only the AHA to its draft or amendment. For a new plan, upload the approved documents here. Project, site, activities, hazards and controls are proposed for review; uploading does not approve anything.'**
  String get piBody;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Choose Safety Plan (PDF or image)'**
  String get piChoosePlan;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Choose its AHA (PDF or image)'**
  String get piChooseAha;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Choose current project Gantt (optional)'**
  String get piChooseGantt;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Gantt upload supports PDF, images and Excel .xlsx workbooks. Excel formulas are ignored during extraction.'**
  String get piGanttHelp;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Without the AHA, hazards and controls may be missing. You can add it later.'**
  String get piNoAha;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Plan title'**
  String get piPlanTitle;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Upload'**
  String get piUpload;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Creating the plan'**
  String get piCreating;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Uploading {name}'**
  String piUploading(String name);

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'{message} The plan was created; open it to retry the upload.'**
  String piCreatedRetry(String message);

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Confirm the project'**
  String get piConfirmProject;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'The documents\' project name has not been recorded on the site item yet. Adopt or correct the site item (from the Safety Plan) first.'**
  String get piNoProjectName;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'From the documents: {name}'**
  String piFromDocuments(String name);

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **' — client {client}'**
  String piClient(String client);

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Create \"{name}\"'**
  String piCreate(String name);

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'As named in the documents'**
  String get piAsNamed;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Use the existing \"{name}\"'**
  String piUseExisting(String name);

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Same name — no duplicate is created'**
  String get piSameName;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Code {code} — no duplicate is created'**
  String piSameCode(String code);

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Confirm and publish'**
  String get piConfirmPublish;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Safety Plan'**
  String get docRoleSafetyPlan;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Activity Hazard Analysis (AHA)'**
  String get docRoleAha;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Project Gantt programme'**
  String get docRoleGantt;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Approval evidence'**
  String get docRoleApproval;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Appendices'**
  String get docRoleAppendix;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Drawings'**
  String get docRoleDrawing;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Other documents'**
  String get docRoleOther;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Uploaded'**
  String get docUploaded;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Replaced by a later revision'**
  String get docReplaced;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Uploaded — being transcribed (draft v{version})'**
  String docDraft(int version);

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Under Safety Officer review (v{version})'**
  String docInReview(int version);

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Reviewed — awaiting publication (v{version})'**
  String docReviewed(int version);

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Adopted — published baseline v{version}'**
  String docAdopted(int version);

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Superseded (was baseline v{version})'**
  String docSuperseded(int version);

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Withdrawn (v{version})'**
  String docWithdrawn(int version);

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'date pending'**
  String get docDatePending;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Documents'**
  String get docDocuments;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Documents are grouped by type within this plan. Add an AHA to the existing plan version; do not upload it as a new Safety Plan.'**
  String get docGroupedHelp;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Add AHA document'**
  String get docAddAha;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'No document uploaded yet.'**
  String get docNone;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Rev {rev}'**
  String docRev(int rev);

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Version {version} · {kind}'**
  String planVersionLabel(int version, String kind);

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Original'**
  String get planOriginal;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Amendment'**
  String get planAmendment;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Active baseline: version {version}'**
  String psActiveBaseline(int version);

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'No published baseline yet'**
  String get psNoBaseline;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Back to Safety Plans'**
  String get psBack;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Start amendment to add AHA'**
  String get psStartAmendment;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Start the original version'**
  String get psStartOriginal;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Project work programme'**
  String get psProgramme;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Upload a new site Gantt revision independently. It will be compared with its predecessor and will not change the published Safety Plan or adopted AHA.'**
  String get psProgrammeBody;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Upload Gantt revision'**
  String get psUploadGantt;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Extract latest Gantt'**
  String get psExtractGantt;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'No version yet.'**
  String get psNoVersion;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, other{{count} outstanding gap(s)}}'**
  String psGaps(int count);

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Add the AHA to draft v{version}; it stays in this plan.'**
  String psHintDraft(int version);

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'This plan is published. Start an amendment above, then add only the AHA to that version.'**
  String get psHintAmend;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Start the original version above, then add the Safety Plan and AHA to this plan.'**
  String get psHintOriginal;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'The open version is with the Safety Officer. If it is returned for correction, add the AHA to that version.'**
  String get psHintWithSo;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Choose a PDF, JPEG, PNG or .xlsx file.'**
  String get psChooseFile;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Gantt revision uploaded. Extract it to review changes.'**
  String get psGanttUploaded;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Gantt extraction completed: {proposals} activity proposals. Review them in Work Schedule.'**
  String psGanttExtracted(String proposals);

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Name'**
  String get pdFieldName;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Code'**
  String get pdFieldCode;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Location'**
  String get pdFieldLocation;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Project name (as in the documents)'**
  String get pdFieldProjectName;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Project code / number'**
  String get pdFieldProjectCode;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Client'**
  String get pdFieldClient;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Scope of work'**
  String get pdFieldScopeOfWork;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Sequence (only if the documents state one)'**
  String get pdFieldSequence;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Depends on (only if the documents state it)'**
  String get pdFieldDependencies;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Equipment'**
  String get pdFieldEquipment;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Description'**
  String get pdFieldDescription;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Trade'**
  String get pdFieldTrade;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Work types / specialties (one per line)'**
  String get pdFieldWorkTypes;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Title (feature of work)'**
  String get pdFieldTitle;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Risk rating (only if the source states one)'**
  String get pdFieldRiskRating;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Control type (ppe, procedure, training, inspection, permit, engineering, other)'**
  String get pdFieldControlType;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Clinic / hospital'**
  String get pdFieldClinicName;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Clinic address'**
  String get pdFieldClinicAddress;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Clinic phones (one per line)'**
  String get pdFieldClinicPhones;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Ambulance phone'**
  String get pdFieldAmbulancePhone;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Other numbers (one per line, \"Label: number\")'**
  String get pdFieldOtherNumbers;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Assembly point'**
  String get pdFieldAssemblyPoint;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'First-aid kit location'**
  String get pdFieldFirstAidKitLocation;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'First aiders (one per line)'**
  String get pdFieldFirstAiders;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Notes'**
  String get pdFieldNotes;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Site'**
  String get planItemTypeSite;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Emergency information'**
  String get planItemTypeEmergencyInfo;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Work package'**
  String get planItemTypeWorkPackage;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Activity'**
  String get planItemTypeActivity;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'AHA'**
  String get planItemTypeAha;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Hazard'**
  String get planItemTypeHazard;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Control'**
  String get planItemTypeControl;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Safety Plan'**
  String get pdRoleSafetyPlan;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Appendix'**
  String get pdRoleAppendix;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Activity Hazard Analysis'**
  String get pdRoleAha;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Project Gantt programme'**
  String get pdRoleGantt;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Drawing'**
  String get pdRoleDrawing;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Signed approval (evidence)'**
  String get pdRoleApproval;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Other'**
  String get pdRoleOther;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Add a document to this plan'**
  String get pdUploadTitle;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'This adds a document to the open version of this Safety Plan; it does not create another plan. Choose Activity Hazard Analysis for an AHA or Project Gantt programme for the active work programme. Gantt extraction accepts PDF, images and .xlsx. Excel formulas are excluded from authoritative values.'**
  String get pdUploadHelp;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Choose a PDF, Word, image or XLSX'**
  String get pdChooseFile;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'New revision of an existing document (optional)'**
  String get pdNewRevision;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Document title'**
  String get pdDocTitle;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Document type'**
  String get pdDocType;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Citation {n}'**
  String pdCitation(int n);

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Remove citation {n}'**
  String pdRemoveCitation(int n);

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Source document'**
  String get pdSourceDocument;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Page (citation {n})'**
  String pdCitationPage(int n);

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Section (citation {n}, optional)'**
  String pdCitationSection(int n);

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Correct {type}'**
  String pdCorrectItem(String type);

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Transcribe an item'**
  String get pdTranscribe;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Item type'**
  String get pdItemType;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Under which {parent}'**
  String pdUnderWhich(String parent);

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Verbatim source text (cannot change):'**
  String get pdVerbatimFixed;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Source citations ({count} of {total})'**
  String pdCitationsCount(int count, int total);

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Add another citation'**
  String get pdAddCitation;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Verbatim source text (copied exactly)'**
  String get pdVerbatimInput;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Reason for the correction'**
  String get pdCorrectionReason;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Save correction'**
  String get pdSaveCorrection;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Add item'**
  String get pdAddItem;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Raise an issue'**
  String get pdRaiseTitle;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Type'**
  String get pdType;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Gap — something is missing'**
  String get pdIssueGap;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Ambiguity'**
  String get pdIssueAmbiguity;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Conflict'**
  String get pdIssueConflict;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Description'**
  String get pdDescription;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Items it affects (needed to defer a gap)'**
  String get pdAffectedItems;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Raise'**
  String get pdRaise;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Amendment impact'**
  String get pdImpactTitle;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Does it materially affect safety?'**
  String get pdMaterialQuestion;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Yes — material'**
  String get pdMaterialYes;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'No — not material'**
  String get pdMaterialNo;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Affected areas'**
  String get pdAffectedAreas;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Safety requirements'**
  String get pdAreaRequirements;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Activities'**
  String get pdAreaActivities;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Hazards'**
  String get pdAreaHazards;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Controls'**
  String get pdAreaControls;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Required learning'**
  String get pdAreaLearning;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Note (optional)'**
  String get pdNoteOptional;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Record determination'**
  String get pdRecordDetermination;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'This plan version is not available to you.'**
  String get pvNotAvailable;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Add missing safety information'**
  String get pvAddMissing;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Verify all remaining items'**
  String get pvVerifyAllRemaining;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Return to the Admin'**
  String get pvReturnToAdmin;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'What must be changed?'**
  String get pvWhatChange;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Returned to the Admin.'**
  String get pvReturned;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Determine amendment impact'**
  String get pvDetermineImpact;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Impact determination recorded.'**
  String get pvImpactRecorded;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Reopen for changes'**
  String get pvReopen;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Why must it change?'**
  String get pvWhyChange;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Reopened.'**
  String get pvReopened;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Back to plan versions'**
  String get pvBack;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Mistaken or unwanted version?'**
  String get pvMistakenTitle;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Withdraw this version instead of deleting it. Its source documents and review history are preserved for the audit trail.'**
  String get pvMistakenBody;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Withdraw version {version}'**
  String pvWithdrawVersionN(int version);

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Reason for withdrawal (required)'**
  String get pvWithdrawReason;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Version withdrawn.'**
  String get pvVersionWithdrawn;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Withdraw version'**
  String get pvWithdrawVersion;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Add a source document'**
  String get pvAddSourceTitle;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Add the AHA to this plan version. It stays with this plan and will not create a second Safety Plan.'**
  String get pvAddSourceBody;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Verified package ready to publish'**
  String get pvReadyTitle;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Review the verified amendment and publish it as the site\'s new baseline. The previous baseline will be retained in the version history.'**
  String get pvReadyAmendment;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Review the verified Safety Plan, AHA and work programme before making them available to the assigned site crew.'**
  String get pvReadyOriginal;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Review work schedule'**
  String get pvReviewSchedule;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Publish to Site'**
  String get pvPublish;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Waiting for the Safety Officer to complete review'**
  String get pvWaitingTitle;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'After the Officer completes review and determines the amendment impact, publish this amendment as the site\'s new baseline.'**
  String get pvWaitingAmendment;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'After the Officer completes review, this version will be ready for publication.'**
  String get pvWaitingOriginal;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Returned by the Safety Officer'**
  String get pvReturnedTitle;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, other{{count} outstanding gap(s) awaiting an amendment}}'**
  String pvGapsAwaiting(int count);

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Work in the affected scope cannot be normally scheduled or carried out until an approved amendment resolves it.'**
  String get pvGapsBody;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Add more items with AI extraction'**
  String get pvAiTitle;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'This published baseline is read-only. Start a new amendment to reuse its uploaded documents and existing extraction results. Any undecided proposals will be available to adopt in the draft for Safety Officer review.'**
  String get pvAiBody;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Start new amendment'**
  String get pvStartAmendment;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Nothing is blocking the next step'**
  String get pvNothingBlocking;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Before the next step'**
  String get pvBeforeNext;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'{active} items · {unverified} unverified · {disputed} disputed · {outdated} cite a replaced document'**
  String pvSummaryCounts(
    int active,
    int unverified,
    int disputed,
    int outdated,
  );

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, other{{count} open issue(s)}}'**
  String pvOpenIssues(int count);

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Being prepared by the Admin'**
  String get pvBeingPrepared;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Next: send it to the Safety Officer'**
  String get pvNextSubmitTitle;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Send this version to the Safety Officer. Anything not placed yet and the advisory notes go with it; the Safety Officer decides those, then verifies each item.'**
  String get pvNextSubmitBody;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Submitted. The Safety Officer can now review it.'**
  String get pvSubmitted;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Submit for Safety Officer review'**
  String get pvSubmit;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Safety findings'**
  String get pvFindings;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'No open safety findings.'**
  String get pvNoFindings;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, other{{count} finding(s) need a Safety Officer decision before review can be completed.}}'**
  String pvFindingsNeed(int count);

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Source review'**
  String get pvSourceReview;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Record Safety Officer decision'**
  String get pvRecordDecision;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Source documents'**
  String get pvSourceDocuments;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'No document yet. Upload the Safety Plan and its AHA (choose the document role when uploading).'**
  String get pvNoDocument;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Revision {rev} · {file} · {kb} KB'**
  String pvRevisionLine(int rev, String file, int kb);

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Download'**
  String get pvDownload;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Transcribed items'**
  String get pvTranscribed;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Nothing transcribed yet.'**
  String get pvNothingTranscribed;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Resolved finding history ({count})'**
  String pvResolvedHistory(int count);

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Resolved'**
  String get pvResolved;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'cites a replaced document'**
  String get pvCitesReplaced;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'AI-proposed, adopted by Admin'**
  String get pvAiAdopted;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'item above changed'**
  String get pvItemAboveChanged;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Page {page}'**
  String pvPage(int page);

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Disputed: {note}'**
  String pvDisputed(String note);

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Correct'**
  String get pvCorrect;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Withdraw this item'**
  String get pvWithdrawItem;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Reason'**
  String get pvReason;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Item withdrawn.'**
  String get pvItemWithdrawn;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Withdraw'**
  String get pvWithdraw;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Item verified.'**
  String get pvItemVerified;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Verify'**
  String get pvVerify;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Dispute this item'**
  String get pvDisputeItem;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'What is wrong?'**
  String get pvWhatWrong;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Item disputed.'**
  String get pvItemDisputed;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Dispute'**
  String get pvDispute;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Document added to this plan version. Extracting it now.'**
  String get pvDocumentAdded;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Review started. Verify the items below.'**
  String get pvReviewStarted;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Verify all {count}'**
  String pvVerifyAllN(int count);

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Every remaining unverified item is marked verified by you. Items you entered or corrected are left for someone else; disputed items stay disputed.'**
  String get pvVerifyAllBody;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'I checked every item against its cited page of the Safety Plan or AHA'**
  String get pvVerifyAllCheck;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Verify all'**
  String get pvVerifyAll;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Verified.'**
  String get pvVerifiedDone;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Verified {n}. Next: send it to the Site Manager.'**
  String pvVerifiedNext(int n);

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Verified {n}; {skipped} left ({reason}).'**
  String pvVerifiedSkipped(int n, int skipped, String reason);

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'see the items'**
  String get pvSeeItems;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Sent to the Site Manager.'**
  String get pvReviewCompleted;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, other{Not sent yet. First decide the {count} open finding(s) at the top.}}'**
  String pvBlockedIssues(int count);

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Not sent yet: {reason}'**
  String pvBlocked(String reason);

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Baseline published.'**
  String get pvPublished;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Document downloaded.'**
  String get pvDownloaded;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Item added.'**
  String get pvItemAdded;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Correction saved — the item needs verifying again.'**
  String get pvCorrectionSaved;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Issue raised.'**
  String get pvIssueRaised;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Issue resolved.'**
  String get pvIssueResolved;

  /// The Safety Officer's three-step plan review guide.
  ///
  /// In en, this message translates to:
  /// **'Your review in 3 steps'**
  String get ogTitle;

  /// The Safety Officer's three-step plan review guide.
  ///
  /// In en, this message translates to:
  /// **'Put every item in its place'**
  String get ogStep1;

  /// The Safety Officer's three-step plan review guide.
  ///
  /// In en, this message translates to:
  /// **'Ready to add: {n}'**
  String ogReadyLine(int n);

  /// The Safety Officer's three-step plan review guide.
  ///
  /// In en, this message translates to:
  /// **'Waiting for you to choose where they belong: {n}'**
  String ogPlaceLine(int n);

  /// The Safety Officer's three-step plan review guide.
  ///
  /// In en, this message translates to:
  /// **'Every item is in its place.'**
  String get ogStep1Done;

  /// The Safety Officer's three-step plan review guide.
  ///
  /// In en, this message translates to:
  /// **'Add the ready items ({n})'**
  String ogAddReady(int n);

  /// The Safety Officer's three-step plan review guide.
  ///
  /// In en, this message translates to:
  /// **'Choose where they belong ({n})'**
  String ogPlace(int n);

  /// The Safety Officer's three-step plan review guide.
  ///
  /// In en, this message translates to:
  /// **'Items added: {n}.'**
  String ogAdded(int n);

  /// The Safety Officer's three-step plan review guide.
  ///
  /// In en, this message translates to:
  /// **'Items added: {n}. Not added: {skipped} ({reason})'**
  String ogAddedSkipped(int n, int skipped, String reason);

  /// The Safety Officer's three-step plan review guide.
  ///
  /// In en, this message translates to:
  /// **'Check the items against the documents'**
  String get ogStep2;

  /// The Safety Officer's three-step plan review guide.
  ///
  /// In en, this message translates to:
  /// **'Verified: {verified} of {total}'**
  String ogStep2Counts(int verified, int total);

  /// The Safety Officer's three-step plan review guide.
  ///
  /// In en, this message translates to:
  /// **'Marked wrong: {n}'**
  String ogWrong(int n);

  /// The Safety Officer's three-step plan review guide.
  ///
  /// In en, this message translates to:
  /// **'Check one by one'**
  String get ogCheckOne;

  /// The Safety Officer's three-step plan review guide.
  ///
  /// In en, this message translates to:
  /// **'Look again at those marked wrong'**
  String get ogLookAgain;

  /// The Safety Officer's three-step plan review guide.
  ///
  /// In en, this message translates to:
  /// **'Every item is verified.'**
  String get ogStep2Done;

  /// The Safety Officer's three-step plan review guide.
  ///
  /// In en, this message translates to:
  /// **'Add the items first (step 1).'**
  String get ogStep2None;

  /// Safety Officer decisions on advisory notes, and long jobs (2026-12-17).
  ///
  /// In en, this message translates to:
  /// **'Advisory notes: decide these first ({n})'**
  String onTitle(int n);

  /// Safety Officer decisions on advisory notes, and long jobs (2026-12-17).
  ///
  /// In en, this message translates to:
  /// **'These were noticed while the documents were read. Write your decision on each one, then verify the items.'**
  String get onBody;

  /// Safety Officer decisions on advisory notes, and long jobs (2026-12-17).
  ///
  /// In en, this message translates to:
  /// **'Decide the notes'**
  String get onDecide;

  /// Safety Officer decisions on advisory notes, and long jobs (2026-12-17).
  ///
  /// In en, this message translates to:
  /// **'Every advisory note has a decision.'**
  String get onAllDone;

  /// Safety Officer decisions on advisory notes, and long jobs (2026-12-17).
  ///
  /// In en, this message translates to:
  /// **'Decide the advisory notes above first ({n} left).'**
  String onVerifyWait(int n);

  /// Safety Officer decisions on advisory notes, and long jobs (2026-12-17).
  ///
  /// In en, this message translates to:
  /// **'Your decision'**
  String get onPageTitle;

  /// Safety Officer decisions on advisory notes, and long jobs (2026-12-17).
  ///
  /// In en, this message translates to:
  /// **'Write your decision'**
  String get onWriteLabel;

  /// Safety Officer decisions on advisory notes, and long jobs (2026-12-17).
  ///
  /// In en, this message translates to:
  /// **'What you decided, and why. Your name and the time are saved with it.'**
  String get onWriteHint;

  /// Safety Officer decisions on advisory notes, and long jobs (2026-12-17).
  ///
  /// In en, this message translates to:
  /// **'Save my decision'**
  String get onSave;

  /// Safety Officer decisions on advisory notes, and long jobs (2026-12-17).
  ///
  /// In en, this message translates to:
  /// **'Decide later'**
  String get onLater;

  /// Safety Officer decisions on advisory notes, and long jobs (2026-12-17).
  ///
  /// In en, this message translates to:
  /// **'Keep this work stopped until the plan is corrected'**
  String get onStopWork;

  /// Safety Officer decisions on advisory notes, and long jobs (2026-12-17).
  ///
  /// In en, this message translates to:
  /// **'Decision: {text}'**
  String onDecided(String text);

  /// Safety Officer decisions on advisory notes, and long jobs (2026-12-17).
  ///
  /// In en, this message translates to:
  /// **'Decided by {name}'**
  String onDecidedBy(String name);

  /// Safety Officer decisions on advisory notes, and long jobs (2026-12-17).
  ///
  /// In en, this message translates to:
  /// **'decided'**
  String get onDecidedBadge;

  /// Safety Officer decisions on advisory notes, and long jobs (2026-12-17).
  ///
  /// In en, this message translates to:
  /// **'The Safety Officer writes the decision on this note.'**
  String get onForOfficer;

  /// Safety Officer decisions on advisory notes, and long jobs (2026-12-17).
  ///
  /// In en, this message translates to:
  /// **'Working on it. A large plan can take a few minutes — keep this page open.'**
  String get onWorking;

  /// Safety Officer decisions on advisory notes, and long jobs (2026-12-17).
  ///
  /// In en, this message translates to:
  /// **' {n} advisory note(s) went with it for their decision.'**
  String onNotesGo(int n);

  /// Safety Officer decisions on advisory notes, and long jobs (2026-12-17).
  ///
  /// In en, this message translates to:
  /// **' {n} item(s) went with it for the Safety Officer to place.'**
  String onLeftGo(int n);

  /// Safety Officer decisions on advisory notes, and long jobs (2026-12-17).
  ///
  /// In en, this message translates to:
  /// **'{n} advisory note(s) need your decision first'**
  String onDashNotes(int n);

  /// Safety Officer decisions on advisory notes, and long jobs (2026-12-17).
  ///
  /// In en, this message translates to:
  /// **'This is taking longer than usual and is still being worked on. Wait a few minutes, then open this page again.'**
  String get errorStillWorking;

  /// Safety Officer decisions on advisory notes, and long jobs (2026-12-17).
  ///
  /// In en, this message translates to:
  /// **'decided'**
  String get planResolutionDecided;

  /// The Safety Officer's three-step plan review guide.
  ///
  /// In en, this message translates to:
  /// **'Send it to the Site Manager'**
  String get ogStep3;

  /// The Safety Officer's three-step plan review guide.
  ///
  /// In en, this message translates to:
  /// **'Finish step 2 first.'**
  String get ogStep3Wait;

  /// The Safety Officer's three-step plan review guide.
  ///
  /// In en, this message translates to:
  /// **'This plan changes one that is already published. First say what it affects.'**
  String get ogImpactFirst;

  /// The Safety Officer's three-step plan review guide.
  ///
  /// In en, this message translates to:
  /// **'Confirm and send to the Site Manager'**
  String get ogSend;

  /// The Safety Officer's three-step plan review guide.
  ///
  /// In en, this message translates to:
  /// **'Sent to the Site Manager'**
  String get ogSentTitle;

  /// The Safety Officer's three-step plan review guide.
  ///
  /// In en, this message translates to:
  /// **'Your review is finished. The Site Manager can now publish the plan to the site.'**
  String get ogSentBody;

  /// The Safety Officer's three-step plan review guide.
  ///
  /// In en, this message translates to:
  /// **'Send without some items?'**
  String get ogLeftOutTitle;

  /// The Safety Officer's three-step plan review guide.
  ///
  /// In en, this message translates to:
  /// **'Items never added to the plan: {n}. The crew will not see them.'**
  String ogLeftOutBody(int n);

  /// The Safety Officer's three-step plan review guide.
  ///
  /// In en, this message translates to:
  /// **'Send without them'**
  String get ogSendAnyway;

  /// The Safety Officer's three-step plan review guide.
  ///
  /// In en, this message translates to:
  /// **'Go back'**
  String get ogGoBack;

  /// The Safety Officer's three-step plan review guide.
  ///
  /// In en, this message translates to:
  /// **'With the Admin for corrections'**
  String get ogWithAdminTitle;

  /// The Safety Officer's three-step plan review guide.
  ///
  /// In en, this message translates to:
  /// **'You returned this plan. It comes back to you when the Admin sends it again.'**
  String get ogWithAdminBody;

  /// The Safety Officer's three-step plan review guide.
  ///
  /// In en, this message translates to:
  /// **'Continue the review now'**
  String get ogContinueNow;

  /// The Safety Officer's three-step plan review guide.
  ///
  /// In en, this message translates to:
  /// **'There is nothing to review yet.'**
  String get ogNothingYet;

  /// The Safety Officer's three-step plan review guide.
  ///
  /// In en, this message translates to:
  /// **'Could not load the items waiting to be added.'**
  String get ogLoadFailed;

  /// The Safety Officer's three-step plan review guide.
  ///
  /// In en, this message translates to:
  /// **'Where does this belong?'**
  String get ogPlaceTitle;

  /// The Safety Officer's three-step plan review guide.
  ///
  /// In en, this message translates to:
  /// **'Which one is the right site?'**
  String get ogWhichSite;

  /// The Safety Officer's three-step plan review guide.
  ///
  /// In en, this message translates to:
  /// **'The documents do not agree on the site. The ones you do not choose are left out.'**
  String get ogWhichSiteBody;

  /// The Safety Officer's three-step plan review guide.
  ///
  /// In en, this message translates to:
  /// **'The closest in the document come first'**
  String get ogNearest;

  /// The Safety Officer's three-step plan review guide.
  ///
  /// In en, this message translates to:
  /// **'Save and next'**
  String get ogSaveNext;

  /// The Safety Officer's three-step plan review guide.
  ///
  /// In en, this message translates to:
  /// **'Add it and next'**
  String get ogAddIt;

  /// The Safety Officer's three-step plan review guide.
  ///
  /// In en, this message translates to:
  /// **'Leave it out'**
  String get ogLeaveOut;

  /// The Safety Officer's three-step plan review guide.
  ///
  /// In en, this message translates to:
  /// **'Leave it out, with everything under it ({n})'**
  String ogLeaveOutWith(int n);

  /// The Safety Officer's three-step plan review guide.
  ///
  /// In en, this message translates to:
  /// **'Skip for now'**
  String get ogSkip;

  /// The Safety Officer's three-step plan review guide.
  ///
  /// In en, this message translates to:
  /// **'Change the wording'**
  String get ogChangeWords;

  /// The Safety Officer's three-step plan review guide.
  ///
  /// In en, this message translates to:
  /// **'If you change the wording, another Safety Officer must verify this item. You cannot verify your own change.'**
  String get ogChangeWordsNote;

  /// The Safety Officer's three-step plan review guide.
  ///
  /// In en, this message translates to:
  /// **'There is nothing to put this under yet. Skip it, or leave it out.'**
  String get ogNoPlaceYet;

  /// The Safety Officer's three-step plan review guide.
  ///
  /// In en, this message translates to:
  /// **'The Admin set this aside: {reason}'**
  String ogSetAside(String reason);

  /// The Safety Officer's three-step plan review guide.
  ///
  /// In en, this message translates to:
  /// **'Left: {n}'**
  String ogLeft(int n);

  /// The Safety Officer's three-step plan review guide.
  ///
  /// In en, this message translates to:
  /// **'That was the last one.'**
  String get ogFinished;

  /// The Safety Officer's three-step plan review guide.
  ///
  /// In en, this message translates to:
  /// **'You can go back to the plan now.'**
  String get ogFinishedBody;

  /// The Safety Officer's three-step plan review guide.
  ///
  /// In en, this message translates to:
  /// **'It is correct'**
  String get ogCorrect;

  /// Title of the one-at-a-time check in the plan review guide.
  ///
  /// In en, this message translates to:
  /// **'Is this correct?'**
  String get ogCheckTitle;

  /// The Safety Officer's three-step plan review guide.
  ///
  /// In en, this message translates to:
  /// **'Something is wrong'**
  String get ogSomethingWrong;

  /// The Safety Officer's three-step plan review guide.
  ///
  /// In en, this message translates to:
  /// **'Under: {path}'**
  String ogUnder(String path);

  /// The Safety Officer's three-step plan review guide.
  ///
  /// In en, this message translates to:
  /// **'Open the document'**
  String get ogOpenDoc;

  /// The Safety Officer's three-step plan review guide.
  ///
  /// In en, this message translates to:
  /// **'See every item ({n})'**
  String ogEveryItem(int n);

  /// The Safety Officer's three-step plan review guide.
  ///
  /// In en, this message translates to:
  /// **'Extraction details'**
  String get ogAiDetails;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'verified'**
  String get planItemStatusVerified;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'unverified'**
  String get planItemStatusUnverified;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'disputed'**
  String get planItemStatusDisputed;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'withdrawn'**
  String get planItemStatusWithdrawn;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'gap'**
  String get planIssueTypeGap;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'ambiguity'**
  String get planIssueTypeAmbiguity;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'conflict'**
  String get planIssueTypeConflict;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'clarifiedFromSource'**
  String get planResolutionClarified;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'correctedFromSource'**
  String get planResolutionCorrected;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'deferredToAmendment'**
  String get planResolutionDeferred;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'notApplicable'**
  String get planResolutionNotApplicable;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Extraction finished. Review the proposals below.'**
  String get axFinished;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Adopted.'**
  String get axAdopted;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Adopted {count} {section} proposals.'**
  String axAdoptedSection(int count, String section);

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **' {count} proposal(s) could not be adopted: {reason}'**
  String axSkippedNote(int count, String reason);

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'review them in Extraction review.'**
  String get axSkippedReview;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Adopted {count} eligible proposals and sent the package to the Safety Officer.{skipped}'**
  String axAdoptedSent(int count, String skipped);

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Adopted {count}. Not yet sent to the Safety Officer: {reason}'**
  String axAdoptedNotSent(int count, String reason);

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Adopted {adopted}. Not submitted: {remaining} proposal(s) still need a decision — {sites} duplicate site proposal(s) to resolve and {parents} item(s) needing a parent or rejection.'**
  String axAdoptedPartial(int adopted, int remaining, int sites, int parents);

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Several site proposals disagree. Adopt the correct site yourself (correct its fields from the Safety Plan if needed) and reject the others — bulk adoption will not choose for you.'**
  String get axMultipleSitesChoose;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'This version already has its site adopted. Reject this duplicate proposal instead of adopting it.'**
  String get axSiteAlreadyAdopted;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'AI extraction (Gemini)'**
  String get axTitle;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'AI extraction is not available right now.'**
  String get axUnavailable;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Project Gantt extraction'**
  String get axGanttTitle;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Review required'**
  String get axReviewRequired;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Gemini reads the uploaded programme into source-cited schedule proposals. These dates do not become operational work until the Site Manager reviews them.'**
  String get axGanttBody;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Could not load Gantt extraction.'**
  String get axGanttLoadError;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Loading the latest Gantt proposals…'**
  String get axGanttLoading;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'{count} schedule proposals · {findings} items need clarification'**
  String axGanttCounts(int count, int findings);

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Unnamed activity'**
  String get axUnnamedActivity;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'date unclear'**
  String get axDateUnclear;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'page {ref}'**
  String axPageRef(String ref);

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'{count} more proposals'**
  String axMoreProposals(int count);

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Extracting…'**
  String get axExtracting;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Extract Gantt'**
  String get axExtractGantt;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Safety Plan source'**
  String get axSafetyPlanSource;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'AHA assessment source'**
  String get axAhaSource;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Gantt programme source'**
  String get axGanttSource;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Safety documents'**
  String get axSafetyDocuments;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Manage approved plans, AHA assessments and project programmes.'**
  String get axSafetyDocumentsBody;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Documents uploaded'**
  String get axDocumentsUploaded;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Extracted proposals'**
  String get axExtractedProposals;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Items awaiting review'**
  String get axAwaitingReview;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'{count} proposals adopted into this draft.'**
  String axAdoptedIntoDraft(int count);

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'No document uploaded'**
  String get axNoDocument;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'{title} · revision {rev}'**
  String axLatestRevision(String title, int rev);

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, other{{count} revision(s) recorded}}'**
  String axRevisionsRecorded(int count);

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Proposals only'**
  String get axProposalsOnly;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'{count} to decide'**
  String axToDecide(int count);

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'switched off'**
  String get axSwitchedOff;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Gemini proposes work packages, activities, AHAs, hazards, controls and PPE with page citations. Check each against the cited page, then adopt, reject or defer it. Adopted items are unverified until the Safety Officer verifies them.'**
  String get axBody;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'AI extraction is switched off.'**
  String get axSwitchedOffBody;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Only adopted proposals enter verification. Deferred or unadopted proposals stay outside the Safety Officer review.'**
  String get axOnlyAdopted;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, other{{count} advisory note(s) from the AI: unclear readings, differences between the documents, or items the documents themselves mark as pending. They do not hold you back: the Safety Officer decides each one before verifying.}}'**
  String axAdvisoryNotes(int count);

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Adopt All Eligible ({count})'**
  String axAdoptAllEligible(int count);

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Extraction running…'**
  String get axRunning;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Start extraction'**
  String get axStart;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Run extraction again'**
  String get axRunAgain;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Last extraction failed'**
  String get axLastFailed;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Last extraction: {items} item and {findings} finding proposals'**
  String axLastRun(int items, int findings);

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Extraction running'**
  String get axRunningTitle;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Model: {model}'**
  String axModel(String model);

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Read: {titles}'**
  String axRead(String titles);

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Not read: {title} — {reason}'**
  String axNotRead(String title, String reason);

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, other{{count} answer(s) discarded as invalid (e.g. {example}).}}'**
  String axDiscarded(int count, String example);

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, other{{count} proposal(s) have issues to check.}}'**
  String axFlagged(int count);

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'No AHA document was uploaded: hazards and controls may be missing. Upload the AHA and run again.'**
  String get axNoAha;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'No Safety Plan document was uploaded.'**
  String get axNoSafetyPlan;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Too many results: only the first ones were kept. Transcribe the rest manually.'**
  String get axTruncated;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Safety Plan'**
  String get axPlanColumnTitle;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Project details, emergency information, work packages and site activities.'**
  String get axPlanColumnBody;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'AHA'**
  String get axAhaColumnTitle;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Activity hazard analyses, hazards and their controls.'**
  String get axAhaColumnBody;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Advisory notes'**
  String get axNotes;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'No notes'**
  String get axNoNotes;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'When extracted information becomes active'**
  String get axActiveTitle;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Adopting an item adds a source-cited, unverified draft item. Advisory notes never block; raising one creates a review issue the Safety Officer resolves. The Safety Officer must verify the items, and the reviewed version must be published before activities and their AHA, hazards and controls can guide schedules or video briefings.'**
  String get axActiveBody;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'{count} total'**
  String axTotal(int count);

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'{count} ready to adopt'**
  String axReady(int count);

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'{count} adopted'**
  String axAdoptedCount(int count);

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'{count} need parent review'**
  String axNeedParent(int count);

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'{count} wait for the site choice'**
  String axSiteBlocked(int count);

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Adoption progress'**
  String get axProgress;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'No {type} proposals in this extraction.'**
  String axNoTypeProposals(String type);

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'0 proposals'**
  String get axZeroProposals;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'{count} notes · the Safety Officer decides them'**
  String axNotesCount(int count);

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'{count} proposals · {undecided} to decide'**
  String axProposalsCount(int count, int undecided);

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Adopt all {count} eligible {type}'**
  String axAdoptAllType(int count, String type);

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Unclear reading'**
  String get axUnclear;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Documents differ'**
  String get axDiffer;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Marked pending in source'**
  String get axPending;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Note'**
  String get axNote;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Proposed by Gemini'**
  String get axProposedBy;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'raised as review issue'**
  String get axRaisedIssue;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'dismissed'**
  String get axDismissed;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'advisory note'**
  String get axAdvisory;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'adopted — unverified'**
  String get axAdoptedUnverified;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'rejected'**
  String get axRejectedBadge;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'deferred — still to decide'**
  String get axDeferredBadge;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'to decide'**
  String get axToDecideBadge;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Rejected: {reason}'**
  String axRejectedReason(String reason);

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Deferred: {reason}'**
  String axDeferredReason(String reason);

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Adopt'**
  String get axAdopt;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Correct & adopt'**
  String get axCorrectAdopt;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Reject'**
  String get axReject;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Defer'**
  String get axDefer;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Adopted. It now awaits the Safety Officer\'s verification.'**
  String get axAwaitsVerification;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'This proposal has no active parent to adopt under. Adopt or create its parent item first.'**
  String get axNoParent;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Defer this proposal'**
  String get axDeferTitle;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'What must be checked before deciding?'**
  String get axDeferLabel;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Deferred. It still needs a decision before submission.'**
  String get axDeferred;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Rejected.'**
  String get axRejected;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Reject this proposal'**
  String get axRejectTitle;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Reason (optional)'**
  String get axReasonOptional;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'e.g. not in the source, duplicate'**
  String get axRejectHint;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'activity or site-wide use'**
  String get axAhaParent;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'parent'**
  String get axParent;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Adopt: choose the {parent}'**
  String axAdoptChoose(String parent);

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Check against {citation}. Adopted items stay unverified until the Safety Officer verifies them.'**
  String axCheckAgainst(String citation);

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Control type (as classified in the source)'**
  String get axControlTypeLabel;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Source text (word for word from the page)'**
  String get axSourceText;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Where does this AHA apply?'**
  String get axWhereAha;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Which {parent} does it belong to?'**
  String axWhichParent(String parent);

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Site-wide — {title}'**
  String axSiteWide(String title);

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'No active parent is available. Create or adopt the required parent item before adopting this proposal.'**
  String get axNoActiveParent;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'{title} · page {ref}'**
  String aiCitationLabel(String title, String ref);

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Not word-for-word'**
  String get aiFlagNotVerbatim;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'AI classification'**
  String get aiFlagClassification;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Parent not identified'**
  String get aiFlagParentUnresolved;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Ambiguous'**
  String get aiFlagAmbiguity;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Missing information'**
  String get aiFlagMissing;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Conflicting source'**
  String get aiFlagConflict;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'ppe'**
  String get controlTypePpe;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'procedure'**
  String get controlTypeProcedure;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'training'**
  String get controlTypeTraining;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'inspection'**
  String get controlTypeInspection;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'permit'**
  String get controlTypePermit;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'engineering'**
  String get controlTypeEngineering;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'other'**
  String get controlTypeOther;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Change scheduled work'**
  String get sdChangeTitle;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Schedule {count} activities'**
  String sdScheduleN(int count);

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Schedule work'**
  String get sdScheduleWork;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Activities (select all work for this week)'**
  String get sdActivities;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Blocked activities cannot be scheduled as normal work. Only an urgent make-safe record is possible, and it never authorises normal work.'**
  String get sdBlockedNote;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Type of entry'**
  String get sdEntryType;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Normal work'**
  String get sdNormal;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Only for activities that are not blocked'**
  String get sdNormalSub;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Urgent make-safe'**
  String get sdMakeSafe;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'One day, with a reason. Never authorises normal work; the Safety Officer reviews it.'**
  String get sdMakeSafeSub;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Urgent make-safe records are created one activity at a time. Select one activity to continue.'**
  String get sdOneActivity;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Urgent make-safe records can be for one date only. Remove extra dates to continue.'**
  String get sdOneDate;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Work date (one only)'**
  String get sdWorkDateOne;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Work dates'**
  String get sdWorkDates;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Choose one or more dates in this work week. Selected dates will apply to every activity above.'**
  String get sdChooseDates;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Selected week: {start} – {end}'**
  String sdSelectedWeek(String start, String end);

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Only today remains in this selected week. Close this form and choose the next week from the Work Schedule calendar to plan ahead.'**
  String get sdOnlyToday;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'This selected week has no future work dates. Choose a future week from the Work Schedule calendar.'**
  String get sdNoFutureDates;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Select at least one date from the calendar.'**
  String get sdSelectDate;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Foreman (assign before issuing the week)'**
  String get sdForeman;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'No active Foremen are assigned to this site yet. You can save this activity as a draft; assign a site Foreman before issuing the week.'**
  String get sdNoForemen;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'You can save this activity as a draft. Assign a Foreman before issuing the week.'**
  String get sdAssignForeman;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Crew'**
  String get sdCrew;

  /// Schedule dialog: crew follows the chosen Foreman; no manual crew picking while planning.
  ///
  /// In en, this message translates to:
  /// **'The Foreman\'s crew is added automatically. Adjust it on the activity afterwards if needed.'**
  String get sdCrewAuto;

  /// Foreman action confirming/adjusting his entry's crew.
  ///
  /// In en, this message translates to:
  /// **'Confirm crew'**
  String get wpConfirmCrew;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Why this make-safe work is urgent'**
  String get sdUrgentReason;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Reason for the change (the week is issued)'**
  String get sdChangeReason;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Save change'**
  String get sdSaveChange;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Schedule'**
  String get sdSchedule;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Review the make-safe record'**
  String get sdReviewTitle;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Your review is recorded. It authorises nothing: it does not make this normal work and does not resume any Stop Work.'**
  String get sdReviewNote;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Outcome'**
  String get sdOutcome;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Acknowledged'**
  String get sdAcknowledged;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Concern raised'**
  String get sdConcern;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Note'**
  String get sdNote;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Record review'**
  String get sdRecordReview;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Safety review not required (past week or not scheduled)'**
  String get reviewNotApplicable;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Safety review complete'**
  String get reviewStatusReviewed;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Safety review reopened — content changed'**
  String get reviewStatusReopened;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Awaiting safety review'**
  String get reviewStatusPending;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Not covered by the approved plan'**
  String get findingPlanCoverage;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Schedule issue'**
  String get findingSchedule;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Other operational'**
  String get findingOtherOperational;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'No approved video'**
  String get findingVideoMissing;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Video outdated'**
  String get findingVideoOutdated;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Video unsuitable'**
  String get findingVideoUnsuitable;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Language missing'**
  String get findingLanguageMissing;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Other content'**
  String get findingOtherContent;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Safety review'**
  String get srTitle;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Could not load the review.'**
  String get srLoadError;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Week of {date}'**
  String srWeekOf(String date);

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Review again'**
  String get srReviewAgain;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Record review'**
  String get srRecordReview;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Raise a finding'**
  String get srRaiseFinding;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Findings'**
  String get srFindings;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'No findings.'**
  String get srNoFindings;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'A displayed clearance condition: a normal entry is shown as not cleared until reviewed with no open blocking finding. It does not stop work in the field.'**
  String get srClearanceBody;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'The schedule switch-over to the current baseline must complete before review.'**
  String get srSwitchOver;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Reopened by: {reasons}'**
  String srReopenedBy(String reasons);

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'activity changed (plan)'**
  String get srActivityChanged;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'safety content changed'**
  String get srContentChanged;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Confirmed video v{ver} ({languages})'**
  String srConfirmedVideo(String ver, String languages);

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **' — STALE: the video changed; confirm again'**
  String get srStale;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'In-person briefing route: {reason}'**
  String srInPersonRoute(String reason);

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Review note: {note}'**
  String srReviewNote(String note);

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Blocking'**
  String get srBlocking;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Advisory'**
  String get srAdvisory;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Open'**
  String get srOpen;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Closed'**
  String get srClosed;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Site Manager responds'**
  String get srSmResponds;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Admin responds (content)'**
  String get srAdminResponds;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Closed: {note}'**
  String srClosedNote(String note);

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Respond to the finding'**
  String get srRespondTitle;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'What was done'**
  String get srWhatDone;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Send'**
  String get srSend;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Response sent. The Safety Officer closes it.'**
  String get srResponseSent;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Respond'**
  String get srRespond;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Close the finding'**
  String get srCloseTitle;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Closing note'**
  String get srClosingNote;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get srClose;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Finding closed.'**
  String get srFindingClosed;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Review recorded.'**
  String get srReviewRecorded;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Finding raised.'**
  String get srFindingRaised;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Record the safety review'**
  String get srRecordTitle;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Confirm which APPROVED learning content applies. This never approves or changes a video.'**
  String get srConfirmBody;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Learning content'**
  String get srLearningContent;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Approved video: {title} (v{ver})'**
  String srApprovedVideo(String title, String ver);

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'In-person briefing route'**
  String get srInPerson;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'No suitable approved video — give the reason'**
  String get srInPersonSub;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Languages it applies in'**
  String get srLanguages;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Why the in-person route'**
  String get srWhyInPerson;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Review note (Safety Officer only, optional)'**
  String get srNoteLabel;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'About'**
  String get srAbout;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'The work or its plan coverage'**
  String get srAboutWork;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'The Site Manager responds'**
  String get srAboutWorkSub;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'The learning content'**
  String get srAboutContent;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'The Admin responds (content only)'**
  String get srAboutContentSub;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Category'**
  String get srCategory;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Severity'**
  String get srSeverity;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Shown as not cleared until you close it'**
  String get srBlockingSub;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Never affects clearance'**
  String get srAdvisorySub;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Finding'**
  String get srFinding;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Raise'**
  String get srRaise;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Could not load the queue.'**
  String get srQueueError;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Nothing awaits your review.'**
  String get srNothingAwaits;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Confirmed video changed — confirm again'**
  String get srVideoChanged;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'{count} blocking'**
  String srBlockingCount(int count);

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'{count} responded — close?'**
  String srResponded(int count);

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'{site} · week of {date}'**
  String srSiteWeek(String site, String date);

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Choose a date in the work week'**
  String get wsPickWeek;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Work schedules are planned by Site Managers and followed by site crews. They are not part of the system administration role.'**
  String get wsNotForAdmin;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Work Schedule'**
  String get wsTitle;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'The work you are assigned to'**
  String get wsSubCrew;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Every site, read-only — and make-safe reviews'**
  String get wsSubOfficer;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Plan each site\'s week from its published baseline'**
  String get wsSubManager;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Site'**
  String get wsSite;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Previous week'**
  String get wsPrevWeek;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Week of {date}'**
  String wsWeekOf(String date);

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Next week'**
  String get wsNextWeek;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'The schedule could not be loaded.'**
  String get wsLoadError;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Weekly safety review'**
  String get wsWeeklyReview;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Urgent make-safe records'**
  String get wsMakeSafeRecords;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'No make-safe records.'**
  String get wsNoMakeSafe;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Site time zone: {zone} · today {today}'**
  String wsTimeZone(String zone, String today);

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'This week was planned against a superseded baseline'**
  String get wsSuperseded;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'The schedule switch-over has not completed'**
  String get wsSwitchPending;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'It cannot be issued or changed until the switch-over to baseline v{version} completes.'**
  String wsSwitchBody(String version);

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **' Last error: {error}'**
  String wsLastError(String error);

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Switch-over completed.'**
  String get wsSwitchDone;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Retry switch-over'**
  String get wsRetrySwitch;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Week opened.'**
  String get wsWeekOpened;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Open this week'**
  String get wsOpenWeek;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Nothing is scheduled for this week.'**
  String get wsNothingThisWeek;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Issued'**
  String get wsIssued;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Draft — not yet issued'**
  String get wsDraftWeek;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Baseline v{version}'**
  String wsBaselineV(String version);

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Schedule another activity'**
  String get wsScheduleAnother;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Schedule an activity'**
  String get wsScheduleOne;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Week issued.'**
  String get wsWeekIssued;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Issue the week'**
  String get wsIssueWeek;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'This week is still a draft'**
  String get wsStillDraft;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'The assigned crew will not see this work yet. Assign a Foreman and crew to every activity, then issue the week. JVA will prepare AHA text briefings for Safety Officer review.'**
  String get wsStillDraftBody;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Nothing is scheduled yet.'**
  String get wsNothingYet;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, other{{count} activity(ies) scheduled this week. Add another activity for this week as needed.}}'**
  String wsScheduledCount(int count);

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Existing project Gantt'**
  String get wsGanttTitle;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'A newer Gantt revision has been uploaded. Extract that revision before importing. '**
  String get wsGanttStale;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Accept all eligible dated Gantt activities at once. '**
  String get wsGanttAccept;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Only activities with a verified AHA and no open safety block are added. Assign the actual Foreman and crew before issuing.'**
  String get wsGanttRule;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'{count} Gantt entries'**
  String wsGanttEntries(int count);

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'{count} unclear entries'**
  String wsUnclearEntries(int count);

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Gantt needs review · page {ref} · {description}'**
  String wsGanttNeedsReview(String ref, String description);

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Unclear source row'**
  String get wsUnclearRow;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Removed from the revised Gantt: {activity} · review any future operational schedule entries.'**
  String wsRemoved(String activity);

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Unnamed activity'**
  String get wsUnnamedActivity;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Accept Gantt Schedule'**
  String get wsAcceptGantt;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Imported {created} draft schedule entries. {unresolved} need an AHA match; {blocked} need safety review. Assign a Foreman before issuing.'**
  String wsImported(int created, int unresolved, int blocked);

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Unnamed Gantt activity'**
  String get wsUnnamedGantt;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'dates need review'**
  String get wsDatesReview;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **' · added in this Gantt revision'**
  String get wsAdded;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **' · Gantt dates changed; review issued work weeks'**
  String get wsDatesChanged;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Gantt page {ref}'**
  String wsGanttPage(String ref);

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **' · no exact published AHA activity match'**
  String get wsNoMatch;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **' · multiple baseline matches; resolve manually'**
  String get wsMultiMatch;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **' · safety clearance incomplete'**
  String get wsClearanceIncomplete;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **' · already scheduled this week'**
  String get wsAlreadyScheduled;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Activities for this week'**
  String get wsActivitiesTitle;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'No published Safety Plan baseline for this site.'**
  String get wsNoBaseline;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Published baseline v{version}. Status applies to the selected week beginning {date}. Schedule any remaining work.'**
  String wsBaselineStatus(String version, String date);

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'No active activities are in this baseline. Check that the Safety Officer-verified activities were published.'**
  String get wsNoActivities;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Untitled activity'**
  String get wsUntitled;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Trade: {trade}'**
  String wsTrade(String trade);

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Scheduled this week'**
  String get wsScheduledThisWeek;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Not scheduled this week'**
  String get wsNotScheduledThisWeek;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Blocked'**
  String get wsBlocked;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Scheduled'**
  String get wsScheduled;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Not scheduled'**
  String get wsNotScheduled;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Urgent make-safe · awaiting Safety Officer review'**
  String get wsMakeSafeAwaiting;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Urgent make-safe · reviewed ({outcome})'**
  String wsMakeSafeReviewed(String outcome);

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Cleared for work'**
  String get wsCleared;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Not cleared'**
  String get wsNotCleared;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Foreman assignment needed'**
  String get wsForemanNeeded;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, other{{count} briefing(s) outstanding}}'**
  String wsBriefingsOutstanding(int count);

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, other{{count} blocking finding(s)}}'**
  String wsBlockingFindings(int count);

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Foreman: assign before issuing'**
  String get wsForemanAssign;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Foreman: {name}'**
  String wsForeman(String name);

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Crew: {names}'**
  String wsCrew(String names);

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'PPE: {items}'**
  String wsPpe(String items);

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Hazard: {text}'**
  String wsHazard(String text);

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Control: {text}'**
  String wsControl(String text);

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Briefing still needed: {names}'**
  String wsBriefingNeeded(String names);

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Make-safe reason: {reason}'**
  String wsMakeSafeReason(String reason);

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Cancelled: {reason}'**
  String wsCancelled(String reason);

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Safety review'**
  String get wsSafetyReview;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Change'**
  String get wsChange;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Move up'**
  String get wsMoveUp;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Move down'**
  String get wsMoveDown;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Cancel this work'**
  String get wsCancelWork;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Reason'**
  String get wsReason;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Cancelled.'**
  String get wsCancelledDone;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get wsCancel;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Awaiting your review'**
  String get wsAwaitingYourReview;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Reviewed ({outcome})'**
  String wsReviewedOutcome(String outcome);

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Review recorded.'**
  String get wsReviewRecorded;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Review'**
  String get wsReview;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Make-safe recorded.'**
  String get wsMakeSafeRecorded;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Scheduled {count} activities.'**
  String wsScheduledN(int count);

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Scheduled.'**
  String get wsScheduledDone;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Scheduled {done} of {total} activities. The next activity failed: {error}'**
  String wsPartial(int done, int total, String error);

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Changed.'**
  String get wsChanged;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Reorder issued work'**
  String get wsReorderTitle;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Reason for the change'**
  String get wsReorderReason;

  /// Phase 3c: Safety Plans and schedules.
  ///
  /// In en, this message translates to:
  /// **'Order changed.'**
  String get wsOrderChanged;

  /// Phase 3c: Man-hours, alerts and risk assessments.
  ///
  /// In en, this message translates to:
  /// **'Low'**
  String get alertSeverityLow;

  /// Phase 3c: Man-hours, alerts and risk assessments.
  ///
  /// In en, this message translates to:
  /// **'Medium'**
  String get alertSeverityMedium;

  /// Phase 3c: Man-hours, alerts and risk assessments.
  ///
  /// In en, this message translates to:
  /// **'High'**
  String get alertSeverityHigh;

  /// Phase 3c: Man-hours, alerts and risk assessments.
  ///
  /// In en, this message translates to:
  /// **'Critical'**
  String get alertSeverityCritical;

  /// Phase 3c: Man-hours, alerts and risk assessments.
  ///
  /// In en, this message translates to:
  /// **'Good to know'**
  String get alertSeverityHintLow;

  /// Phase 3c: Man-hours, alerts and risk assessments.
  ///
  /// In en, this message translates to:
  /// **'Take care today'**
  String get alertSeverityHintMedium;

  /// Phase 3c: Man-hours, alerts and risk assessments.
  ///
  /// In en, this message translates to:
  /// **'Act on it now'**
  String get alertSeverityHintHigh;

  /// Phase 3c: Man-hours, alerts and risk assessments.
  ///
  /// In en, this message translates to:
  /// **'Stop and act immediately'**
  String get alertSeverityHintCritical;

  /// Phase 3c: Man-hours, alerts and risk assessments.
  ///
  /// In en, this message translates to:
  /// **'Active'**
  String get alertStatusActive;

  /// Phase 3c: Man-hours, alerts and risk assessments.
  ///
  /// In en, this message translates to:
  /// **'Acknowledged'**
  String get alertStatusAcknowledged;

  /// Phase 3c: Man-hours, alerts and risk assessments.
  ///
  /// In en, this message translates to:
  /// **'Resolved'**
  String get alertStatusResolved;

  /// Phase 3c: Man-hours, alerts and risk assessments.
  ///
  /// In en, this message translates to:
  /// **'Safety'**
  String get alertCategorySafety;

  /// Phase 3c: Man-hours, alerts and risk assessments.
  ///
  /// In en, this message translates to:
  /// **'Equipment'**
  String get alertCategoryEquipment;

  /// Phase 3c: Man-hours, alerts and risk assessments.
  ///
  /// In en, this message translates to:
  /// **'Environment'**
  String get alertCategoryEnvironment;

  /// Phase 3c: Man-hours, alerts and risk assessments.
  ///
  /// In en, this message translates to:
  /// **'Weather'**
  String get alertCategoryWeather;

  /// Phase 3c: Man-hours, alerts and risk assessments.
  ///
  /// In en, this message translates to:
  /// **'Site'**
  String get alertCategorySite;

  /// Phase 3c: Man-hours, alerts and risk assessments.
  ///
  /// In en, this message translates to:
  /// **'Other'**
  String get alertCategoryOther;

  /// Phase 3c: Man-hours, alerts and risk assessments.
  ///
  /// In en, this message translates to:
  /// **'You are not assigned to a site yet, so there is nowhere to send an alert. Ask your Site Manager to add you to a site.'**
  String get alNoSite;

  /// Phase 3c: Man-hours, alerts and risk assessments.
  ///
  /// In en, this message translates to:
  /// **'Safety Alerts are available once your account has an organization.'**
  String get alNoOrganization;

  /// Phase 3c: Man-hours, alerts and risk assessments.
  ///
  /// In en, this message translates to:
  /// **'New Alert'**
  String get alNew;

  /// Phase 3c: Man-hours, alerts and risk assessments.
  ///
  /// In en, this message translates to:
  /// **'Safety Alerts'**
  String get alTitle;

  /// Phase 3c: Man-hours, alerts and risk assessments.
  ///
  /// In en, this message translates to:
  /// **'{count} across every site'**
  String alCountAll(int count);

  /// Phase 3c: Man-hours, alerts and risk assessments.
  ///
  /// In en, this message translates to:
  /// **'{count} for your site(s)'**
  String alCountMine(int count);

  /// Phase 3c: Man-hours, alerts and risk assessments.
  ///
  /// In en, this message translates to:
  /// **'{count} {status}'**
  String alStatusCount(int count, String status);

  /// Phase 3c: Man-hours, alerts and risk assessments.
  ///
  /// In en, this message translates to:
  /// **'No safety alerts to show.'**
  String get alNone;

  /// Phase 3c: Man-hours, alerts and risk assessments.
  ///
  /// In en, this message translates to:
  /// **'Status'**
  String get alStatus;

  /// Phase 3c: Man-hours, alerts and risk assessments.
  ///
  /// In en, this message translates to:
  /// **'All'**
  String get alAll;

  /// Phase 3c: Man-hours, alerts and risk assessments.
  ///
  /// In en, this message translates to:
  /// **'Severity'**
  String get alSeverity;

  /// Phase 3c: Man-hours, alerts and risk assessments.
  ///
  /// In en, this message translates to:
  /// **'Reported {date}'**
  String alReported(String date);

  /// Phase 3c: Man-hours, alerts and risk assessments.
  ///
  /// In en, this message translates to:
  /// **'recently'**
  String get alRecently;

  /// Phase 3c: Man-hours, alerts and risk assessments.
  ///
  /// In en, this message translates to:
  /// **'Acknowledge'**
  String get alAcknowledge;

  /// Phase 3c: Man-hours, alerts and risk assessments.
  ///
  /// In en, this message translates to:
  /// **'Resolve'**
  String get alResolve;

  /// Phase 3c: Man-hours, alerts and risk assessments.
  ///
  /// In en, this message translates to:
  /// **'Safety Alert'**
  String get alFormTitle;

  /// Phase 3c: Man-hours, alerts and risk assessments.
  ///
  /// In en, this message translates to:
  /// **'New Safety Alert'**
  String get alFormNew;

  /// Phase 3c: Man-hours, alerts and risk assessments.
  ///
  /// In en, this message translates to:
  /// **'Choose the site you are at.'**
  String get alChooseSite;

  /// Phase 3c: Man-hours, alerts and risk assessments.
  ///
  /// In en, this message translates to:
  /// **'Everyone at {site} will see this alert.'**
  String alEveryoneAt(String site);

  /// Phase 3c: Man-hours, alerts and risk assessments.
  ///
  /// In en, this message translates to:
  /// **'Where'**
  String get alWhere;

  /// Phase 3c: Man-hours, alerts and risk assessments.
  ///
  /// In en, this message translates to:
  /// **'What\'s happening'**
  String get alWhat;

  /// Phase 3c: Man-hours, alerts and risk assessments.
  ///
  /// In en, this message translates to:
  /// **'Title'**
  String get alTitleField;

  /// Phase 3c: Man-hours, alerts and risk assessments.
  ///
  /// In en, this message translates to:
  /// **'e.g. Strong winds this afternoon'**
  String get alTitleHint;

  /// Phase 3c: Man-hours, alerts and risk assessments.
  ///
  /// In en, this message translates to:
  /// **'Description'**
  String get alDescription;

  /// Phase 3c: Man-hours, alerts and risk assessments.
  ///
  /// In en, this message translates to:
  /// **'What should people know or do?'**
  String get alDescriptionHint;

  /// Phase 3c: Man-hours, alerts and risk assessments.
  ///
  /// In en, this message translates to:
  /// **'How serious is it?'**
  String get alHowSerious;

  /// Phase 3c: Man-hours, alerts and risk assessments.
  ///
  /// In en, this message translates to:
  /// **'Type'**
  String get alType;

  /// Phase 3c: Man-hours, alerts and risk assessments.
  ///
  /// In en, this message translates to:
  /// **'Send Alert'**
  String get alSend;

  /// Phase 3c: Man-hours, alerts and risk assessments.
  ///
  /// In en, this message translates to:
  /// **'Your site'**
  String get siteSelectLabel;

  /// Phase 3c: Man-hours, alerts and risk assessments.
  ///
  /// In en, this message translates to:
  /// **'Search sites by name, code or location'**
  String get siteSelectSearch;

  /// Phase 3c: Man-hours, alerts and risk assessments.
  ///
  /// In en, this message translates to:
  /// **'Organization'**
  String get orgScopeLabel;

  /// Phase 3c: Man-hours, alerts and risk assessments.
  ///
  /// In en, this message translates to:
  /// **'Search organizations'**
  String get orgScopeSearch;

  /// Phase 3c: Man-hours, alerts and risk assessments.
  ///
  /// In en, this message translates to:
  /// **'Mark {month} as reported?'**
  String mhMarkTitle(String month);

  /// Phase 3c: Man-hours, alerts and risk assessments.
  ///
  /// In en, this message translates to:
  /// **'Confirms the man-hours for this month have been sent to the Safety Office. Your name and today\'s date are recorded.'**
  String get mhMarkBody;

  /// Phase 3c: Man-hours, alerts and risk assessments.
  ///
  /// In en, this message translates to:
  /// **'Mark reported'**
  String get mhMarkReported;

  /// Phase 3c: Man-hours, alerts and risk assessments.
  ///
  /// In en, this message translates to:
  /// **'Man-hours are entered by Foremen and Site Managers.'**
  String get mhNotYourRole;

  /// Phase 3c: Man-hours, alerts and risk assessments.
  ///
  /// In en, this message translates to:
  /// **'Monthly Man-Hours'**
  String get mhTitle;

  /// Phase 3c: Man-hours, alerts and risk assessments.
  ///
  /// In en, this message translates to:
  /// **'Safety Plan 8a: hours worked per site, reported to the Safety Office by the 25th of the following month.'**
  String get mhSubtitle;

  /// Phase 3c: Man-hours, alerts and risk assessments.
  ///
  /// In en, this message translates to:
  /// **'{entered} of {total} sites entered'**
  String mhSitesEntered(int entered, int total);

  /// Phase 3c: Man-hours, alerts and risk assessments.
  ///
  /// In en, this message translates to:
  /// **'{hours} hours'**
  String mhHours(String hours);

  /// Phase 3c: Man-hours, alerts and risk assessments.
  ///
  /// In en, this message translates to:
  /// **'Mark as reported to the Safety Office'**
  String get mhMarkAction;

  /// Phase 3c: Man-hours, alerts and risk assessments.
  ///
  /// In en, this message translates to:
  /// **'No sites to show.'**
  String get mhNoSites;

  /// Phase 3c: Man-hours, alerts and risk assessments.
  ///
  /// In en, this message translates to:
  /// **'Reported to the Safety Office'**
  String get mhReported;

  /// Phase 3c: Man-hours, alerts and risk assessments.
  ///
  /// In en, this message translates to:
  /// **' by {name}'**
  String mhReportedBy(String name);

  /// Phase 3c: Man-hours, alerts and risk assessments.
  ///
  /// In en, this message translates to:
  /// **' on {date}'**
  String mhReportedOn(String date);

  /// Phase 3c: Man-hours, alerts and risk assessments.
  ///
  /// In en, this message translates to:
  /// **'{sites, plural, =1{ - {hours} hours, 1 site.} other{ - {hours} hours, {sites} sites.}}'**
  String mhReportedTotals(int sites, String hours);

  /// Phase 3c: Man-hours, alerts and risk assessments.
  ///
  /// In en, this message translates to:
  /// **'OVERDUE - was due {date}. Enter every site and send it to the Safety Office.'**
  String mhOverdue(String date);

  /// Phase 3c: Man-hours, alerts and risk assessments.
  ///
  /// In en, this message translates to:
  /// **'Due {date} - not yet reported to the Safety Office.'**
  String mhDue(String date);

  /// Phase 3c: Man-hours, alerts and risk assessments.
  ///
  /// In en, this message translates to:
  /// **'{workerDays} worker-days present at {meetingDays} daily meetings × {perDay} h = {hours} h. Check it, then save.'**
  String mhSuggestion(
    int workerDays,
    int meetingDays,
    String perDay,
    String hours,
  );

  /// Phase 3c: Man-hours, alerts and risk assessments.
  ///
  /// In en, this message translates to:
  /// **'Enter the hours and the number of workers.'**
  String get mhEnterBoth;

  /// Phase 3c: Man-hours, alerts and risk assessments.
  ///
  /// In en, this message translates to:
  /// **'Saved.'**
  String get mhSaved;

  /// Phase 3c: Man-hours, alerts and risk assessments.
  ///
  /// In en, this message translates to:
  /// **'No signal - saved on this phone. It will be sent when the signal comes back.'**
  String get mhSavedOffline;

  /// Phase 3c: Man-hours, alerts and risk assessments.
  ///
  /// In en, this message translates to:
  /// **'Not entered'**
  String get mhNotEntered;

  /// Phase 3c: Man-hours, alerts and risk assessments.
  ///
  /// In en, this message translates to:
  /// **'Entered'**
  String get mhEntered;

  /// Phase 3c: Man-hours, alerts and risk assessments.
  ///
  /// In en, this message translates to:
  /// **'Incidents this month: {lostTime} lost-time, {recordable} recordable'**
  String mhIncidents(int lostTime, int recordable);

  /// Phase 3c: Man-hours, alerts and risk assessments.
  ///
  /// In en, this message translates to:
  /// **' · entered by {name}'**
  String mhEnteredBy(String name);

  /// Phase 3c: Man-hours, alerts and risk assessments.
  ///
  /// In en, this message translates to:
  /// **'Man-hours'**
  String get mhManHours;

  /// Phase 3c: Man-hours, alerts and risk assessments.
  ///
  /// In en, this message translates to:
  /// **'Workers'**
  String get mhWorkers;

  /// Phase 3c: Man-hours, alerts and risk assessments.
  ///
  /// In en, this message translates to:
  /// **'Hours/day'**
  String get mhHoursPerDay;

  /// Phase 3c: Man-hours, alerts and risk assessments.
  ///
  /// In en, this message translates to:
  /// **'Suggest from attendance'**
  String get mhSuggest;

  /// Phase 3c: Man-hours, alerts and risk assessments.
  ///
  /// In en, this message translates to:
  /// **'Notes (optional)'**
  String get mhNotes;

  /// Phase 3c: Man-hours, alerts and risk assessments.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get mhSave;

  /// Phase 3c: Man-hours, alerts and risk assessments.
  ///
  /// In en, this message translates to:
  /// **'Update'**
  String get mhUpdate;

  /// Phase 3c: Man-hours, alerts and risk assessments.
  ///
  /// In en, this message translates to:
  /// **'Draft — not yet accepted'**
  String get riskStatusDraft;

  /// Phase 3c: Man-hours, alerts and risk assessments.
  ///
  /// In en, this message translates to:
  /// **'Accepted — in use'**
  String get riskStatusAccepted;

  /// Phase 3c: Man-hours, alerts and risk assessments.
  ///
  /// In en, this message translates to:
  /// **'Replaced by a newer revision'**
  String get riskStatusSuperseded;

  /// Phase 3c: Man-hours, alerts and risk assessments.
  ///
  /// In en, this message translates to:
  /// **'Current Safety Plan requirements by project'**
  String get raRequirementsTitle;

  /// Phase 3c: Man-hours, alerts and risk assessments.
  ///
  /// In en, this message translates to:
  /// **'Refresh published Safety Plan requirements'**
  String get raRefresh;

  /// Phase 3c: Man-hours, alerts and risk assessments.
  ///
  /// In en, this message translates to:
  /// **'No published plan requirements'**
  String get raNoRequirements;

  /// Phase 3c: Man-hours, alerts and risk assessments.
  ///
  /// In en, this message translates to:
  /// **'Published AHAs, hazards and controls appear here separately for each project.'**
  String get raNoRequirementsBody;

  /// Phase 3c: Man-hours, alerts and risk assessments.
  ///
  /// In en, this message translates to:
  /// **'{sites, plural, =1{1 site} other{{sites} sites}} · {activities} activities'**
  String raProjectSummary(int sites, int activities);

  /// Phase 3c: Man-hours, alerts and risk assessments.
  ///
  /// In en, this message translates to:
  /// **'Safety Plan v{version} · {count} activities'**
  String raPlanVersion(String version, int count);

  /// Phase 3c: Man-hours, alerts and risk assessments.
  ///
  /// In en, this message translates to:
  /// **'No published Safety Plan baseline'**
  String get raNoBaseline;

  /// Phase 3c: Man-hours, alerts and risk assessments.
  ///
  /// In en, this message translates to:
  /// **'No published activities for this site.'**
  String get raNoActivities;

  /// Phase 3c: Man-hours, alerts and risk assessments.
  ///
  /// In en, this message translates to:
  /// **'Activity requirements'**
  String get raActivityRequirements;

  /// Phase 3c: Man-hours, alerts and risk assessments.
  ///
  /// In en, this message translates to:
  /// **'Required PPE'**
  String get raRequiredPpe;

  /// Phase 3c: Man-hours, alerts and risk assessments.
  ///
  /// In en, this message translates to:
  /// **'No AHA recorded for this activity.'**
  String get raNoAha;

  /// Phase 3c: Man-hours, alerts and risk assessments.
  ///
  /// In en, this message translates to:
  /// **'AHA (site-wide): {title}'**
  String raAhaSiteWide(String title);

  /// Phase 3c: Man-hours, alerts and risk assessments.
  ///
  /// In en, this message translates to:
  /// **'AHA: {title}'**
  String raAha(String title);

  /// Phase 3c: Man-hours, alerts and risk assessments.
  ///
  /// In en, this message translates to:
  /// **'Hazard: {description}'**
  String raHazard(String description);

  /// Phase 3c: Man-hours, alerts and risk assessments.
  ///
  /// In en, this message translates to:
  /// **'Risk rating: {rating}'**
  String raRiskRating(String rating);

  /// Phase 3c: Man-hours, alerts and risk assessments.
  ///
  /// In en, this message translates to:
  /// **'Control: {description}'**
  String raControl(String description);

  /// Phase 3c: Man-hours, alerts and risk assessments.
  ///
  /// In en, this message translates to:
  /// **'Type: {type}'**
  String raControlType(String type);

  /// Phase 3c: Man-hours, alerts and risk assessments.
  ///
  /// In en, this message translates to:
  /// **'No organization selected.'**
  String get raNoOrganization;

  /// Phase 3c: Man-hours, alerts and risk assessments.
  ///
  /// In en, this message translates to:
  /// **'Risk Assessments (AHA)'**
  String get raTitle;

  /// Phase 3c: Man-hours, alerts and risk assessments.
  ///
  /// In en, this message translates to:
  /// **'Earlier risk assessments, kept for the record. A site\'s AHA now comes from its adopted Safety Plan.'**
  String get raSubtitle;

  /// Phase 3c: Man-hours, alerts and risk assessments.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 draft} other{{count} drafts}}'**
  String raDrafts(int count);

  /// Phase 3c: Man-hours, alerts and risk assessments.
  ///
  /// In en, this message translates to:
  /// **'Open the Safety Plans'**
  String get raOpenSafetyPlans;

  /// Phase 3c: Man-hours, alerts and risk assessments.
  ///
  /// In en, this message translates to:
  /// **'Drafts — waiting to be accepted'**
  String get raDraftsSection;

  /// Phase 3c: Man-hours, alerts and risk assessments.
  ///
  /// In en, this message translates to:
  /// **'Hide archived standalone AHAs'**
  String get raHideArchived;

  /// Phase 3c: Man-hours, alerts and risk assessments.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Show 1 archived standalone AHA record} other{Show {count} archived standalone AHA records}}'**
  String raShowArchived(int count);

  /// Phase 3c: Man-hours, alerts and risk assessments.
  ///
  /// In en, this message translates to:
  /// **'These are historical records. Current AHAs are shown under the published Safety Plan above.'**
  String get raArchivedNote;

  /// Phase 3c: Man-hours, alerts and risk assessments.
  ///
  /// In en, this message translates to:
  /// **'Rev {revision}'**
  String raRev(int revision);

  /// Phase 3c: Man-hours, alerts and risk assessments.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 step} other{{count} steps}}'**
  String raSteps(int count);

  /// Phase 3c: Man-hours, alerts and risk assessments.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 hazard} other{{count} hazards}}'**
  String raHazards(int count);

  /// Phase 3c: Man-hours, alerts and risk assessments.
  ///
  /// In en, this message translates to:
  /// **'Accepted by {name} · {date}'**
  String raAcceptedBy(String name, String date);

  /// Phase 3c: Man-hours, alerts and risk assessments.
  ///
  /// In en, this message translates to:
  /// **'Prepared by {name}'**
  String raPreparedBy(String name);

  /// Phase 3c: Man-hours, alerts and risk assessments.
  ///
  /// In en, this message translates to:
  /// **'Prepared by {name} · {date}'**
  String raPreparedByOn(String name, String date);

  /// Phase 3c: Man-hours, alerts and risk assessments.
  ///
  /// In en, this message translates to:
  /// **'AHA Details'**
  String get raDetailsTitle;

  /// Phase 3c: Man-hours, alerts and risk assessments.
  ///
  /// In en, this message translates to:
  /// **'This risk assessment is no longer available.'**
  String get raNotAvailable;

  /// Phase 3c: Man-hours, alerts and risk assessments.
  ///
  /// In en, this message translates to:
  /// **'Activity Hazard Analysis'**
  String get raEyebrow;

  /// Phase 3c: Man-hours, alerts and risk assessments.
  ///
  /// In en, this message translates to:
  /// **'Revision {revision}'**
  String raRevision(int revision);

  /// Phase 3c: Man-hours, alerts and risk assessments.
  ///
  /// In en, this message translates to:
  /// **'Site: {name}'**
  String raSite(String name);

  /// Phase 3c: Man-hours, alerts and risk assessments.
  ///
  /// In en, this message translates to:
  /// **'Covers: all work at this site'**
  String get raCoversAll;

  /// Phase 3c: Man-hours, alerts and risk assessments.
  ///
  /// In en, this message translates to:
  /// **'Location: {location}'**
  String raLocation(String location);

  /// Phase 3c: Man-hours, alerts and risk assessments.
  ///
  /// In en, this message translates to:
  /// **'Contract No.: {number}'**
  String raContractNo(String number);

  /// Phase 3c: Man-hours, alerts and risk assessments.
  ///
  /// In en, this message translates to:
  /// **'Estimated start: {date}'**
  String raEstimatedStart(String date);

  /// Phase 3c: Man-hours, alerts and risk assessments.
  ///
  /// In en, this message translates to:
  /// **'Covers: {activities}'**
  String raCovers(String activities);

  /// Phase 3c: Man-hours, alerts and risk assessments.
  ///
  /// In en, this message translates to:
  /// **'an activity'**
  String get raAnActivity;

  /// Phase 3c: Man-hours, alerts and risk assessments.
  ///
  /// In en, this message translates to:
  /// **'Could not prepare the PDF. Try again.'**
  String get raPdfFailed;

  /// Phase 3c: Man-hours, alerts and risk assessments.
  ///
  /// In en, this message translates to:
  /// **'Principal steps'**
  String get raPrincipalSteps;

  /// Phase 3c: Man-hours, alerts and risk assessments.
  ///
  /// In en, this message translates to:
  /// **'Equipment to be used'**
  String get raEquipment;

  /// Phase 3c: Man-hours, alerts and risk assessments.
  ///
  /// In en, this message translates to:
  /// **'Inspection requirements'**
  String get raInspectionRequirements;

  /// Phase 3c: Man-hours, alerts and risk assessments.
  ///
  /// In en, this message translates to:
  /// **'Training requirements'**
  String get raTrainingRequirements;

  /// Phase 3c: Man-hours, alerts and risk assessments.
  ///
  /// In en, this message translates to:
  /// **'Prepared and accepted'**
  String get raPreparedAccepted;

  /// Phase 3c: Man-hours, alerts and risk assessments.
  ///
  /// In en, this message translates to:
  /// **'Not accepted yet'**
  String get raNotAccepted;

  /// Phase 3c: Man-hours, alerts and risk assessments.
  ///
  /// In en, this message translates to:
  /// **'Reviewed by COR: {name}'**
  String raReviewedByCor(String name);

  /// Phase 3c: Man-hours, alerts and risk assessments.
  ///
  /// In en, this message translates to:
  /// **'Hazards'**
  String get raHazardsLabel;

  /// Phase 3c: Man-hours, alerts and risk assessments.
  ///
  /// In en, this message translates to:
  /// **'Controls'**
  String get raControlsLabel;

  /// Phase 3c: Man-hours, alerts and risk assessments.
  ///
  /// In en, this message translates to:
  /// **'None listed yet'**
  String get raNoneListed;

  /// Phase 3c: sign-in, registration, account approval and settings.
  ///
  /// In en, this message translates to:
  /// **'Sign in to continue'**
  String get authSignInSubtitle;

  /// Phase 3c: sign-in, registration, account approval and settings.
  ///
  /// In en, this message translates to:
  /// **'Email'**
  String get authEmail;

  /// Phase 3c: sign-in, registration, account approval and settings.
  ///
  /// In en, this message translates to:
  /// **'Enter your email address.'**
  String get authEnterEmail;

  /// Phase 3c: sign-in, registration, account approval and settings.
  ///
  /// In en, this message translates to:
  /// **'Enter a valid email address.'**
  String get authInvalidEmail;

  /// Phase 3c: sign-in, registration, account approval and settings.
  ///
  /// In en, this message translates to:
  /// **'Password'**
  String get authPassword;

  /// Phase 3c: sign-in, registration, account approval and settings.
  ///
  /// In en, this message translates to:
  /// **'Show password'**
  String get authShowPassword;

  /// Phase 3c: sign-in, registration, account approval and settings.
  ///
  /// In en, this message translates to:
  /// **'Hide password'**
  String get authHidePassword;

  /// Phase 3c: sign-in, registration, account approval and settings.
  ///
  /// In en, this message translates to:
  /// **'Enter your password.'**
  String get authEnterPassword;

  /// Phase 3c: sign-in, registration, account approval and settings.
  ///
  /// In en, this message translates to:
  /// **'Sign in'**
  String get authSignIn;

  /// Phase 3c: sign-in, registration, account approval and settings.
  ///
  /// In en, this message translates to:
  /// **'Create account'**
  String get authCreateAccount;

  /// Phase 3c: sign-in, registration, account approval and settings.
  ///
  /// In en, this message translates to:
  /// **'Create your account'**
  String get authRegisterSubtitle;

  /// Phase 3c: sign-in, registration, account approval and settings.
  ///
  /// In en, this message translates to:
  /// **'Full name'**
  String get authFullName;

  /// Phase 3c: sign-in, registration, account approval and settings.
  ///
  /// In en, this message translates to:
  /// **'Enter your full name.'**
  String get authEnterFullName;

  /// Phase 3c: sign-in, registration, account approval and settings.
  ///
  /// In en, this message translates to:
  /// **'Phone number'**
  String get authPhone;

  /// Phase 3c: sign-in, registration, account approval and settings.
  ///
  /// In en, this message translates to:
  /// **'Enter your phone number.'**
  String get authEnterPhone;

  /// Phase 3c: sign-in, registration, account approval and settings.
  ///
  /// In en, this message translates to:
  /// **'Choose a password.'**
  String get authChoosePassword;

  /// Phase 3c: sign-in, registration, account approval and settings.
  ///
  /// In en, this message translates to:
  /// **'Use at least {min} characters.'**
  String authPasswordMin(int min);

  /// Phase 3c: sign-in, registration, account approval and settings.
  ///
  /// In en, this message translates to:
  /// **'Confirm password'**
  String get authConfirmPassword;

  /// Phase 3c: sign-in, registration, account approval and settings.
  ///
  /// In en, this message translates to:
  /// **'Passwords do not match.'**
  String get authPasswordsDiffer;

  /// Phase 3c: sign-in, registration, account approval and settings.
  ///
  /// In en, this message translates to:
  /// **'New accounts are reviewed and approved by an authorized ALMASAFETY user before you can access site data.'**
  String get authReviewNote;

  /// Phase 3c: sign-in, registration, account approval and settings.
  ///
  /// In en, this message translates to:
  /// **'Already have an account? Sign in'**
  String get authHaveAccount;

  /// Signing in with a 4-digit PIN.
  ///
  /// In en, this message translates to:
  /// **'4-digit PIN'**
  String get pinLabel;

  /// Signing in with a 4-digit PIN.
  ///
  /// In en, this message translates to:
  /// **'Choose a 4-digit PIN'**
  String get pinNewLabel;

  /// Signing in with a 4-digit PIN.
  ///
  /// In en, this message translates to:
  /// **'For quick sign-in on this device. Pick one you will remember, and tell nobody.'**
  String get pinNewHelp;

  /// Signing in with a 4-digit PIN.
  ///
  /// In en, this message translates to:
  /// **'Enter 4 digits.'**
  String get pinFourDigits;

  /// Signing in with a 4-digit PIN.
  ///
  /// In en, this message translates to:
  /// **'That PIN is too easy to guess. Choose another.'**
  String get pinTooEasy;

  /// Signing in with a 4-digit PIN.
  ///
  /// In en, this message translates to:
  /// **'Show PIN'**
  String get pinShow;

  /// Signing in with a 4-digit PIN.
  ///
  /// In en, this message translates to:
  /// **'Hide PIN'**
  String get pinHide;

  /// Signing in with a 4-digit PIN.
  ///
  /// In en, this message translates to:
  /// **'Tap your name'**
  String get pinWhoAreYou;

  /// Signing in with a 4-digit PIN.
  ///
  /// In en, this message translates to:
  /// **'{name}, enter your PIN'**
  String pinEnterFor(String name);

  /// Signing in with a 4-digit PIN.
  ///
  /// In en, this message translates to:
  /// **'Not you? Back to names'**
  String get pinNotYou;

  /// Signing in with a 4-digit PIN.
  ///
  /// In en, this message translates to:
  /// **'Use email and password'**
  String get pinUsePassword;

  /// Signing in with a 4-digit PIN.
  ///
  /// In en, this message translates to:
  /// **'Use my PIN'**
  String get pinUsePin;

  /// Signing in with a 4-digit PIN.
  ///
  /// In en, this message translates to:
  /// **'Sign in once here with your email and password. Next time you can use your 4-digit PIN.'**
  String get pinFirstTimeHint;

  /// Signing in with a 4-digit PIN.
  ///
  /// In en, this message translates to:
  /// **'That PIN is not right. Try again.'**
  String get pinWrong;

  /// Signing in with a 4-digit PIN.
  ///
  /// In en, this message translates to:
  /// **'Too many wrong PINs. Wait 15 minutes, or use your email and password.'**
  String get pinLocked;

  /// Signing in with a 4-digit PIN.
  ///
  /// In en, this message translates to:
  /// **'Use your email and password this time. After that, your PIN works here again.'**
  String get pinPasswordNeeded;

  /// Signing in with a 4-digit PIN.
  ///
  /// In en, this message translates to:
  /// **'No connection. Check your signal and try again.'**
  String get pinOffline;

  /// Signing in with a 4-digit PIN.
  ///
  /// In en, this message translates to:
  /// **'Remove {name} from this device'**
  String pinRemoveName(String name);

  /// Signing in with a 4-digit PIN.
  ///
  /// In en, this message translates to:
  /// **'Next time, {name} signs in here with email and password.'**
  String pinRemoveBody(String name);

  /// Signing in with a 4-digit PIN.
  ///
  /// In en, this message translates to:
  /// **'Remove'**
  String get pinRemove;

  /// Signing in with a 4-digit PIN.
  ///
  /// In en, this message translates to:
  /// **'Sign in with a 4-digit PIN next time'**
  String get pinPromptTitle;

  /// Signing in with a 4-digit PIN.
  ///
  /// In en, this message translates to:
  /// **'Choose my PIN'**
  String get pinChoose;

  /// Signing in with a 4-digit PIN.
  ///
  /// In en, this message translates to:
  /// **'My 4-digit PIN'**
  String get pinSettingsTitle;

  /// Signing in with a 4-digit PIN.
  ///
  /// In en, this message translates to:
  /// **'Choose or change it. Forgot it? Just choose a new one.'**
  String get pinSettingsBody;

  /// Signing in with a 4-digit PIN.
  ///
  /// In en, this message translates to:
  /// **'Enter your password once, so we know it is you.'**
  String get pinConfirmPassword;

  /// Signing in with a 4-digit PIN.
  ///
  /// In en, this message translates to:
  /// **'Your PIN is ready. Use it next time you sign in on this device.'**
  String get pinSaved;

  /// Workers without a phone, on their Foreman's device.
  ///
  /// In en, this message translates to:
  /// **'My crew on this device'**
  String get crewDeviceTitle;

  /// Workers without a phone, on their Foreman's device.
  ///
  /// In en, this message translates to:
  /// **'Workers without a phone tap their name and confirm with their own PIN.'**
  String get crewDeviceSubtitle;

  /// Workers without a phone, on their Foreman's device.
  ///
  /// In en, this message translates to:
  /// **'Nobody is in your crew here yet. Add them under Workers.'**
  String get crewDeviceEmpty;

  /// Workers without a phone, on their Foreman's device.
  ///
  /// In en, this message translates to:
  /// **'{done} of {total} are done for today'**
  String crewDeviceDone(int done, int total);

  /// Workers without a phone, on their Foreman's device.
  ///
  /// In en, this message translates to:
  /// **'Briefing confirmed'**
  String get crewBriefed;

  /// Workers without a phone, on their Foreman's device.
  ///
  /// In en, this message translates to:
  /// **'Briefing to confirm'**
  String get crewBriefingToConfirm;

  /// Workers without a phone, on their Foreman's device.
  ///
  /// In en, this message translates to:
  /// **'Pre-Start to do'**
  String get crewPreStartToDo;

  /// Workers without a phone, on their Foreman's device.
  ///
  /// In en, this message translates to:
  /// **'No PIN yet. Tap to choose one.'**
  String get crewNoPinYet;

  /// Workers without a phone, on their Foreman's device.
  ///
  /// In en, this message translates to:
  /// **'Forgot my PIN'**
  String get crewForgotPin;

  /// Workers without a phone, on their Foreman's device.
  ///
  /// In en, this message translates to:
  /// **'Too many wrong PINs. Wait 15 minutes and try again.'**
  String get crewPinLocked;

  /// Workers without a phone, on their Foreman's device.
  ///
  /// In en, this message translates to:
  /// **'Time is up. Press Done, then enter your PIN again.'**
  String get crewPinAgain;

  /// Workers without a phone, on their Foreman's device.
  ///
  /// In en, this message translates to:
  /// **'{name}, choose your PIN'**
  String crewChoosePinTitle(String name);

  /// Workers without a phone, on their Foreman's device.
  ///
  /// In en, this message translates to:
  /// **'Only once: sign in with your own email and password, so we know it is you. Nobody else is signed out.'**
  String get crewChoosePinBody;

  /// Workers without a phone, on their Foreman's device.
  ///
  /// In en, this message translates to:
  /// **'That did not work. Use the email and password of {name}.'**
  String crewSignInFailed(String name);

  /// Workers without a phone, on their Foreman's device.
  ///
  /// In en, this message translates to:
  /// **'This is your page. What you confirm here is saved in your name.'**
  String get crewMemberSubtitle;

  /// Workers without a phone, on their Foreman's device.
  ///
  /// In en, this message translates to:
  /// **'No crew briefing for you today.'**
  String get crewNoBriefing;

  /// Workers without a phone, on their Foreman's device.
  ///
  /// In en, this message translates to:
  /// **'Did your Foreman go through this with you? If not, read it first.'**
  String get crewBriefedByForeman;

  /// Workers without a phone, on their Foreman's device.
  ///
  /// In en, this message translates to:
  /// **'I was briefed. I\'m ready'**
  String get crewIAmReady;

  /// Workers without a phone, on their Foreman's device.
  ///
  /// In en, this message translates to:
  /// **'Read it'**
  String get crewReadIt;

  /// Workers without a phone, on their Foreman's device.
  ///
  /// In en, this message translates to:
  /// **'Something to report?'**
  String get crewReportHeading;

  /// Workers without a phone, on their Foreman's device.
  ///
  /// In en, this message translates to:
  /// **'Done. Next person'**
  String get crewDone;

  /// Workers without a phone, on their Foreman's device.
  ///
  /// In en, this message translates to:
  /// **'A worker is reporting'**
  String get crewReportTitle;

  /// Workers without a phone, on their Foreman's device.
  ///
  /// In en, this message translates to:
  /// **'They tap their name and enter their own PIN. You cannot report for them.'**
  String get crewReportBody;

  /// Workers without a phone, on their Foreman's device.
  ///
  /// In en, this message translates to:
  /// **'Your company\'s Safety Officer'**
  String get ownSafetyOfficerTitle;

  /// Workers without a phone, on their Foreman's device.
  ///
  /// In en, this message translates to:
  /// **'The person who shares this account with you. Both names are kept on the record. Leave empty if there is nobody.'**
  String get ownSafetyOfficerHint;

  /// Workers without a phone, on their Foreman's device.
  ///
  /// In en, this message translates to:
  /// **'Safety Officer: {name}'**
  String ownSafetyOfficerLine(String name);

  /// The Safety Officer who shares a Foreman account.
  ///
  /// In en, this message translates to:
  /// **'Add their name'**
  String get ownSafetyOfficerNone;

  /// The Safety Officer who shares a Foreman account.
  ///
  /// In en, this message translates to:
  /// **'Saved. The name goes on your records from now on.'**
  String get ownSafetyOfficerSaved;

  /// Workers without a phone, on their Foreman's device.
  ///
  /// In en, this message translates to:
  /// **'with their own PIN on {name}\'s device'**
  String incOnDeviceOf(String name);

  /// Workers without a phone, on their Foreman's device.
  ///
  /// In en, this message translates to:
  /// **'For the Site Manager'**
  String get incHandoverTitle;

  /// Workers without a phone, on their Foreman's device.
  ///
  /// In en, this message translates to:
  /// **'Actions taken'**
  String get incActionsTaken;

  /// Workers without a phone, on their Foreman's device.
  ///
  /// In en, this message translates to:
  /// **'The Foreman has not written anything yet.'**
  String get incActionsNone;

  /// Workers without a phone, on their Foreman's device.
  ///
  /// In en, this message translates to:
  /// **'Write what was done'**
  String get incWriteActions;

  /// Workers without a phone, on their Foreman's device.
  ///
  /// In en, this message translates to:
  /// **'What did you do to make it safe, and to stop it happening again?'**
  String get incActionsHint;

  /// Workers without a phone, on their Foreman's device.
  ///
  /// In en, this message translates to:
  /// **'Saved. The Safety Officer is told.'**
  String get incActionsSaved;

  /// Workers without a phone, on their Foreman's device.
  ///
  /// In en, this message translates to:
  /// **'Safety Officer\'s report'**
  String get incOfficerReport;

  /// Workers without a phone, on their Foreman's device.
  ///
  /// In en, this message translates to:
  /// **'Not written yet.'**
  String get incOfficerReportNone;

  /// Workers without a phone, on their Foreman's device.
  ///
  /// In en, this message translates to:
  /// **'Not sent yet'**
  String get incNotSentYet;

  /// Workers without a phone, on their Foreman's device.
  ///
  /// In en, this message translates to:
  /// **'Sent to the Site Manager {when}'**
  String incSentOn(String when);

  /// Workers without a phone, on their Foreman's device.
  ///
  /// In en, this message translates to:
  /// **'Review and send'**
  String get incReviewAndSend;

  /// Workers without a phone, on their Foreman's device.
  ///
  /// In en, this message translates to:
  /// **'Change and send again'**
  String get incReviewAgain;

  /// Workers without a phone, on their Foreman's device.
  ///
  /// In en, this message translates to:
  /// **'Edit the text for the Site Manager. The original report stays as it was written.'**
  String get incReviewBody;

  /// Workers without a phone, on their Foreman's device.
  ///
  /// In en, this message translates to:
  /// **'Save for later'**
  String get incSaveForLater;

  /// Workers without a phone, on their Foreman's device.
  ///
  /// In en, this message translates to:
  /// **'Send to Site Manager'**
  String get incSendToSiteManager;

  /// Workers without a phone, on their Foreman's device.
  ///
  /// In en, this message translates to:
  /// **'Saved. Not sent yet.'**
  String get incReportSaved;

  /// Workers without a phone, on their Foreman's device.
  ///
  /// In en, this message translates to:
  /// **'Sent to the Site Manager.'**
  String get incReportSent;

  /// Phase 3c: sign-in, registration, account approval and settings.
  ///
  /// In en, this message translates to:
  /// **'Sign out'**
  String get authSignOut;

  /// Phase 3c: sign-in, registration, account approval and settings.
  ///
  /// In en, this message translates to:
  /// **'This account has been disabled. Contact your administrator.'**
  String get authUserDisabled;

  /// Phase 3c: sign-in, registration, account approval and settings.
  ///
  /// In en, this message translates to:
  /// **'Incorrect email or password.'**
  String get authWrongCredentials;

  /// Phase 3c: sign-in, registration, account approval and settings.
  ///
  /// In en, this message translates to:
  /// **'Too many attempts. Please wait and try again.'**
  String get authTooManyRequests;

  /// Phase 3c: sign-in, registration, account approval and settings.
  ///
  /// In en, this message translates to:
  /// **'Sign-in is unavailable right now. Contact your administrator.'**
  String get authOperationNotAllowed;

  /// Phase 3c: sign-in, registration, account approval and settings.
  ///
  /// In en, this message translates to:
  /// **'An account already exists for that email address. Sign in instead.'**
  String get authEmailInUse;

  /// Phase 3c: sign-in, registration, account approval and settings.
  ///
  /// In en, this message translates to:
  /// **'Choose a stronger password of at least 8 characters.'**
  String get authWeakPassword;

  /// Phase 3c: sign-in, registration, account approval and settings.
  ///
  /// In en, this message translates to:
  /// **'Something went wrong. Please try again.'**
  String get authSomethingWrong;

  /// Phase 3c: sign-in, registration, account approval and settings.
  ///
  /// In en, this message translates to:
  /// **'Registration did not complete. Please try again.'**
  String get authRegistrationIncomplete;

  /// Phase 3c: sign-in, registration, account approval and settings.
  ///
  /// In en, this message translates to:
  /// **'This is unavailable right now. Please try again later.'**
  String get authServiceUnavailable;

  /// Phase 3c: sign-in, registration, account approval and settings.
  ///
  /// In en, this message translates to:
  /// **'Cannot reach the safety service right now. Please try again.'**
  String get authCannotReachService;

  /// Phase 3c: sign-in, registration, account approval and settings.
  ///
  /// In en, this message translates to:
  /// **'Cannot reach the safety database right now. Please try again.'**
  String get authCannotReachDatabase;

  /// Phase 3c: sign-in, registration, account approval and settings.
  ///
  /// In en, this message translates to:
  /// **'Something went wrong loading your profile. Please try again.'**
  String get authProfileLoadFailed;

  /// Phase 3c: sign-in, registration, account approval and settings.
  ///
  /// In en, this message translates to:
  /// **'That account no longer exists.'**
  String get accountNotFound;

  /// Phase 3c: sign-in, registration, account approval and settings.
  ///
  /// In en, this message translates to:
  /// **'That user already belongs to that organization.'**
  String get accountAlreadyMember;

  /// Phase 3c: sign-in, registration, account approval and settings.
  ///
  /// In en, this message translates to:
  /// **'That account has already changed. Refresh to see its current status.'**
  String get accountChanged;

  /// Phase 3c: sign-in, registration, account approval and settings.
  ///
  /// In en, this message translates to:
  /// **'That request was missing required information. Please try again.'**
  String get accountMissingInfo;

  /// Phase 3c: sign-in, registration, account approval and settings.
  ///
  /// In en, this message translates to:
  /// **'Pending Approval'**
  String get accountStatusPending;

  /// Phase 3c: sign-in, registration, account approval and settings.
  ///
  /// In en, this message translates to:
  /// **'Active'**
  String get accountStatusActive;

  /// Phase 3c: sign-in, registration, account approval and settings.
  ///
  /// In en, this message translates to:
  /// **'Suspended'**
  String get accountStatusSuspended;

  /// Phase 3c: sign-in, registration, account approval and settings.
  ///
  /// In en, this message translates to:
  /// **'Rejected'**
  String get accountStatusRejected;

  /// Phase 3c: sign-in, registration, account approval and settings.
  ///
  /// In en, this message translates to:
  /// **'JVA Employee'**
  String get workerTypeJvaEmployee;

  /// Phase 3c: sign-in, registration, account approval and settings.
  ///
  /// In en, this message translates to:
  /// **'Contractor'**
  String get workerTypeContractor;

  /// Phase 3c: sign-in, registration, account approval and settings.
  ///
  /// In en, this message translates to:
  /// **'Subcontractor'**
  String get workerTypeSubcontractor;

  /// Phase 3c: sign-in, registration, account approval and settings.
  ///
  /// In en, this message translates to:
  /// **'Other'**
  String get workerTypeOther;

  /// Phase 3c: sign-in, registration, account approval and settings.
  ///
  /// In en, this message translates to:
  /// **'Almost there'**
  String get pendSubtitle;

  /// Phase 3c: sign-in, registration, account approval and settings.
  ///
  /// In en, this message translates to:
  /// **'Account Pending Approval'**
  String get pendTitle;

  /// Phase 3c: sign-in, registration, account approval and settings.
  ///
  /// In en, this message translates to:
  /// **'Your account has been created and is waiting for review.'**
  String get pendBody;

  /// Phase 3c: sign-in, registration, account approval and settings.
  ///
  /// In en, this message translates to:
  /// **'Thanks, {name}. Your account has been created and is waiting for review.'**
  String pendBodyNamed(String name);

  /// Phase 3c: sign-in, registration, account approval and settings.
  ///
  /// In en, this message translates to:
  /// **'An authorized ALMASAFETY user will assign your role and site access. You will get access automatically once that happens — no need to sign in again.'**
  String get pendNext;

  /// Phase 3c: sign-in, registration, account approval and settings.
  ///
  /// In en, this message translates to:
  /// **'Account Suspended'**
  String get deniedSuspendedTitle;

  /// Phase 3c: sign-in, registration, account approval and settings.
  ///
  /// In en, this message translates to:
  /// **'Your account access has been suspended. Contact your Site Manager to restore it.'**
  String get deniedSuspendedBody;

  /// Phase 3c: sign-in, registration, account approval and settings.
  ///
  /// In en, this message translates to:
  /// **'Account Not Approved'**
  String get deniedRejectedTitle;

  /// Phase 3c: sign-in, registration, account approval and settings.
  ///
  /// In en, this message translates to:
  /// **'Your registration was reviewed and not approved. Contact your Site Manager if you believe this is a mistake.'**
  String get deniedRejectedBody;

  /// Phase 3c: sign-in, registration, account approval and settings.
  ///
  /// In en, this message translates to:
  /// **'Profile Not Found'**
  String get deniedProfileTitle;

  /// Phase 3c: sign-in, registration, account approval and settings.
  ///
  /// In en, this message translates to:
  /// **'Your sign-in worked, but no ALMASAFETY profile is linked to this account. Contact your Site Manager.'**
  String get deniedProfileBody;

  /// Phase 3c: sign-in, registration, account approval and settings.
  ///
  /// In en, this message translates to:
  /// **'Access Unavailable'**
  String get deniedErrorTitle;

  /// Phase 3c: sign-in, registration, account approval and settings.
  ///
  /// In en, this message translates to:
  /// **'We could not verify your access. Please try again.'**
  String get deniedErrorBody;

  /// Phase 3c: sign-in, registration, account approval and settings.
  ///
  /// In en, this message translates to:
  /// **'Access Denied'**
  String get deniedTitle;

  /// Phase 3c: sign-in, registration, account approval and settings.
  ///
  /// In en, this message translates to:
  /// **'Your account is not active. Contact your Site Manager for access.'**
  String get deniedBody;

  /// Phase 3c: sign-in, registration, account approval and settings.
  ///
  /// In en, this message translates to:
  /// **'You do not have permission to view administration.'**
  String get admNoPermission;

  /// Phase 3c: sign-in, registration, account approval and settings.
  ///
  /// In en, this message translates to:
  /// **'Review, approve and manage user accounts.'**
  String get admSubtitle;

  /// Phase 3c: sign-in, registration, account approval and settings.
  ///
  /// In en, this message translates to:
  /// **'User accounts'**
  String get admUserAccounts;

  /// Phase 3c: sign-in, registration, account approval and settings.
  ///
  /// In en, this message translates to:
  /// **'Review registrations and assign role and worker type.'**
  String get admPendingSubtitle;

  /// Phase 3c: sign-in, registration, account approval and settings.
  ///
  /// In en, this message translates to:
  /// **'View active accounts and suspend one if needed.'**
  String get admActiveSubtitle;

  /// Phase 3c: sign-in, registration, account approval and settings.
  ///
  /// In en, this message translates to:
  /// **'Suspended / Rejected Users'**
  String get admSuspendedTitle;

  /// Phase 3c: sign-in, registration, account approval and settings.
  ///
  /// In en, this message translates to:
  /// **'View suspended and rejected accounts, and reinstate a suspended one if needed.'**
  String get admSuspendedSubtitle;

  /// Phase 3c: sign-in, registration, account approval and settings.
  ///
  /// In en, this message translates to:
  /// **'No organisation has been set up yet, so you cannot approve accounts. Set it up from Operations first.'**
  String get paNotSetUp;

  /// Phase 3c: sign-in, registration, account approval and settings.
  ///
  /// In en, this message translates to:
  /// **'{name} approved as {role}.'**
  String paApproved(String name, String role);

  /// Phase 3c: sign-in, registration, account approval and settings.
  ///
  /// In en, this message translates to:
  /// **'{name}’s request was rejected.'**
  String paRejected(String name);

  /// Phase 3c: sign-in, registration, account approval and settings.
  ///
  /// In en, this message translates to:
  /// **'You do not have permission to review accounts.'**
  String get paNoPermission;

  /// Phase 3c: sign-in, registration, account approval and settings.
  ///
  /// In en, this message translates to:
  /// **'Approving a request assigns the role and worker type you choose, and activates the account.'**
  String get paSubtitle;

  /// Phase 3c: sign-in, registration, account approval and settings.
  ///
  /// In en, this message translates to:
  /// **'{count} waiting for review'**
  String paWaiting(int count);

  /// Phase 3c: sign-in, registration, account approval and settings.
  ///
  /// In en, this message translates to:
  /// **'No accounts are waiting for review.'**
  String get paNone;

  /// Phase 3c: sign-in, registration, account approval and settings.
  ///
  /// In en, this message translates to:
  /// **'Pending'**
  String get paPending;

  /// Phase 3c: sign-in, registration, account approval and settings.
  ///
  /// In en, this message translates to:
  /// **'Submitted {date}'**
  String paSubmitted(String date);

  /// Phase 3c: sign-in, registration, account approval and settings.
  ///
  /// In en, this message translates to:
  /// **'Approve'**
  String get paApprove;

  /// Phase 3c: sign-in, registration, account approval and settings.
  ///
  /// In en, this message translates to:
  /// **'Reject'**
  String get paReject;

  /// Phase 3c: sign-in, registration, account approval and settings.
  ///
  /// In en, this message translates to:
  /// **'Could not load organizations. Please try again.'**
  String get paOrgLoadFailed;

  /// Phase 3c: sign-in, registration, account approval and settings.
  ///
  /// In en, this message translates to:
  /// **'Could not load sites. Please try again.'**
  String get paSitesLoadFailed;

  /// Phase 3c: sign-in, registration, account approval and settings.
  ///
  /// In en, this message translates to:
  /// **'Approve {name}'**
  String paApproveTitle(String name);

  /// Phase 3c: sign-in, registration, account approval and settings.
  ///
  /// In en, this message translates to:
  /// **'Choose the role and worker type to assign. If you know which organization this person belongs to, you may pick it — otherwise leave it unset and they will create or be assigned to one after being approved.'**
  String get paAdminHelp;

  /// Phase 3c: sign-in, registration, account approval and settings.
  ///
  /// In en, this message translates to:
  /// **'Choose the role and worker type to assign. This activates the account.'**
  String get paHelp;

  /// Phase 3c: sign-in, registration, account approval and settings.
  ///
  /// In en, this message translates to:
  /// **'Organization'**
  String get paOrganization;

  /// Phase 3c: sign-in, registration, account approval and settings.
  ///
  /// In en, this message translates to:
  /// **'Organization (optional)'**
  String get paOrganizationOptional;

  /// Phase 3c: sign-in, registration, account approval and settings.
  ///
  /// In en, this message translates to:
  /// **'Choose the organization this Safety Officer covers.'**
  String get paOrgForSafetyOfficer;

  /// Phase 3c: sign-in, registration, account approval and settings.
  ///
  /// In en, this message translates to:
  /// **'Choose an organization.'**
  String get paChooseOrg;

  /// Phase 3c: sign-in, registration, account approval and settings.
  ///
  /// In en, this message translates to:
  /// **'Role'**
  String get paRole;

  /// Phase 3c: sign-in, registration, account approval and settings.
  ///
  /// In en, this message translates to:
  /// **'Worker type (optional)'**
  String get paWorkerType;

  /// Phase 3c: sign-in, registration, account approval and settings.
  ///
  /// In en, this message translates to:
  /// **'You have not been assigned to a site yet, so there is nothing to place this worker at. Ask your Site Manager to assign you a site first, then approve this account.'**
  String get paForemanNoSite;

  /// Phase 3c: sign-in, registration, account approval and settings.
  ///
  /// In en, this message translates to:
  /// **'No sites exist yet. You can assign one later from Operations.'**
  String get paNoSites;

  /// Phase 3c: sign-in, registration, account approval and settings.
  ///
  /// In en, this message translates to:
  /// **'Site(s) — optional'**
  String get paSitesOptional;

  /// Phase 3c: sign-in, registration, account approval and settings.
  ///
  /// In en, this message translates to:
  /// **'{name} was suspended.'**
  String ouSuspended(String name);

  /// Phase 3c: sign-in, registration, account approval and settings.
  ///
  /// In en, this message translates to:
  /// **'{name} was reinstated.'**
  String ouReinstated(String name);

  /// Phase 3c: sign-in, registration, account approval and settings.
  ///
  /// In en, this message translates to:
  /// **'{name} was suspended in this organization.'**
  String ouSuspendedHere(String name);

  /// Phase 3c: sign-in, registration, account approval and settings.
  ///
  /// In en, this message translates to:
  /// **'{name} was reinstated in this organization.'**
  String ouReinstatedHere(String name);

  /// Phase 3c: sign-in, registration, account approval and settings.
  ///
  /// In en, this message translates to:
  /// **'{name} is now {role}.'**
  String ouRoleChanged(String name, String role);

  /// Phase 3c: sign-in, registration, account approval and settings.
  ///
  /// In en, this message translates to:
  /// **'You do not have permission to view this list.'**
  String get ouNoPermission;

  /// Phase 3c: sign-in, registration, account approval and settings.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 user} other{{count} users}}'**
  String ouUsers(int count);

  /// Phase 3c: sign-in, registration, account approval and settings.
  ///
  /// In en, this message translates to:
  /// **'No users to show.'**
  String get ouNone;

  /// No description provided for @ouAllOrganizations.
  ///
  /// In en, this message translates to:
  /// **'All organizations'**
  String get ouAllOrganizations;

  /// No description provided for @ouAddAllUsers.
  ///
  /// In en, this message translates to:
  /// **'Add all users to {org}'**
  String ouAddAllUsers(String org);

  /// No description provided for @ouAddAllBody.
  ///
  /// In en, this message translates to:
  /// **'Every active user who belongs to another organization will also be added to {org} with the same role. Users already in {org} are skipped, and sites are assigned afterwards.'**
  String ouAddAllBody(String org);

  /// No description provided for @ouAddAllDone.
  ///
  /// In en, this message translates to:
  /// **'Added {added} users to {org}. Already members: {already}. Skipped: {skipped}.'**
  String ouAddAllDone(int added, String org, int already, int skipped);

  /// Phase 3c: sign-in, registration, account approval and settings.
  ///
  /// In en, this message translates to:
  /// **'Change role for {name}'**
  String ouChangeRoleTitle(String name);

  /// Phase 3c: sign-in, registration, account approval and settings.
  ///
  /// In en, this message translates to:
  /// **'Currently: {role}. The change is recorded in the audit log.'**
  String ouCurrently(String role);

  /// Phase 3c: sign-in, registration, account approval and settings.
  ///
  /// In en, this message translates to:
  /// **'New role'**
  String get ouNewRole;

  /// Phase 3c: sign-in, registration, account approval and settings.
  ///
  /// In en, this message translates to:
  /// **'Change role'**
  String get ouChangeRole;

  /// Phase 3c: sign-in, registration, account approval and settings.
  ///
  /// In en, this message translates to:
  /// **'Suspend account'**
  String get ouSuspendAccount;

  /// Phase 3c: sign-in, registration, account approval and settings.
  ///
  /// In en, this message translates to:
  /// **'Reinstate account'**
  String get ouReinstateAccount;

  /// Phase 3c: sign-in, registration, account approval and settings.
  ///
  /// In en, this message translates to:
  /// **'Suspend assignment'**
  String get ouSuspendAssignment;

  /// Phase 3c: sign-in, registration, account approval and settings.
  ///
  /// In en, this message translates to:
  /// **'Reinstate assignment'**
  String get ouReinstateAssignment;

  /// Phase 3c: sign-in, registration, account approval and settings.
  ///
  /// In en, this message translates to:
  /// **'Assignment: Active'**
  String get ouAssignmentActive;

  /// Phase 3c: sign-in, registration, account approval and settings.
  ///
  /// In en, this message translates to:
  /// **'Assignment: Suspended'**
  String get ouAssignmentSuspended;

  /// Phase 3c: sign-in, registration, account approval and settings.
  ///
  /// In en, this message translates to:
  /// **'Assign sites'**
  String get ouAssignSites;

  /// Phase 3c: sign-in, registration, account approval and settings.
  ///
  /// In en, this message translates to:
  /// **'Sites for {name}'**
  String ouAssignSitesTitle(String name);

  /// Phase 3c: sign-in, registration, account approval and settings.
  ///
  /// In en, this message translates to:
  /// **'Tick the sites this person may work at in this organization.'**
  String get ouAssignSitesHelp;

  /// Phase 3c: sign-in, registration, account approval and settings.
  ///
  /// In en, this message translates to:
  /// **'No sites in this organization yet. A site is created automatically when a safety plan is published.'**
  String get ouNoSitesOrg;

  /// Phase 3c: sign-in, registration, account approval and settings.
  ///
  /// In en, this message translates to:
  /// **'{name}\'s sites were updated.'**
  String ouSitesUpdated(String name);

  /// Phase 3c: sign-in, registration, account approval and settings.
  ///
  /// In en, this message translates to:
  /// **'Add to organization'**
  String get ouAddToOrganization;

  /// Phase 3c: sign-in, registration, account approval and settings.
  ///
  /// In en, this message translates to:
  /// **'Add {name} to an organization'**
  String ouAddToOrgTitle(String name);

  /// Phase 3c: sign-in, registration, account approval and settings.
  ///
  /// In en, this message translates to:
  /// **'Organization'**
  String get ouOrganization;

  /// Phase 3c: sign-in, registration, account approval and settings.
  ///
  /// In en, this message translates to:
  /// **'{name} was added to {organization}.'**
  String ouAddedToOrg(String name, String organization);

  /// Phase 3c: sign-in, registration, account approval and settings.
  ///
  /// In en, this message translates to:
  /// **'No organizations available.'**
  String get ouNoOrganizations;

  /// Phase 3c: sign-in, registration, account approval and settings.
  ///
  /// In en, this message translates to:
  /// **'Need help with your account or access?'**
  String get setHelpTitle;

  /// Phase 3c: sign-in, registration, account approval and settings.
  ///
  /// In en, this message translates to:
  /// **'Ask your Site Manager or Foreman — they can approve accounts, assign sites and reset what you can see.'**
  String get setHelpBody;

  /// Phase 3c: sign-in, registration, account approval and settings.
  ///
  /// In en, this message translates to:
  /// **'Safety management for JV ALMA CIS'**
  String get setAbout;

  /// Phase 3c: sign-in, registration, account approval and settings.
  ///
  /// In en, this message translates to:
  /// **'No sites'**
  String get setNoSites;

  /// Phase 3c: sign-in, registration, account approval and settings.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load your sites.'**
  String get setSitesLoadFailed;

  /// Phase 3c: sign-in, registration, account approval and settings.
  ///
  /// In en, this message translates to:
  /// **'Loading…'**
  String get setLoading;

  /// Phase 3c: sign-in, registration, account approval and settings.
  ///
  /// In en, this message translates to:
  /// **'Your site'**
  String get setYourSite;

  /// Phase 3c: sign-in, registration, account approval and settings.
  ///
  /// In en, this message translates to:
  /// **'Your sites'**
  String get setYourSites;

  /// Phase 3c: sign-in, registration, account approval and settings.
  ///
  /// In en, this message translates to:
  /// **'Change password?'**
  String get setChangePasswordTitle;

  /// Phase 3c: sign-in, registration, account approval and settings.
  ///
  /// In en, this message translates to:
  /// **'We\'ll email a link to {email}. Open it to choose a new password — your current one keeps working until you do.'**
  String setChangePasswordBody(String email);

  /// Phase 3c: sign-in, registration, account approval and settings.
  ///
  /// In en, this message translates to:
  /// **'Send link'**
  String get setSendLink;

  /// Phase 3c: sign-in, registration, account approval and settings.
  ///
  /// In en, this message translates to:
  /// **'Could not send the email. Try again.'**
  String get setEmailFailed;

  /// Phase 3c: sign-in, registration, account approval and settings.
  ///
  /// In en, this message translates to:
  /// **'Change password'**
  String get setChangePassword;

  /// Phase 3c: sign-in, registration, account approval and settings.
  ///
  /// In en, this message translates to:
  /// **'Link sent to {email} — check your inbox (and spam).'**
  String setLinkSent(String email);

  /// Phase 3c: sign-in, registration, account approval and settings.
  ///
  /// In en, this message translates to:
  /// **'We\'ll email you a link to choose a new one.'**
  String get setLinkHint;

  /// Phase 3c: sign-in, registration, account approval and settings.
  ///
  /// In en, this message translates to:
  /// **'Checking…'**
  String get setChecking;

  /// Phase 3c: sign-in, registration, account approval and settings.
  ///
  /// In en, this message translates to:
  /// **'On for this device'**
  String get setNotifyOn;

  /// Phase 3c: sign-in, registration, account approval and settings.
  ///
  /// In en, this message translates to:
  /// **'Off for this device'**
  String get setNotifyOff;

  /// Phase 3c: sign-in, registration, account approval and settings.
  ///
  /// In en, this message translates to:
  /// **'Turn them on so safety alerts reach you even when the app is closed.'**
  String get setNotifyOffBody;

  /// Phase 3c: sign-in, registration, account approval and settings.
  ///
  /// In en, this message translates to:
  /// **'Blocked for this device'**
  String get setNotifyBlocked;

  /// Phase 3c: sign-in, registration, account approval and settings.
  ///
  /// In en, this message translates to:
  /// **'Allow notifications for this site in your browser or phone settings, then come back.'**
  String get setNotifyBlockedBody;

  /// Phase 3c: sign-in, registration, account approval and settings.
  ///
  /// In en, this message translates to:
  /// **'Not available here'**
  String get setNotifyUnavailable;

  /// Phase 3c: sign-in, registration, account approval and settings.
  ///
  /// In en, this message translates to:
  /// **'On an iPhone, add {app} to your Home Screen (Share → Add to Home Screen) and open it from there.'**
  String setNotifyIphone(String app);

  /// Phase 3c: sign-in, registration, account approval and settings.
  ///
  /// In en, this message translates to:
  /// **'This browser can\'t show notifications.'**
  String get setNotifyBrowser;

  /// Phase 3c: sign-in, registration, account approval and settings.
  ///
  /// In en, this message translates to:
  /// **'Make pop-ups arrive like Outlook pop-ups, even with the window closed.'**
  String get setDesktopBody;

  /// Phase 3c: sign-in, registration, account approval and settings.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 entry} other{{count} entries}}'**
  String setEntries(int count);

  /// Phase 3c: sign-in, registration, account approval and settings.
  ///
  /// In en, this message translates to:
  /// **'Everything is sent'**
  String get setAllSent;

  /// Phase 3c: sign-in, registration, account approval and settings.
  ///
  /// In en, this message translates to:
  /// **'Reports made with no signal are kept here until they can be sent.'**
  String get setAllSentBody;

  /// Phase 3c: sign-in, registration, account approval and settings.
  ///
  /// In en, this message translates to:
  /// **'{entries} waiting to send'**
  String setWaiting(String entries);

  /// Phase 3c: sign-in, registration, account approval and settings.
  ///
  /// In en, this message translates to:
  /// **'{entries} could not be sent'**
  String setFailed(String entries);

  /// Phase 3c: sign-in, registration, account approval and settings.
  ///
  /// In en, this message translates to:
  /// **'Tap the red strip at the top of the screen to see why.'**
  String get setFailedHint;

  /// Phase 3c: sign-in, registration, account approval and settings.
  ///
  /// In en, this message translates to:
  /// **'They will send by themselves when the signal comes back.'**
  String get setOfflineHint;

  /// Phase 3c: sign-in, registration, account approval and settings.
  ///
  /// In en, this message translates to:
  /// **'Sending…'**
  String get setSending;

  /// Phase 3c: sign-in, registration, account approval and settings.
  ///
  /// In en, this message translates to:
  /// **'Send now'**
  String get setSendNow;

  /// Phase 3c: sign-in, registration, account approval and settings.
  ///
  /// In en, this message translates to:
  /// **'Safety alerts pop up at the corner of the screen, like new emails in Outlook — even when you are working in another program. Three settings make sure they always arrive:'**
  String get dahIntro;

  /// Phase 3c: sign-in, registration, account approval and settings.
  ///
  /// In en, this message translates to:
  /// **'Install {app} as an app'**
  String dahInstallTitle(String app);

  /// Phase 3c: sign-in, registration, account approval and settings.
  ///
  /// In en, this message translates to:
  /// **'Edge: click the install icon at the right of the address bar, or ⋯ menu → Apps → Install this site as an app.\nChrome: click the install icon in the address bar, or ⋮ menu → Cast, save and share → Install page as app.\nIt then opens in its own window with its own taskbar icon. (Already opens in its own window? Skip this step.)'**
  String get dahInstallBody;

  /// Phase 3c: sign-in, registration, account approval and settings.
  ///
  /// In en, this message translates to:
  /// **'Let the browser run in the background'**
  String get dahBackgroundTitle;

  /// Phase 3c: sign-in, registration, account approval and settings.
  ///
  /// In en, this message translates to:
  /// **'So pop-ups still arrive after you close the window.\nEdge: Settings → System and performance → turn on \"Continue running background extensions and apps when Microsoft Edge is closed\".\nChrome: Settings → System → turn on \"Continue running background apps when Google Chrome is closed\".'**
  String get dahBackgroundBody;

  /// Phase 3c: sign-in, registration, account approval and settings.
  ///
  /// In en, this message translates to:
  /// **'Let Windows show the pop-ups'**
  String get dahWindowsTitle;

  /// Phase 3c: sign-in, registration, account approval and settings.
  ///
  /// In en, this message translates to:
  /// **'Windows Settings → System → Notifications: Notifications On, and your browser (or {app}) On. Turn off \"Do not disturb\" when you want alerts.\nOn a Mac: System Settings → Notifications → your browser → Allow notifications.'**
  String dahWindowsBody(String app);

  /// Phase 3c: sign-in, registration, account approval and settings.
  ///
  /// In en, this message translates to:
  /// **'If the browser is fully closed, alerts wait until it opens again — and they are always in Notifications in the app.'**
  String get dahFooter;

  /// Phase 3c: sign-in, registration, account approval and settings.
  ///
  /// In en, this message translates to:
  /// **'Done'**
  String get dahDone;

  /// Phase 3c: daily briefings and site emergency contacts.
  ///
  /// In en, this message translates to:
  /// **'Briefings are for site crews and their supervisors. They are not part of the system administration role.'**
  String get brAdminOnly;

  /// Phase 3c: daily briefings and site emergency contacts.
  ///
  /// In en, this message translates to:
  /// **'Read and acknowledge the safety instructions for your assigned work'**
  String get brSubtitleWorker;

  /// Phase 3c: daily briefings and site emergency contacts.
  ///
  /// In en, this message translates to:
  /// **'Review your crew’s daily safety instructions and acknowledgements'**
  String get brSubtitleForeman;

  /// Phase 3c: daily briefings and site emergency contacts.
  ///
  /// In en, this message translates to:
  /// **'Approve activity briefings and follow crew acknowledgements'**
  String get brSubtitleSupervisor;

  /// Phase 3c: daily briefings and site emergency contacts.
  ///
  /// In en, this message translates to:
  /// **'Daily text briefings use the adopted, verified AHA and issued work schedule. The Safety Officer approves each briefing, then the Site Manager confirms it, and the assigned crew receives it.'**
  String get brSupervisorNote;

  /// Phase 3c: daily briefings and site emergency contacts.
  ///
  /// In en, this message translates to:
  /// **'Open Daily Safety Meetings'**
  String get brOpenMeetings;

  /// Phase 3c: daily briefings and site emergency contacts.
  ///
  /// In en, this message translates to:
  /// **'Questions and concerns'**
  String get brConcerns;

  /// Phase 3c: daily briefings and site emergency contacts.
  ///
  /// In en, this message translates to:
  /// **'My crew briefings'**
  String get brMyCrew;

  /// Phase 3c: daily briefings and site emergency contacts.
  ///
  /// In en, this message translates to:
  /// **'My briefings'**
  String get brMine;

  /// Phase 3c: daily briefings and site emergency contacts.
  ///
  /// In en, this message translates to:
  /// **'No active work sites are assigned to your account.'**
  String get brNoSites;

  /// Phase 3c: daily briefings and site emergency contacts.
  ///
  /// In en, this message translates to:
  /// **'Site {id}'**
  String brSiteId(String id);

  /// Phase 3c: daily briefings and site emergency contacts.
  ///
  /// In en, this message translates to:
  /// **'Crew briefings to publish'**
  String get brForReview;

  /// Phase 3c: daily briefings and site emergency contacts.
  ///
  /// In en, this message translates to:
  /// **'Crew daily briefings'**
  String get brCrewDaily;

  /// Phase 3c: daily briefings and site emergency contacts.
  ///
  /// In en, this message translates to:
  /// **'Could not load sites.'**
  String get brSitesFailed;

  /// Phase 3c: daily briefings and site emergency contacts.
  ///
  /// In en, this message translates to:
  /// **'Return briefing for revision'**
  String get brReturnTitle;

  /// Phase 3c: daily briefings and site emergency contacts.
  ///
  /// In en, this message translates to:
  /// **'Review note'**
  String get brReviewNote;

  /// Phase 3c: daily briefings and site emergency contacts.
  ///
  /// In en, this message translates to:
  /// **'Return'**
  String get brReturn;

  /// Daily briefing review (Safety Officer)
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Daily briefing published. The crew is told.} other{Daily briefing published for {count} days. The crew is told.}}'**
  String brPublishedDays(int count);

  /// Daily briefing review (Safety Officer)
  ///
  /// In en, this message translates to:
  /// **'The crew receives it as soon as you publish. The same work on other days is published with it.'**
  String get brPublishHint;

  /// Phase 3c: daily briefings and site emergency contacts.
  ///
  /// In en, this message translates to:
  /// **'Briefing returned with your review note.'**
  String get brReturned;

  /// Phase 3c: daily briefings and site emergency contacts.
  ///
  /// In en, this message translates to:
  /// **'Could not update the briefing.'**
  String get brUpdateFailed;

  /// Phase 3c: daily briefings and site emergency contacts.
  ///
  /// In en, this message translates to:
  /// **'Could not record that you are ready.'**
  String get brAckFailed;

  /// Phase 3c: daily briefings and site emergency contacts.
  ///
  /// In en, this message translates to:
  /// **'Your safety briefings'**
  String get brPanelTitle;

  /// Phase 3c: daily briefings and site emergency contacts.
  ///
  /// In en, this message translates to:
  /// **'Look through the cards as the crew will see them, check the words match in both languages, then publish.'**
  String get brPanelReviewBody;

  /// Phase 3c: daily briefings and site emergency contacts.
  ///
  /// In en, this message translates to:
  /// **'Go through the cards, then tell us you are ready.'**
  String get brPanelCrewBody;

  /// Phase 3c: daily briefings and site emergency contacts.
  ///
  /// In en, this message translates to:
  /// **'Could not load daily briefings.'**
  String get brLoadFailed;

  /// Phase 3c: daily briefings and site emergency contacts.
  ///
  /// In en, this message translates to:
  /// **'No published text briefing is available for your assigned work yet. The Site Manager must issue the week; JVA prepares drafts from assigned activities and adopted, verified AHA. The Safety Officer approves each one and the Site Manager confirms it before crew members can see it.'**
  String get brNoneCrew;

  /// Phase 3c: daily briefings and site emergency contacts.
  ///
  /// In en, this message translates to:
  /// **'No daily briefing is available yet. JVA prepares drafts on Sunday for issued activities with active Foreman/crew assignments and adopted, verified AHA hazards and controls. Opening this page also catches up the current and upcoming weeks. The Safety Officer approves each draft and the Site Manager confirms it before the crew can see it.'**
  String get brNoneSupervisor;

  /// Phase 3c: daily briefings and site emergency contacts.
  ///
  /// In en, this message translates to:
  /// **'Crew ready ({done}/{total})'**
  String brAcks(int done, int total);

  /// Phase 3c visual alerts: more grouped alert items than are shown.
  ///
  /// In en, this message translates to:
  /// **'+{count} more'**
  String alertMoreItems(int count);

  /// Phase 3c: daily briefings and site emergency contacts.
  ///
  /// In en, this message translates to:
  /// **'Ready'**
  String get brPersonAcknowledged;

  /// Phase 3c: daily briefings and site emergency contacts.
  ///
  /// In en, this message translates to:
  /// **'Not confirmed yet'**
  String get brPersonPending;

  /// Phase 3c: daily briefings and site emergency contacts.
  ///
  /// In en, this message translates to:
  /// **'Review note: {note}'**
  String brReviewNoteLine(String note);

  /// Phase 3c: daily briefings and site emergency contacts.
  ///
  /// In en, this message translates to:
  /// **'Return for revision'**
  String get brReturnForRevision;

  /// Daily briefing approval: Safety Officer approves, Site Manager confirms.
  ///
  /// In en, this message translates to:
  /// **'Publish briefing'**
  String get brApprove;

  /// Daily briefing approval: Safety Officer approves, Site Manager confirms.
  ///
  /// In en, this message translates to:
  /// **'Publish reviewed revision'**
  String get brApproveRevision;

  /// Daily briefing approval: Safety Officer approves, Site Manager confirms.
  ///
  /// In en, this message translates to:
  /// **'The AI language check found something'**
  String get brLanguageIssuesTitle;

  /// Daily briefing approval: Safety Officer approves, Site Manager confirms.
  ///
  /// In en, this message translates to:
  /// **'Go back to correct the wording, or publish it if you have considered each point.'**
  String get brLanguageIssuesBody;

  /// Daily briefing approval: Safety Officer approves, Site Manager confirms.
  ///
  /// In en, this message translates to:
  /// **'Go back and edit'**
  String get brGoBackAndEdit;

  /// Daily briefing approval: Safety Officer approves, Site Manager confirms.
  ///
  /// In en, this message translates to:
  /// **'Publish as written'**
  String get brApproveAnyway;

  /// Daily briefing approval: Safety Officer approves, Site Manager confirms.
  ///
  /// In en, this message translates to:
  /// **'Kiswahili written by AI. If anything differs, follow the English.'**
  String get brKiswahiliAi;

  /// Daily briefing approval: Safety Officer approves, Site Manager confirms.
  ///
  /// In en, this message translates to:
  /// **'Kiswahili written by AI and edited by the Safety Officer. If anything differs, follow the English.'**
  String get brKiswahiliAiEdited;

  /// Daily briefing approval: Safety Officer approves, Site Manager confirms.
  ///
  /// In en, this message translates to:
  /// **'AI language check: no issues found.'**
  String get brCheckNoIssues;

  /// Daily briefing approval: Safety Officer approves, Site Manager confirms.
  ///
  /// In en, this message translates to:
  /// **'AI language check: {count} point(s) to consider.'**
  String brCheckIssues(int count);

  /// Daily briefing approval: Safety Officer approves, Site Manager confirms.
  ///
  /// In en, this message translates to:
  /// **'AI language check: not available. Compare both languages yourself.'**
  String get brCheckUnavailable;

  /// Phase 3c: daily briefings and site emergency contacts.
  ///
  /// In en, this message translates to:
  /// **'I\'ve read this. I\'m ready to work safely'**
  String get brAcknowledge;

  /// Phase 3c: daily briefings and site emergency contacts.
  ///
  /// In en, this message translates to:
  /// **'You confirmed you are ready for this work.'**
  String get brYouAcknowledged;

  /// The crew briefing shown card by card
  ///
  /// In en, this message translates to:
  /// **'Start briefing'**
  String get brStart;

  /// The crew briefing shown card by card
  ///
  /// In en, this message translates to:
  /// **'See it again'**
  String get brReadAgain;

  /// The crew briefing shown card by card
  ///
  /// In en, this message translates to:
  /// **'See it as the crew does'**
  String get brPreview;

  /// The crew briefing shown card by card
  ///
  /// In en, this message translates to:
  /// **'{hazards, plural, =0{} =1{1 thing to watch for} other{{hazards} things to watch for}}'**
  String brCoverCounts(int hazards);

  /// The crew briefing shown card by card
  ///
  /// In en, this message translates to:
  /// **'Before you start'**
  String get brCoverTitle;

  /// The crew briefing shown card by card
  ///
  /// In en, this message translates to:
  /// **'Watch out!'**
  String get brWatchOut;

  /// The crew briefing shown card by card
  ///
  /// In en, this message translates to:
  /// **'Do this'**
  String get brDoThis;

  /// The crew briefing shown card by card
  ///
  /// In en, this message translates to:
  /// **'Wear this today'**
  String get brWearThis;

  /// The crew briefing shown card by card
  ///
  /// In en, this message translates to:
  /// **'The briefing in full'**
  String get brInFull;

  /// The crew briefing shown card by card
  ///
  /// In en, this message translates to:
  /// **'Are you ready?'**
  String get brReadyTitle;

  /// The crew briefing shown card by card
  ///
  /// In en, this message translates to:
  /// **'If anything is unsafe, stop and tell your Foreman.'**
  String get brReadyBody;

  /// The crew briefing shown card by card
  ///
  /// In en, this message translates to:
  /// **'Next'**
  String get brNext;

  /// The crew briefing shown card by card
  ///
  /// In en, this message translates to:
  /// **'Back'**
  String get brBack;

  /// The crew briefing shown card by card
  ///
  /// In en, this message translates to:
  /// **'Card {page} of {total}'**
  String brPageOf(int page, int total);

  /// The crew briefing shown card by card
  ///
  /// In en, this message translates to:
  /// **'Earlier briefings ({count})'**
  String brEarlier(int count);

  /// The crew briefing shown card by card
  ///
  /// In en, this message translates to:
  /// **'The words the crew reads'**
  String get brWords;

  /// Phase 3c: daily briefings and site emergency contacts.
  ///
  /// In en, this message translates to:
  /// **'English wording for review'**
  String get brEnglishWording;

  /// Phase 3c: daily briefings and site emergency contacts.
  ///
  /// In en, this message translates to:
  /// **'Kiswahili wording for review'**
  String get brKiswahiliWording;

  /// Phase 3c: daily briefings and site emergency contacts.
  ///
  /// In en, this message translates to:
  /// **'proposed'**
  String get briefingStatusProposed;

  /// Phase 3c: daily briefings and site emergency contacts.
  ///
  /// In en, this message translates to:
  /// **'returned'**
  String get briefingStatusReturned;

  /// Phase 3c: daily briefings and site emergency contacts.
  ///
  /// In en, this message translates to:
  /// **'published'**
  String get briefingStatusPublished;

  /// Phase 3c: daily briefings and site emergency contacts.
  ///
  /// In en, this message translates to:
  /// **'Ambulance'**
  String get emergencyAmbulance;

  /// Phase 3c: daily briefings and site emergency contacts.
  ///
  /// In en, this message translates to:
  /// **'Clinic'**
  String get emergencyClinic;

  /// Phase 3c: daily briefings and site emergency contacts.
  ///
  /// In en, this message translates to:
  /// **'Emergency contacts by site'**
  String get emergencyBySite;

  /// Phase 3c: daily briefings and site emergency contacts.
  ///
  /// In en, this message translates to:
  /// **'Could not load project sites.'**
  String get emergencySitesFailed;

  /// Phase 3c: daily briefings and site emergency contacts.
  ///
  /// In en, this message translates to:
  /// **'No active project sites.'**
  String get emergencyNoSites;

  /// Phase 3c: daily briefings and site emergency contacts.
  ///
  /// In en, this message translates to:
  /// **'Project site'**
  String get emergencyProjectSite;

  /// Phase 3c: organizations, projects, sites and workforce.
  ///
  /// In en, this message translates to:
  /// **'No organisation has been set up yet.'**
  String get orgNotSetUp;

  /// Phase 3c: organizations, projects, sites and workforce.
  ///
  /// In en, this message translates to:
  /// **'Set it up once to start adding projects, sites and workers.'**
  String get orgSetUpHint;

  /// Phase 3c: organizations, projects, sites and workforce.
  ///
  /// In en, this message translates to:
  /// **'Set up JV ALMA CIS'**
  String get orgSetUp;

  /// Phase 3c: organizations, projects, sites and workforce.
  ///
  /// In en, this message translates to:
  /// **'Could not load JV ALMA CIS. Please try again.'**
  String get orgLoadFailed;

  /// Phase 3c: organizations, projects, sites and workforce.
  ///
  /// In en, this message translates to:
  /// **'{count} active'**
  String orgActiveCount(int count);

  /// Phase 3c: organizations, projects, sites and workforce.
  ///
  /// In en, this message translates to:
  /// **'{count} total'**
  String orgTotalCount(int count);

  /// Phase 3c: organizations, projects, sites and workforce.
  ///
  /// In en, this message translates to:
  /// **'Edit'**
  String get orgEdit;

  /// Phase 3c: organizations, projects, sites and workforce.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get orgSave;

  /// Phase 3c: organizations, projects, sites and workforce.
  ///
  /// In en, this message translates to:
  /// **'Create'**
  String get orgCreate;

  /// Phase 3c: organizations, projects, sites and workforce.
  ///
  /// In en, this message translates to:
  /// **'New'**
  String get orgNew;

  /// Phase 3c: organizations, projects, sites and workforce.
  ///
  /// In en, this message translates to:
  /// **'Name'**
  String get orgName;

  /// Phase 3c: organizations, projects, sites and workforce.
  ///
  /// In en, this message translates to:
  /// **'A name is required.'**
  String get orgNameRequired;

  /// Phase 3c: organizations, projects, sites and workforce.
  ///
  /// In en, this message translates to:
  /// **'Code'**
  String get orgCode;

  /// Phase 3c: organizations, projects, sites and workforce.
  ///
  /// In en, this message translates to:
  /// **'A code is required.'**
  String get orgCodeRequired;

  /// Phase 3c: organizations, projects, sites and workforce.
  ///
  /// In en, this message translates to:
  /// **'Description'**
  String get orgDescription;

  /// Phase 3c: organizations, projects, sites and workforce.
  ///
  /// In en, this message translates to:
  /// **'Status'**
  String get orgStatus;

  /// Phase 3c: organizations, projects, sites and workforce.
  ///
  /// In en, this message translates to:
  /// **'Active'**
  String get orgRecordActive;

  /// Phase 3c: organizations, projects, sites and workforce.
  ///
  /// In en, this message translates to:
  /// **'Inactive'**
  String get orgRecordInactive;

  /// Phase 3c: organizations, projects, sites and workforce.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 worker} other{{count} workers}}'**
  String orgWorkerCount(int count);

  /// Phase 3c: organizations, projects, sites and workforce.
  ///
  /// In en, this message translates to:
  /// **'You do not have permission to manage projects.'**
  String get prjNoPermission;

  /// Phase 3c: organizations, projects, sites and workforce.
  ///
  /// In en, this message translates to:
  /// **'Could not load projects. Please try again.'**
  String get prjLoadFailed;

  /// Phase 3c: organizations, projects, sites and workforce.
  ///
  /// In en, this message translates to:
  /// **'Add Project'**
  String get prjAdd;

  /// Phase 3c: organizations, projects, sites and workforce.
  ///
  /// In en, this message translates to:
  /// **'No projects yet'**
  String get prjEmpty;

  /// Phase 3c: organizations, projects, sites and workforce.
  ///
  /// In en, this message translates to:
  /// **'Create a project to start adding sites and workers.'**
  String get prjEmptyHint;

  /// Phase 3c: organizations, projects, sites and workforce.
  ///
  /// In en, this message translates to:
  /// **'Sites'**
  String get prjSites;

  /// Phase 3c: organizations, projects, sites and workforce.
  ///
  /// In en, this message translates to:
  /// **'Project'**
  String get prjProject;

  /// Phase 3c: organizations, projects, sites and workforce.
  ///
  /// In en, this message translates to:
  /// **'No code yet'**
  String get prjNoCode;

  /// Phase 3c: organizations, projects, sites and workforce.
  ///
  /// In en, this message translates to:
  /// **'About this project'**
  String get prjAbout;

  /// Phase 3c: organizations, projects, sites and workforce.
  ///
  /// In en, this message translates to:
  /// **'You do not have permission to manage sites.'**
  String get sitNoPermission;

  /// Phase 3c: organizations, projects, sites and workforce.
  ///
  /// In en, this message translates to:
  /// **'Could not load sites. Please try again.'**
  String get sitLoadFailed;

  /// Phase 3c: organizations, projects, sites and workforce.
  ///
  /// In en, this message translates to:
  /// **'No sites yet'**
  String get sitEmpty;

  /// Phase 3c: organizations, projects, sites and workforce.
  ///
  /// In en, this message translates to:
  /// **'A site appears here when its approved Safety Plan baseline is published.'**
  String get sitEmptyHint;

  /// Phase 3c: organizations, projects, sites and workforce.
  ///
  /// In en, this message translates to:
  /// **'Time zone: {zone}'**
  String sitTimeZoneLine(String zone);

  /// Phase 3c: organizations, projects, sites and workforce.
  ///
  /// In en, this message translates to:
  /// **'Time zone: {zone} (default)'**
  String sitTimeZoneDefaultLine(String zone);

  /// Phase 3c: organizations, projects, sites and workforce.
  ///
  /// In en, this message translates to:
  /// **'No emergency contacts yet'**
  String get sitNoEmergency;

  /// Phase 3c: organizations, projects, sites and workforce.
  ///
  /// In en, this message translates to:
  /// **'Emergency contacts set'**
  String get sitEmergencySet;

  /// Phase 3c: organizations, projects, sites and workforce.
  ///
  /// In en, this message translates to:
  /// **'Time zone'**
  String get sitTimeZone;

  /// Phase 3c: organizations, projects, sites and workforce.
  ///
  /// In en, this message translates to:
  /// **'Workers'**
  String get sitWorkers;

  /// Phase 3c: organizations, projects, sites and workforce.
  ///
  /// In en, this message translates to:
  /// **'Site time zone'**
  String get sitTzTitle;

  /// Phase 3c: organizations, projects, sites and workforce.
  ///
  /// In en, this message translates to:
  /// **'Scheduling uses this time zone for \"today\", the start of the week and every date check at this site. The default is {zone}.'**
  String sitTzBody(String zone);

  /// Phase 3c: organizations, projects, sites and workforce.
  ///
  /// In en, this message translates to:
  /// **'Default'**
  String get sitTzDefault;

  /// Phase 3c: organizations, projects, sites and workforce.
  ///
  /// In en, this message translates to:
  /// **'Other (IANA name, e.g. Africa/Kinshasa)'**
  String get sitTzOther;

  /// Phase 3c: organizations, projects, sites and workforce.
  ///
  /// In en, this message translates to:
  /// **'You do not have permission to manage site workers.'**
  String get swNoPermission;

  /// Phase 3c: organizations, projects, sites and workforce.
  ///
  /// In en, this message translates to:
  /// **'Workforce'**
  String get swWorkforce;

  /// Phase 3c: organizations, projects, sites and workforce.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 crew} other{{count} crews}}'**
  String swCrews(int count);

  /// Phase 3c: organizations, projects, sites and workforce.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 person on site} other{{count} people on site}}'**
  String swPeopleOnSite(int count);

  /// Phase 3c: organizations, projects, sites and workforce.
  ///
  /// In en, this message translates to:
  /// **'Assign to this site'**
  String get swAssign;

  /// Phase 3c: organizations, projects, sites and workforce.
  ///
  /// In en, this message translates to:
  /// **'Add Person'**
  String get swAddPerson;

  /// Phase 3c: organizations, projects, sites and workforce.
  ///
  /// In en, this message translates to:
  /// **'No one assigned yet'**
  String get swEmpty;

  /// Phase 3c: organizations, projects, sites and workforce.
  ///
  /// In en, this message translates to:
  /// **'Assign a Foreman, then their crew, to this site.'**
  String get swEmptyHint;

  /// Phase 3c: organizations, projects, sites and workforce.
  ///
  /// In en, this message translates to:
  /// **'No Foreman assigned — workers below have no supervisor at this site yet'**
  String get swNoForeman;

  /// Phase 3c: organizations, projects, sites and workforce.
  ///
  /// In en, this message translates to:
  /// **'Remove from this site'**
  String get swRemoveFromSite;

  /// Phase 3c: organizations, projects, sites and workforce.
  ///
  /// In en, this message translates to:
  /// **'Remove'**
  String get swRemove;

  /// Phase 3c: organizations, projects, sites and workforce.
  ///
  /// In en, this message translates to:
  /// **'Crew'**
  String get swCrew;

  /// Phase 3c: organizations, projects, sites and workforce.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 crew member} other{{count} crew members}}'**
  String swCrewMembers(int count);

  /// Phase 3c: organizations, projects, sites and workforce.
  ///
  /// In en, this message translates to:
  /// **'Workers ({count})'**
  String swWorkersHeading(int count);

  /// Phase 3c: organizations, projects, sites and workforce.
  ///
  /// In en, this message translates to:
  /// **'No workers assigned to this crew yet.'**
  String get swNoCrewWorkers;

  /// Phase 3c: organizations, projects, sites and workforce.
  ///
  /// In en, this message translates to:
  /// **'Search...'**
  String get swSearch;

  /// Phase 3c: organizations, projects, sites and workforce.
  ///
  /// In en, this message translates to:
  /// **'No eligible active users in this organization to assign.'**
  String get swNoCandidates;

  /// Phase 3c: organizations, projects, sites and workforce.
  ///
  /// In en, this message translates to:
  /// **'No users match that search.'**
  String get swNoMatch;

  /// Phase 3c: organizations, projects, sites and workforce.
  ///
  /// In en, this message translates to:
  /// **'You have not been assigned to a site yet. Ask your Site Manager to assign you one from Operations → your project → your site → Workforce.'**
  String get mwNoSite;

  /// Phase 3c: organizations, projects, sites and workforce.
  ///
  /// In en, this message translates to:
  /// **'My Workers is available to a Foreman assigned to a site.'**
  String get mwForemanOnly;

  /// Phase 3c: organizations, projects, sites and workforce.
  ///
  /// In en, this message translates to:
  /// **'Workers with access to your site(s). Each day\'s crew comes from the Site Manager\'s schedule.'**
  String get mwSubtitle;

  /// Phase 3c: organizations, projects, sites and workforce.
  ///
  /// In en, this message translates to:
  /// **'All Workers'**
  String get mwAll;

  /// Phase 3c: organizations, projects, sites and workforce.
  ///
  /// In en, this message translates to:
  /// **'Every worker with access to your sites.'**
  String get mwEverySites;

  /// Phase 3c: organizations, projects, sites and workforce.
  ///
  /// In en, this message translates to:
  /// **'Every worker with access to your site.'**
  String get mwEverySite;

  /// Phase 3c: organizations, projects, sites and workforce.
  ///
  /// In en, this message translates to:
  /// **'No workers are assigned to your site(s) yet. Approve one from Pending Approvals.'**
  String get mwEmpty;

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'English'**
  String get videoLangEnglish;

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'Kiswahili'**
  String get videoLangKiswahili;

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'Draft'**
  String get videoStatusDraft;

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'Awaiting in-person review'**
  String get videoStatusInReview;

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'Approved — not yet published'**
  String get videoStatusApproved;

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'Rejected'**
  String get videoStatusRejected;

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'Published'**
  String get videoStatusPublished;

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'Superseded'**
  String get videoStatusSuperseded;

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'Withdrawn'**
  String get videoStatusWithdrawn;

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'No version'**
  String get videoStatusNone;

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'No video yet'**
  String get prepNoVideo;

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'Video in preparation (draft)'**
  String get prepDraft;

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'Rejected — needs a new version'**
  String get prepRejected;

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'Safety Plan changed — video needs review'**
  String get prepReviewRequired;

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'Withdrawn — needs a new version'**
  String get prepWithdrawn;

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'Video archived'**
  String get prepArchived;

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'Missing {languages}'**
  String prepMissing(String languages);

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'Scheduled today'**
  String get prepToday;

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'Scheduled tomorrow'**
  String get prepTomorrow;

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'Scheduled in {days} days ({day})'**
  String prepInDays(int days, String day);

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'Blocked by an outstanding plan gap'**
  String get vidGapBlocked;

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'Not verified'**
  String get vidNotVerified;

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'No AHA hazards in the approved plan (a plan gap)'**
  String get vidNoHazards;

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'CEO / Project Manager'**
  String get vidCapacityCeo;

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'Quality Analyst'**
  String get vidCapacityQa;

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'Project/site not linked'**
  String get vidNotLinkedLocation;

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'Linked to {activities}. Open it to play it or follow its review.'**
  String vidLinkedTo(String activities);

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'Not linked yet: open it to play it and link it to the adopted activities it briefs.'**
  String get vidNotLinkedYet;

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'Project {id}'**
  String vidProjectId(String id);

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'Unassigned videos'**
  String get vidUnassigned;

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'The approved safety videos you can watch'**
  String get vidWatchSubtitle;

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'No organization selected.'**
  String get vidNoOrg;

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'Prepare, review, approve and publish from the Safety Plan'**
  String get vidAdminSubtitle;

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'Video versions and decisions, read-only'**
  String get vidOfficerSubtitle;

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'Video sources: an uploaded file (MP4/WebM, e.g. a licensed stock video) or a YouTube link. AI-generated video is not available until a generation service is approved.'**
  String get vidSourcesNote;

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'Published safety videos'**
  String get vidPublishedHeading;

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'No video has been approved and published yet.'**
  String get vidNonePublished;

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'Play {language}'**
  String vidPlay(String language);

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'Uploading the video'**
  String get vidUploading;

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'Preparing…'**
  String get vidPreparing;

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'{percent} % uploaded'**
  String vidUploadedPercent(int percent);

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'Video uploaded. Add its description, then link it to activities.'**
  String get vidUploadedToast;

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'YouTube link added. Add its description, then link it to activities.'**
  String get vidLinkAddedToast;

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'Upload a safety video'**
  String get vidUploadNew;

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'Project folders ({count} videos)'**
  String vidFoldersHeading(int count);

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'Folders follow your Projects. Videos stay stored once under their source project; approved cross-project videos can match eligible activities elsewhere without duplicate uploads.'**
  String get vidFoldersNote;

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'No project folders yet. Create a project to organize its safety videos here.'**
  String get vidNoFolders;

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 video} other{{count} videos}}'**
  String vidVideoCount(int count);

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'Choose a project folder to view its videos.'**
  String get vidChooseFolder;

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'Project videos'**
  String get vidProjectVideos;

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'Folders'**
  String get vidFolders;

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'No safety videos in this project yet. Upload one video here; approved cross-project use can share it with matching activities elsewhere.'**
  String get vidNoProjectVideos;

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'Site workspaces'**
  String get vidSiteWorkspaces;

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'Choose a site folder to review its published activities and prepare learning.'**
  String get vidChooseSite;

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'No sites are linked to this project yet.'**
  String get vidNoSites;

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'Open site workspace'**
  String get vidOpenWorkspace;

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'{code} · Open workspace'**
  String vidCodeOpenWorkspace(String code);

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'Refresh published Safety Plan activities'**
  String get vidRefreshActivities;

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'Cross-project: {keys}'**
  String vidCrossProject(String keys);

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'Upcoming work has its learning ready'**
  String get vidQueueReady;

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'Learning to prepare for upcoming work ({count})'**
  String vidQueueTitle(int count);

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'Every activity scheduled this week and next has a published video in English and Kiswahili.'**
  String get vidQueueReadyBody;

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'Scheduled this week or next without a suitable published video. The work is not blocked: a Foreman or Safety Officer can brief in person meanwhile.'**
  String get vidQueueBody;

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 person} other{{count} people}}'**
  String vidPeople(int count);

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'This site has no published Safety Plan baseline yet.'**
  String get vidNoBaseline;

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'Baseline v{version}'**
  String vidBaseline(String version);

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'Show'**
  String get vidShow;

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'Active videos'**
  String get vidActiveVideos;

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'{count} in the library'**
  String vidInLibrary(int count);

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'Archived videos'**
  String get vidArchivedVideos;

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'{count} kept with their history'**
  String vidKeptWithHistory(int count);

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'Prepare a video'**
  String get vidPrepare;

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'Not published'**
  String get vidNotPublished;

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'Published v{version} ({languages})'**
  String vidPublishedVersion(String version, String languages);

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'Plan changed (v{version}) — needs a new version'**
  String vidPlanChanged(String version);

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'Archived'**
  String get vidArchived;

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'Archived: {reason}'**
  String vidArchivedReason(String reason);

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'Activities'**
  String get vidActivities;

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'Has a video'**
  String get vidHasVideo;

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'Prepared. Add the description and objectives, and upload the English and/or Kiswahili file next.'**
  String get vidPreparedToast;

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'{language} video uploaded.'**
  String vidLangUploaded(String language);

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'{language} YouTube link added.'**
  String vidLangLinkAdded(String language);

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'Linked. Send it for review when it is ready.'**
  String get vidLinkedToast;

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'Details saved.'**
  String get vidDetailsSaved;

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'Restore to the library'**
  String get vidRestoreTitle;

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'Archive this video'**
  String get vidArchiveTitle;

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'Reason'**
  String get vidReason;

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'Restore'**
  String get vidRestore;

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'Archive'**
  String get vidArchive;

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'Restored to the active library.'**
  String get vidRestored;

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'Archived. Its versions and history are kept.'**
  String get vidArchivedToast;

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'Approval recorded.'**
  String get vidApprovalRecorded;

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'Rejection recorded.'**
  String get vidRejectionRecorded;

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'Approve shared work-type coverage?'**
  String get vidShareTitle;

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'This Safety Officer approval lets this current video version satisfy matching briefing requirements at other project sites. It applies only to these categories derived from the approved Safety Plan brief:\n\n{keys}\n\nA replacement version will need a new approval.'**
  String vidShareBody(String keys);

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'Approve sharing'**
  String get vidApproveSharing;

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'Shared work-type coverage approved.'**
  String get vidShareApproved;

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'Safety video'**
  String get vidSafetyVideo;

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'Could not load the video.'**
  String get vidLoadFailed;

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'Library video — not yet linked to activities'**
  String get vidLibraryNotLinked;

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'Link to adopted activities'**
  String get vidLinkAdopted;

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'Upload the file or add the YouTube link below, add the description, then link it to the activities of a published Safety Plan it briefs. It is sent for review only after linking.'**
  String get vidLinkCardBody;

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'Link to activities'**
  String get vidLinkToActivities;

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'The Safety Plan changed this content'**
  String get vidPlanChangedTitle;

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'A newer baseline changed the hazards or controls this video teaches. Prepare a new version; people on the changed activity need a new briefing.'**
  String get vidPlanChangedBody;

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'{reason}. Out of the active library; every version, decision and history entry is kept.'**
  String vidArchivedBody(String reason);

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'New version prepared from the current plan.'**
  String get vidNewVersionToast;

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'New version'**
  String get vidNewVersion;

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'History'**
  String get vidHistory;

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'Version {version}'**
  String vidVersion(String version);

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'Briefed from plan v{version}'**
  String vidBriefedFrom(String version);

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'No description yet'**
  String get vidNoDescription;

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'Objective: {objective}'**
  String vidObjective(String objective);

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'{language}: no video'**
  String vidLangNoVideo(String language);

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'{language}: YouTube link {url} ({seconds} s)'**
  String vidLangLink(String language, String url, int seconds);

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'{language}: uploaded file {file} ({seconds} s)'**
  String vidLangFile(String language, String file, int seconds);

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'Activity: {name}'**
  String vidActivity(String name);

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'Hazard: {hazard} — controls: {controls}'**
  String vidHazard(String hazard, String controls);

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'{count} source citations from the approved plan'**
  String vidCitations(int count);

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'Approved'**
  String get vidApprovedWord;

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'{decision} by {decider} after in-person review by {reviewer} ({capacity}) on {at}'**
  String vidDecisionLine(
    String decision,
    String decider,
    String reviewer,
    String capacity,
    String at,
  );

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'Safety Officer approved cross-project coverage: {keys}'**
  String vidSharedCoverage(String keys);

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'Withdrawn: {reason}'**
  String vidWithdrawnReason(String reason);

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'Edit description and objectives'**
  String get vidEditDetails;

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'Add description and objectives'**
  String get vidAddDetails;

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'Upload {language} file'**
  String vidUploadLangFile(String language);

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'Replace with {language} file'**
  String vidReplaceLangFile(String language);

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'Add {language} YouTube link'**
  String vidAddLangLink(String language);

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'Replace with {language} YouTube link'**
  String vidReplaceLangLink(String language);

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'Sent for in-person review.'**
  String get vidSentForReview;

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'Send for in-person review'**
  String get vidSendForReview;

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'Record decision'**
  String get vidRecordDecision;

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'Published.'**
  String get vidPublishedToast;

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'Publish'**
  String get vidPublish;

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'Approve cross-project reuse'**
  String get vidApproveReuse;

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'Withdraw version {version}'**
  String vidWithdrawTitle(String version);

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'Reason (e.g. a factual safety error)'**
  String get vidWithdrawReason;

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'Withdraw'**
  String get vidWithdraw;

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'Withdrawn. Briefings it met are outstanding again.'**
  String get vidWithdrawnToast;

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'Video title'**
  String get vidTitleLabel;

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'Language'**
  String get vidLanguage;

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'Source'**
  String get vidSource;

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'A video file from this device'**
  String get vidSourceFile;

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'MP4 or WebM, e.g. a licensed stock video'**
  String get vidSourceFileHint;

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'A YouTube link'**
  String get vidSourceLink;

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'Shorts or video — stored as a link'**
  String get vidSourceLinkHint;

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'Next: the YouTube link'**
  String get vidNextLink;

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'Next: choose the file'**
  String get vidNextFile;

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'No site has a published Safety Plan yet. Link the video once the plan is published.'**
  String get vidNoPublishedSite;

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'This site has no adopted activities in its current published baseline.'**
  String get vidNoAdopted;

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'Every eligible activity already has a video. Open its linked video to add a new version.'**
  String get vidAllHaveVideo;

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'An activity must be verified, unblocked, and have an active AHA hazard in the current published baseline. Site-wide AHAs count; an uploaded document or draft amendment does not count until published.'**
  String get vidEligibility;

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'Activities this video briefs'**
  String get vidActivitiesBriefs;

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'Link'**
  String get vidLink;

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'Upload the {language} video'**
  String vdUploadLangVideo(String language);

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'Choose an MP4 or WebM file'**
  String get vdChooseFile;

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'Playing time (10 seconds to 30 minutes)'**
  String get vdPlayingTimeRange;

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'Minutes'**
  String get vdMinutes;

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'Seconds'**
  String get vdSeconds;

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'Upload'**
  String get vdUpload;

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'Decision on version {version}'**
  String vdDecisionTitle(String version);

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'Record the in-person review of THIS version ({languages}) by the CEO/Project Manager or the Quality Analyst — either is enough. You record the formal platform decision; your name and the time are added by the server.'**
  String vdDecisionBody(String languages);

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'and'**
  String get vdAnd;

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'Decision'**
  String get vdDecision;

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'Approve'**
  String get vdApprove;

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'Reject'**
  String get vdReject;

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'Who reviewed it in person'**
  String get vdWhoReviewed;

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'Reviewer\'s name'**
  String get vdReviewerName;

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'When was the in-person review?'**
  String get vdWhen;

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'Reviewed {when}'**
  String vdReviewedAt(String when);

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'Reason for rejection'**
  String get vdRejectReason;

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'Note (optional)'**
  String get vdNote;

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'Prepare a safety video'**
  String get vdPrepareTitle;

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'The brief is built from the approved Safety Plan: the activity\'s AHAs, hazards, controls and PPE, with their source citations. Nothing is added that the plan does not contain.'**
  String get vdPrepareBody;

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'Activities it covers'**
  String get vdActivitiesCovers;

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'Prepare'**
  String get vdPrepare;

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'Version {version} details'**
  String vdDetailsTitle(String version);

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'Say what the video covers and what a worker should be able to do after watching it. Both are needed before it can be sent for in-person review.'**
  String get vdDetailsBody;

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'Learning objectives — one per line (1 to 10)'**
  String get vdObjectivesLabel;

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'{count} of 10'**
  String vdObjectivesCount(int count);

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'Save details'**
  String get vdSaveDetails;

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'Add a YouTube link ({language})'**
  String vdLinkTitle(String language);

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'YouTube Shorts or video link'**
  String get vdLinkLabel;

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'Playing time (seconds)'**
  String get vdPlayingSeconds;

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'Workers watch it on YouTube and confirm watching all of it; that confirmation is recorded as their own declaration.'**
  String get vdLinkBody;

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'Its licence or terms allow JVA Safety to use it for briefings'**
  String get vdPermitted;

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'Add link'**
  String get vdAddLink;

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'The video could not be played on this device.'**
  String get pvCannotPlay;

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'Watch on YouTube'**
  String get pvWatchYouTube;

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'Loading the video…'**
  String get pvLoading;

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'Pause'**
  String get pvPause;

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'Play'**
  String get pvPlay;

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'Watching here does not complete a briefing. Assigned briefings are watched and acknowledged in Briefings.'**
  String get pvNote;

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'Learning concerns are operational records about workers, reviewed by the Safety Officer. They are not part of the system administration role.'**
  String get lcAdminOnly;

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'Your own questions and concerns are on the Briefings screen.'**
  String get lcWorker;

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'About safety videos and in-person briefings'**
  String get lcSubtitle;

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'Back to Briefings'**
  String get lcBack;

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'Could not load concerns.'**
  String get lcLoadFailed;

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'No questions or concerns.'**
  String get lcEmpty;

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'Answered'**
  String get lcAnswered;

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'Needs {language}'**
  String lcNeeds(String language);

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'From {name}'**
  String lcFrom(String name);

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'Answer'**
  String get lcAnswer;

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'Your answer'**
  String get lcYourAnswer;

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'Learning-content issues'**
  String get ciTitle;

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'Could not load the issues.'**
  String get ciLoadFailed;

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'No learning-content issues.'**
  String get ciEmpty;

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'Open — a Safety Officer closes it'**
  String get ciOpen;

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'Video: {title}'**
  String ciVideo(String title);

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'Admin: {text}'**
  String ciAdmin(String text);

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'Closed by the Safety Officer: {note}'**
  String ciClosedBy(String note);

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'Respond to the content issue'**
  String get ciRespondTitle;

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'What will be done'**
  String get ciWhatDone;

  /// Phase 3c: safety video library, questions and concerns.
  ///
  /// In en, this message translates to:
  /// **'Respond'**
  String get ciRespond;

  /// Phase 3c: Daily Pre-Start Check.
  ///
  /// In en, this message translates to:
  /// **'Daily Pre-Start Check'**
  String get preStartTitle;

  /// Phase 3c: Daily Pre-Start Check.
  ///
  /// In en, this message translates to:
  /// **'Before you start work today'**
  String get preStartBeforeToday;

  /// Phase 3c: Daily Pre-Start Check.
  ///
  /// In en, this message translates to:
  /// **'Before you start work at {site}'**
  String preStartBeforeAtSite(String site);

  /// Phase 3c: Daily Pre-Start Check.
  ///
  /// In en, this message translates to:
  /// **'Answer every question honestly. If something is not right, say whether you fixed it.'**
  String get preStartIntro;

  /// Phase 3c: Daily Pre-Start Check.
  ///
  /// In en, this message translates to:
  /// **'HIGH RISK'**
  String get preStartHighRisk;

  /// Phase 3c: Daily Pre-Start Check.
  ///
  /// In en, this message translates to:
  /// **'Yes'**
  String get preStartYes;

  /// Phase 3c: Daily Pre-Start Check.
  ///
  /// In en, this message translates to:
  /// **'No'**
  String get preStartNo;

  /// Phase 3c: Daily Pre-Start Check.
  ///
  /// In en, this message translates to:
  /// **'No — I fixed it'**
  String get preStartAnswerFixed;

  /// Phase 3c: Daily Pre-Start Check.
  ///
  /// In en, this message translates to:
  /// **'No — I can\'t fix it'**
  String get preStartAnswerCannotFix;

  /// Phase 3c: Daily Pre-Start Check.
  ///
  /// In en, this message translates to:
  /// **'What did you fix?'**
  String get preStartWhatFixed;

  /// Phase 3c: Daily Pre-Start Check.
  ///
  /// In en, this message translates to:
  /// **'What is wrong?'**
  String get preStartWhatWrong;

  /// Phase 3c: Daily Pre-Start Check.
  ///
  /// In en, this message translates to:
  /// **'{done} of {total} answered'**
  String preStartAnswered(int done, int total);

  /// Phase 3c: Daily Pre-Start Check.
  ///
  /// In en, this message translates to:
  /// **'So far: {outcome}'**
  String preStartSoFar(String outcome);

  /// Phase 3c: Daily Pre-Start Check.
  ///
  /// In en, this message translates to:
  /// **'Submit Check'**
  String get preStartSubmit;

  /// Phase 3c: Daily Pre-Start Check.
  ///
  /// In en, this message translates to:
  /// **'No signal - your check is saved on this phone and will be sent automatically when the signal comes back.'**
  String get preStartSavedNote;

  /// Phase 3c: Daily Pre-Start Check.
  ///
  /// In en, this message translates to:
  /// **'There is no signal, so your Foreman has NOT been told yet. Go and tell them in person now. Do not start this work until they have spoken with you.'**
  String get preStartStopOffline;

  /// Phase 3c: Daily Pre-Start Check.
  ///
  /// In en, this message translates to:
  /// **'Your Foreman has been told. Do not start this work until they have spoken with you.'**
  String get preStartStopOnline;

  /// Phase 3c: Daily Pre-Start Check.
  ///
  /// In en, this message translates to:
  /// **'Your scheduled work today'**
  String get preStartScheduleTitle;

  /// Phase 3c: Daily Pre-Start Check.
  ///
  /// In en, this message translates to:
  /// **'STOP WORK — do not start'**
  String get preStartStopWorkDoNotStart;

  /// Phase 3c: Daily Pre-Start Check.
  ///
  /// In en, this message translates to:
  /// **'{count} open hazard(s) at your site'**
  String preStartOpenHazards(int count);

  /// Phase 3c: Daily Pre-Start Check.
  ///
  /// In en, this message translates to:
  /// **'{count} corrective action(s) assigned to you are open'**
  String preStartMyOpenActions(int count);

  /// Phase 3c: Daily Pre-Start Check.
  ///
  /// In en, this message translates to:
  /// **'This Pre-Start Check was for {date} and could not be sent that day. Please do today\'s check.'**
  String preStartErrorOldCheck(String date);

  /// Phase 3c: Daily Pre-Start Check.
  ///
  /// In en, this message translates to:
  /// **'You have already completed today\'s Pre-Start Check.'**
  String get preStartErrorAlreadyDone;

  /// Phase 3c: Daily Pre-Start Check.
  ///
  /// In en, this message translates to:
  /// **'Please say what you fixed, or what is wrong, for every \"No\" answer.'**
  String get preStartErrorNoteNeeded;

  /// Phase 3c: Daily Pre-Start Check.
  ///
  /// In en, this message translates to:
  /// **'Today\'s questions have changed. Please reopen the check and try again.'**
  String get preStartErrorQuestionsChanged;

  /// Phase 3c: Daily Pre-Start Check.
  ///
  /// In en, this message translates to:
  /// **'The Daily Pre-Start Check is completed by workers.'**
  String get preStartErrorWorkersOnly;

  /// Phase 3c: Daily Pre-Start Check.
  ///
  /// In en, this message translates to:
  /// **'You have no scheduled work today, so there is no Pre-Start Check to do. Your Site Manager\'s weekly schedule sets your work.'**
  String get preStartErrorNoWork;

  /// Phase 3c: Daily Pre-Start Check.
  ///
  /// In en, this message translates to:
  /// **'No signal. Open the app once with signal each morning so the Pre-Start questions are on your phone, then you can do today\'s check without signal.'**
  String get preStartErrorNoSignalLoad;

  /// Phase 3c: Daily Pre-Start Check.
  ///
  /// In en, this message translates to:
  /// **'No signal, and this could not be saved on this phone. Please try again once you have signal.'**
  String get preStartErrorNotSavedOnPhone;

  /// Phase 3c: Daily Pre-Start Check.
  ///
  /// In en, this message translates to:
  /// **'Your check could not be sent. Please try again.'**
  String get preStartErrorGeneric;

  /// Phase 3c: Daily Pre-Start Check.
  ///
  /// In en, this message translates to:
  /// **'Helmet'**
  String get preStartPicHelmet;

  /// Phase 3c: Daily Pre-Start Check.
  ///
  /// In en, this message translates to:
  /// **'Hi-vis vest'**
  String get preStartPicHiVis;

  /// Phase 3c: Daily Pre-Start Check.
  ///
  /// In en, this message translates to:
  /// **'Safety boots'**
  String get preStartPicBoots;

  /// Phase 3c: Daily Pre-Start Check.
  ///
  /// In en, this message translates to:
  /// **'Gloves'**
  String get preStartPicGloves;

  /// Phase 3c: Daily Pre-Start Check.
  ///
  /// In en, this message translates to:
  /// **'Eye protection'**
  String get preStartPicEyes;

  /// Phase 3c: Daily Pre-Start Check.
  ///
  /// In en, this message translates to:
  /// **'Cords & plugs'**
  String get preStartPicCords;

  /// Phase 3c: Daily Pre-Start Check.
  ///
  /// In en, this message translates to:
  /// **'Hand & power tools'**
  String get preStartPicTools;

  /// Phase 3c: Daily Pre-Start Check.
  ///
  /// In en, this message translates to:
  /// **'Machinery'**
  String get preStartPicMachinery;

  /// Phase 3c: Daily Pre-Start Check.
  ///
  /// In en, this message translates to:
  /// **'Barriers'**
  String get preStartPicBarriers;

  /// Phase 3c: Daily Pre-Start Check.
  ///
  /// In en, this message translates to:
  /// **'Hazards'**
  String get preStartPicHazards;

  /// Phase 3c: Daily Pre-Start Check.
  ///
  /// In en, this message translates to:
  /// **'Tidy area'**
  String get preStartPicTidy;

  /// Phase 3c: Daily Pre-Start Check.
  ///
  /// In en, this message translates to:
  /// **'Exit route'**
  String get preStartPicExit;

  /// Phase 3c: Daily Pre-Start Check.
  ///
  /// In en, this message translates to:
  /// **'Assembly point'**
  String get preStartPicAssembly;

  /// Phase 3c: Daily Pre-Start Check.
  ///
  /// In en, this message translates to:
  /// **'Extinguisher'**
  String get preStartPicExtinguisher;

  /// Phase 3c: Daily Pre-Start Check.
  ///
  /// In en, this message translates to:
  /// **'First aid'**
  String get preStartPicFirstAid;

  /// Phase 3c: Daily Pre-Start Check.
  ///
  /// In en, this message translates to:
  /// **'Rested'**
  String get preStartPicRested;

  /// Phase 3c: Daily Pre-Start Check.
  ///
  /// In en, this message translates to:
  /// **'Not unwell'**
  String get preStartPicNotUnwell;

  /// Phase 3c: Daily Pre-Start Check.
  ///
  /// In en, this message translates to:
  /// **'No alcohol / drugs'**
  String get preStartPicNoAlcohol;

  /// Phase 3c: Daily Pre-Start Check.
  ///
  /// In en, this message translates to:
  /// **'Controls in place'**
  String get preStartPicControls;

  /// Phase 3c: Daily Pre-Start Check.
  ///
  /// In en, this message translates to:
  /// **'Working at height'**
  String get preStartPicHeight;

  /// Phase 3c: Daily Pre-Start Check.
  ///
  /// In en, this message translates to:
  /// **'Electrical'**
  String get preStartPicElectrical;

  /// Phase 3c: Daily Pre-Start Check.
  ///
  /// In en, this message translates to:
  /// **'Fire / hot work'**
  String get preStartPicFire;

  /// Phase 3c: Daily Pre-Start Check.
  ///
  /// In en, this message translates to:
  /// **'Excavation'**
  String get preStartPicExcavation;

  /// Phase 3c: Daily Pre-Start Check.
  ///
  /// In en, this message translates to:
  /// **'Confined space'**
  String get preStartPicConfined;

  /// Phase 3c: Daily Pre-Start Check.
  ///
  /// In en, this message translates to:
  /// **'Lifting'**
  String get preStartPicLifting;

  /// Phase 3c: Daily Pre-Start Check.
  ///
  /// In en, this message translates to:
  /// **'Hazardous substances'**
  String get preStartPicSubstances;

  /// Phase 3c: Daily Pre-Start Check.
  ///
  /// In en, this message translates to:
  /// **'Hearing protection'**
  String get preStartPicHearing;

  /// Phase 3c: Daily Pre-Start Check.
  ///
  /// In en, this message translates to:
  /// **'Vehicles & plant'**
  String get preStartPicVehicles;

  /// A picture caption in Pre-Start and crew briefings
  ///
  /// In en, this message translates to:
  /// **'Hand tools'**
  String get preStartPicHandTools;

  /// A picture caption in Pre-Start and crew briefings
  ///
  /// In en, this message translates to:
  /// **'Harness'**
  String get preStartPicHarness;

  /// A picture caption in Pre-Start and crew briefings
  ///
  /// In en, this message translates to:
  /// **'Dust mask'**
  String get preStartPicMask;

  /// A picture caption in Pre-Start and crew briefings
  ///
  /// In en, this message translates to:
  /// **'Work clothes'**
  String get preStartPicClothes;

  /// A picture caption in Pre-Start and crew briefings
  ///
  /// In en, this message translates to:
  /// **'Falling objects'**
  String get preStartPicFallingObjects;

  /// A picture caption in Pre-Start and crew briefings
  ///
  /// In en, this message translates to:
  /// **'Dust & fumes'**
  String get preStartPicFumes;

  /// A picture caption in Pre-Start and crew briefings
  ///
  /// In en, this message translates to:
  /// **'Sharp edges'**
  String get preStartPicSharp;

  /// A picture caption in Pre-Start and crew briefings
  ///
  /// In en, this message translates to:
  /// **'Slips & trips'**
  String get preStartPicSlips;

  /// A picture caption in Pre-Start and crew briefings
  ///
  /// In en, this message translates to:
  /// **'Heavy loads'**
  String get preStartPicHeavy;

  /// A picture caption in Pre-Start and crew briefings
  ///
  /// In en, this message translates to:
  /// **'Sun & heat'**
  String get preStartPicHeat;

  /// Phase 3c: offline outbox and shared ChoiceList.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 entry could not be sent - tap to see why} other{{count} entries could not be sent - tap to see why}}'**
  String outboxFailed(int count);

  /// Phase 3c: offline outbox and shared ChoiceList.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 entry saved on this phone - sending} other{{count} entries saved on this phone - sending}}'**
  String outboxWaitingSending(int count);

  /// Phase 3c: offline outbox and shared ChoiceList.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 entry saved on this phone - will send when the signal comes back} other{{count} entries saved on this phone - will send when the signal comes back}}'**
  String outboxWaitingOffline(int count);

  /// Phase 3c: offline outbox and shared ChoiceList.
  ///
  /// In en, this message translates to:
  /// **'No signal - keep working. Entries are saved on this phone and sent later.'**
  String get outboxNoSignal;

  /// Phase 3c: offline outbox and shared ChoiceList.
  ///
  /// In en, this message translates to:
  /// **'Everything has been sent.'**
  String get outboxAllSent;

  /// Phase 3c: offline outbox and shared ChoiceList.
  ///
  /// In en, this message translates to:
  /// **'These are sent automatically, oldest first, as soon as there is signal. Keep the app open or open it again later.'**
  String get outboxSheetBody;

  /// Phase 3c: offline outbox and shared ChoiceList.
  ///
  /// In en, this message translates to:
  /// **'{label} (with photo)'**
  String outboxWithPhoto(String label);

  /// Phase 3c: offline outbox and shared ChoiceList.
  ///
  /// In en, this message translates to:
  /// **'Remove'**
  String get outboxRemove;

  /// Phase 3c: offline outbox and shared ChoiceList.
  ///
  /// In en, this message translates to:
  /// **'Keep'**
  String get outboxKeep;

  /// Phase 3c: offline outbox and shared ChoiceList.
  ///
  /// In en, this message translates to:
  /// **'Remove \"{label}\" from this phone? It will not be sent.'**
  String outboxRemoveConfirm(String label);

  /// Phase 3c: offline outbox and shared ChoiceList.
  ///
  /// In en, this message translates to:
  /// **'The safety service refused this entry.'**
  String get outboxRefused;

  /// Phase 3c: offline outbox and shared ChoiceList.
  ///
  /// In en, this message translates to:
  /// **'No signal, and not enough space on this phone to keep the photo. Try again without the photo, or once you have signal.'**
  String get outboxNoSpacePhoto;

  /// Phase 3c: offline outbox and shared ChoiceList.
  ///
  /// In en, this message translates to:
  /// **'Start today\'s meeting'**
  String get outboxLabelStartMeeting;

  /// Phase 3c: offline outbox and shared ChoiceList.
  ///
  /// In en, this message translates to:
  /// **'Supplementary briefing - {topic}'**
  String outboxLabelSupplementaryBriefing(String topic);

  /// Phase 3c: offline outbox and shared ChoiceList.
  ///
  /// In en, this message translates to:
  /// **'Meeting attendance'**
  String get outboxLabelMeetingAttendance;

  /// Phase 3c: offline outbox and shared ChoiceList.
  ///
  /// In en, this message translates to:
  /// **'Meeting concern'**
  String get outboxLabelMeetingConcern;

  /// Phase 3c: offline outbox and shared ChoiceList.
  ///
  /// In en, this message translates to:
  /// **'Meeting point - {title}'**
  String outboxLabelMeetingPoint(String title);

  /// Phase 3c: offline outbox and shared ChoiceList.
  ///
  /// In en, this message translates to:
  /// **'Remove meeting point'**
  String get outboxLabelRemoveMeetingPoint;

  /// Phase 3c: offline outbox and shared ChoiceList.
  ///
  /// In en, this message translates to:
  /// **'Incident report'**
  String get outboxLabelIncident;

  /// Phase 3c: offline outbox and shared ChoiceList.
  ///
  /// In en, this message translates to:
  /// **'Hazard report'**
  String get outboxLabelHazard;

  /// Stop Work screens.
  ///
  /// In en, this message translates to:
  /// **'Stop Work'**
  String get outboxLabelStopWork;

  /// Phase 3c: offline outbox and shared ChoiceList.
  ///
  /// In en, this message translates to:
  /// **'Near-miss report'**
  String get outboxLabelNearMiss;

  /// Phase 3c: offline outbox and shared ChoiceList.
  ///
  /// In en, this message translates to:
  /// **'Inspection answer'**
  String get outboxLabelInspectionAnswer;

  /// Phase 3c: offline outbox and shared ChoiceList.
  ///
  /// In en, this message translates to:
  /// **'Inspection submitted'**
  String get outboxLabelInspectionSubmitted;

  /// Phase 3c: offline outbox and shared ChoiceList.
  ///
  /// In en, this message translates to:
  /// **'Notification opened'**
  String get outboxLabelNotificationOpened;

  /// Phase 3c: offline outbox and shared ChoiceList.
  ///
  /// In en, this message translates to:
  /// **'Video watched (declared)'**
  String get outboxLabelVideoWatched;

  /// Phase 3c: offline outbox and shared ChoiceList.
  ///
  /// In en, this message translates to:
  /// **'Video playback'**
  String get outboxLabelVideoPlayback;

  /// Phase 3c: offline outbox and shared ChoiceList.
  ///
  /// In en, this message translates to:
  /// **'Briefing acknowledgement'**
  String get outboxLabelBriefingAck;

  /// Phase 3c: offline outbox and shared ChoiceList.
  ///
  /// In en, this message translates to:
  /// **'Video acknowledgement'**
  String get outboxLabelVideoAck;

  /// Phase 3c: offline outbox and shared ChoiceList.
  ///
  /// In en, this message translates to:
  /// **'Search'**
  String get choiceSearch;

  /// Phase 3c: offline outbox and shared ChoiceList.
  ///
  /// In en, this message translates to:
  /// **'Nothing matches your search.'**
  String get choiceNoMatch;

  /// Phase 3c: offline outbox and shared ChoiceList.
  ///
  /// In en, this message translates to:
  /// **'Tap the chosen one again to unselect it.'**
  String get choiceTapAgain;

  /// Phase 3c: notifications and camera.
  ///
  /// In en, this message translates to:
  /// **'Notifications are available once your account has an organization.'**
  String get notifNoOrg;

  /// Phase 3c: notifications and camera.
  ///
  /// In en, this message translates to:
  /// **'{count} unread'**
  String notifUnread(int count);

  /// Phase 3c: notifications and camera.
  ///
  /// In en, this message translates to:
  /// **'All caught up'**
  String get notifAllCaughtUp;

  /// Phase 3c: notifications and camera.
  ///
  /// In en, this message translates to:
  /// **'Mark all read'**
  String get notifMarkAllRead;

  /// Phase 3c: notifications and camera.
  ///
  /// In en, this message translates to:
  /// **'No notifications yet.'**
  String get notifNone;

  /// Phase 3c: notifications and camera.
  ///
  /// In en, this message translates to:
  /// **'All ({count})'**
  String notifFilterAll(int count);

  /// Phase 3c: notifications and camera.
  ///
  /// In en, this message translates to:
  /// **'Unread ({count})'**
  String notifFilterUnread(int count);

  /// Notifications page: what is listed.
  ///
  /// In en, this message translates to:
  /// **'Safety alerts ({count})'**
  String notifGroupAlerts(int count);

  /// Notifications page: what is listed.
  ///
  /// In en, this message translates to:
  /// **'Crew briefings ({count})'**
  String notifGroupBriefings(int count);

  /// Notifications page: what is listed.
  ///
  /// In en, this message translates to:
  /// **'Other ({count})'**
  String notifGroupOther(int count);

  /// Notifications page: what is listed.
  ///
  /// In en, this message translates to:
  /// **'Read all'**
  String get notifReadAll;

  /// Phase 3c: notifications and camera.
  ///
  /// In en, this message translates to:
  /// **'No unread notifications — you are all caught up.'**
  String get notifNoUnread;

  /// Phase 3c: notifications and camera.
  ///
  /// In en, this message translates to:
  /// **'New'**
  String get notifNew;

  /// Phase 3c: notifications and camera.
  ///
  /// In en, this message translates to:
  /// **'{count} new'**
  String notifDayNew(int count);

  /// Phase 3c: notifications and camera.
  ///
  /// In en, this message translates to:
  /// **'Today'**
  String get notifToday;

  /// Phase 3c: notifications and camera.
  ///
  /// In en, this message translates to:
  /// **'Yesterday'**
  String get notifYesterday;

  /// Phase 3c: notifications and camera.
  ///
  /// In en, this message translates to:
  /// **'now'**
  String get notifNow;

  /// Phase 3c: notifications and camera.
  ///
  /// In en, this message translates to:
  /// **'Could not update your notifications. Please try again.'**
  String get notifUpdateFailed;

  /// Phase 3c: notifications and camera.
  ///
  /// In en, this message translates to:
  /// **'Safety Alert'**
  String get notifTypeSafetyAlert;

  /// Phase 3c: notifications and camera.
  ///
  /// In en, this message translates to:
  /// **'Corrective Action'**
  String get notifTypeCorrectiveAction;

  /// Phase 3c: notifications and camera.
  ///
  /// In en, this message translates to:
  /// **'Safety Meeting'**
  String get notifTypeSafetyMeeting;

  /// Phase 3c: notifications and camera.
  ///
  /// In en, this message translates to:
  /// **'Safety Briefing'**
  String get notifTypeSafetyBriefing;

  /// Phase 3c: notifications and camera.
  ///
  /// In en, this message translates to:
  /// **'Hazard'**
  String get notifTypeHazard;

  /// Phase 3c: notifications and camera.
  ///
  /// In en, this message translates to:
  /// **'Incident'**
  String get notifTypeIncident;

  /// Phase 3c: notifications and camera.
  ///
  /// In en, this message translates to:
  /// **'Inspection'**
  String get notifTypeInspection;

  /// Phase 3c: notifications and camera.
  ///
  /// In en, this message translates to:
  /// **'Risk Assessment'**
  String get notifTypeRiskAssessment;

  /// Phase 3c: notifications and camera.
  ///
  /// In en, this message translates to:
  /// **'System'**
  String get notifTypeSystem;

  /// Phase 3c: notifications and camera.
  ///
  /// In en, this message translates to:
  /// **'Stop Work'**
  String get notifTypeStopWork;

  /// Stop Work screens.
  ///
  /// In en, this message translates to:
  /// **'Where work is stopped, and what must be done before it resumes.'**
  String get stopWorkSubtitle;

  /// Stop Work screens.
  ///
  /// In en, this message translates to:
  /// **'{count} stopped now'**
  String stopWorkActiveChip(int count);

  /// Stop Work screens.
  ///
  /// In en, this message translates to:
  /// **'Record a Stop Work'**
  String get stopWorkRecord;

  /// Stop Work screens.
  ///
  /// In en, this message translates to:
  /// **'Stop the work on site first. Then record it here.'**
  String get stopWorkRecordSubtitle;

  /// Stop Work screens.
  ///
  /// In en, this message translates to:
  /// **'Stopped now'**
  String get stopWorkSectionActive;

  /// Stop Work screens.
  ///
  /// In en, this message translates to:
  /// **'Work resumed'**
  String get stopWorkSectionPast;

  /// Stop Work screens.
  ///
  /// In en, this message translates to:
  /// **'No work is stopped.'**
  String get stopWorkNoneActive;

  /// Stop Work screens.
  ///
  /// In en, this message translates to:
  /// **'Could not load Stop Work records.'**
  String get stopWorkLoadFailed;

  /// Stop Work screens.
  ///
  /// In en, this message translates to:
  /// **'Work stopped'**
  String get stopWorkStatusStopped;

  /// Stop Work screens.
  ///
  /// In en, this message translates to:
  /// **'Resumed'**
  String get stopWorkStatusResumed;

  /// Stop Work screens.
  ///
  /// In en, this message translates to:
  /// **'Low'**
  String get stopWorkSeverityLow;

  /// Stop Work screens.
  ///
  /// In en, this message translates to:
  /// **'Medium'**
  String get stopWorkSeverityMedium;

  /// Stop Work screens.
  ///
  /// In en, this message translates to:
  /// **'High'**
  String get stopWorkSeverityHigh;

  /// Stop Work screens.
  ///
  /// In en, this message translates to:
  /// **'Critical'**
  String get stopWorkSeverityCritical;

  /// Stop Work screens.
  ///
  /// In en, this message translates to:
  /// **'The whole site'**
  String get stopWorkWholeSite;

  /// Stop Work screens.
  ///
  /// In en, this message translates to:
  /// **'One activity'**
  String get stopWorkOneActivity;

  /// Stop Work screens.
  ///
  /// In en, this message translates to:
  /// **'What must stop?'**
  String get stopWorkWhatStops;

  /// Stop Work screens.
  ///
  /// In en, this message translates to:
  /// **'Why is work stopped?'**
  String get stopWorkWhy;

  /// Stop Work screens.
  ///
  /// In en, this message translates to:
  /// **'What is unsafe, and what must not continue'**
  String get stopWorkWhyHint;

  /// Stop Work screens.
  ///
  /// In en, this message translates to:
  /// **'Describe why work is stopped.'**
  String get stopWorkWhyRequired;

  /// Stop Work screens.
  ///
  /// In en, this message translates to:
  /// **'How serious is it?'**
  String get stopWorkHowSerious;

  /// Stop Work screens.
  ///
  /// In en, this message translates to:
  /// **'Who called the stop?'**
  String get stopWorkWhoCalled;

  /// Stop Work screens.
  ///
  /// In en, this message translates to:
  /// **'I did'**
  String get stopWorkCalledByMe;

  /// Stop Work screens.
  ///
  /// In en, this message translates to:
  /// **'A Worker'**
  String get stopWorkCallerWorker;

  /// Stop Work screens.
  ///
  /// In en, this message translates to:
  /// **'A Foreman'**
  String get stopWorkCallerForeman;

  /// Stop Work screens.
  ///
  /// In en, this message translates to:
  /// **'The Site Manager'**
  String get stopWorkCallerSiteManager;

  /// Stop Work screens.
  ///
  /// In en, this message translates to:
  /// **'A Safety Officer'**
  String get stopWorkCallerSafetyOfficer;

  /// Stop Work screens.
  ///
  /// In en, this message translates to:
  /// **'A subcontractor'**
  String get stopWorkCallerSubcontractor;

  /// Stop Work screens.
  ///
  /// In en, this message translates to:
  /// **'A visitor'**
  String get stopWorkCallerVisitor;

  /// Stop Work screens.
  ///
  /// In en, this message translates to:
  /// **'The client'**
  String get stopWorkCallerClient;

  /// Stop Work screens.
  ///
  /// In en, this message translates to:
  /// **'Someone else'**
  String get stopWorkCallerOther;

  /// Stop Work: who called it
  ///
  /// In en, this message translates to:
  /// **'An occupant of the building'**
  String get stopWorkCallerOccupant;

  /// Stop Work screens.
  ///
  /// In en, this message translates to:
  /// **'Their name'**
  String get stopWorkCallerName;

  /// Stop Work screens.
  ///
  /// In en, this message translates to:
  /// **'Enter their name.'**
  String get stopWorkCallerNameRequired;

  /// Stop Work screens.
  ///
  /// In en, this message translates to:
  /// **'Their company (optional)'**
  String get stopWorkCallerCompany;

  /// Stop Work screens.
  ///
  /// In en, this message translates to:
  /// **'Stop Work recorded. The Safety Officer, the Site Manager and the site\'s Foremen are being told.'**
  String get stopWorkRecorded;

  /// Stop Work screens.
  ///
  /// In en, this message translates to:
  /// **'No signal - this is saved on this phone and will be sent by itself. Nobody has been told yet: keep the work stopped, and call the Safety Officer now.'**
  String get stopWorkSavedOffline;

  /// Stop Work screens.
  ///
  /// In en, this message translates to:
  /// **'Work stays stopped until a Safety Officer authorises it to resume.'**
  String get stopWorkKeepStopped;

  /// Stop Work screens.
  ///
  /// In en, this message translates to:
  /// **'Recorded by {name}'**
  String stopWorkRecordedBy(String name);

  /// Stop Work screens.
  ///
  /// In en, this message translates to:
  /// **'Called by {name} ({relationship})'**
  String stopWorkCalledBy(String name, String relationship);

  /// Stop Work screens.
  ///
  /// In en, this message translates to:
  /// **'Stopped automatically because of a serious or dangerous incident. The Foreman leads the headcount and the emergency response.'**
  String get stopWorkFromIncident;

  /// Stop Work screens.
  ///
  /// In en, this message translates to:
  /// **'Before work resumes'**
  String get stopWorkBeforeResuming;

  /// Stop Work screens.
  ///
  /// In en, this message translates to:
  /// **'No corrective actions are linked.'**
  String get stopWorkNoActions;

  /// Stop Work screens.
  ///
  /// In en, this message translates to:
  /// **'{count} corrective action(s) must be completed and verified first.'**
  String stopWorkActionCount(int count);

  /// Stop Work screens.
  ///
  /// In en, this message translates to:
  /// **'Link a corrective action'**
  String get stopWorkLinkAction;

  /// Stop Work screens.
  ///
  /// In en, this message translates to:
  /// **'Choose an open action at this site. Work cannot resume until it is completed and verified.'**
  String get stopWorkLinkHint;

  /// Stop Work screens.
  ///
  /// In en, this message translates to:
  /// **'There are no other open corrective actions at this site. Create one from the hazard or incident first.'**
  String get stopWorkNothingToLink;

  /// Stop Work screens.
  ///
  /// In en, this message translates to:
  /// **'Unlink'**
  String get stopWorkUnlink;

  /// Stop Work screens.
  ///
  /// In en, this message translates to:
  /// **'Why is this action being unlinked?'**
  String get stopWorkUnlinkTitle;

  /// Stop Work screens.
  ///
  /// In en, this message translates to:
  /// **'Reason'**
  String get stopWorkReason;

  /// Stop Work screens.
  ///
  /// In en, this message translates to:
  /// **'Authorise work to resume'**
  String get stopWorkResume;

  /// Stop Work screens.
  ///
  /// In en, this message translates to:
  /// **'Every linked corrective action must be completed and verified before you can authorise work to resume.'**
  String get stopWorkResumeBlocked;

  /// Stop Work screens.
  ///
  /// In en, this message translates to:
  /// **'Is it safe to resume?'**
  String get stopWorkResumeTitle;

  /// Stop Work screens.
  ///
  /// In en, this message translates to:
  /// **'Describe what you checked on site. The Site Manager and the site\'s Foremen are told that work may resume. This cannot be undone.'**
  String get stopWorkResumeBody;

  /// Stop Work screens.
  ///
  /// In en, this message translates to:
  /// **'What you checked'**
  String get stopWorkResumeNote;

  /// Stop Work screens.
  ///
  /// In en, this message translates to:
  /// **'{name} authorised work to resume'**
  String stopWorkResumedBy(String name);

  /// Stop Work screens.
  ///
  /// In en, this message translates to:
  /// **'Work may resume. The site has been told.'**
  String get stopWorkResumedDone;

  /// Stop Work screens.
  ///
  /// In en, this message translates to:
  /// **'Work stopped'**
  String get stopWorkKpi;

  /// Stop Work: what happened and the headcount
  ///
  /// In en, this message translates to:
  /// **'What happened'**
  String get stopWorkWhatHappened;

  /// Stop Work: what happened and the headcount
  ///
  /// In en, this message translates to:
  /// **'Not recorded yet'**
  String get stopWorkNotRecordedYet;

  /// Stop Work: what happened and the headcount
  ///
  /// In en, this message translates to:
  /// **'Was anyone in danger or hurt? Work cannot resume until this is answered.'**
  String get stopWorkNotRecordedBody;

  /// Stop Work: what happened and the headcount
  ///
  /// In en, this message translates to:
  /// **'Record what happened'**
  String get stopWorkRecordResponse;

  /// Stop Work: what happened and the headcount
  ///
  /// In en, this message translates to:
  /// **'Update what happened'**
  String get stopWorkUpdateResponse;

  /// Stop Work: what happened and the headcount
  ///
  /// In en, this message translates to:
  /// **'Was anyone in danger or hurt?'**
  String get stopWorkDangerQuestion;

  /// Stop Work: what happened and the headcount
  ///
  /// In en, this message translates to:
  /// **'People were in danger'**
  String get stopWorkDangerYes;

  /// Stop Work: what happened and the headcount
  ///
  /// In en, this message translates to:
  /// **'Nobody was in danger'**
  String get stopWorkDangerNo;

  /// Stop Work: what happened and the headcount
  ///
  /// In en, this message translates to:
  /// **'Yes'**
  String get stopWorkYes;

  /// Stop Work: what happened and the headcount
  ///
  /// In en, this message translates to:
  /// **'No'**
  String get stopWorkNo;

  /// Stop Work: what happened and the headcount
  ///
  /// In en, this message translates to:
  /// **'What was done?'**
  String get stopWorkWhatWasDone;

  /// Stop Work: what happened and the headcount
  ///
  /// In en, this message translates to:
  /// **'Everyone was moved to safety'**
  String get stopWorkDidEvacuate;

  /// Stop Work: what happened and the headcount
  ///
  /// In en, this message translates to:
  /// **'The area was closed off'**
  String get stopWorkDidClose;

  /// Stop Work: what happened and the headcount
  ///
  /// In en, this message translates to:
  /// **'First aid was given'**
  String get stopWorkDidFirstAid;

  /// Stop Work: what happened and the headcount
  ///
  /// In en, this message translates to:
  /// **'An ambulance was called'**
  String get stopWorkDidAmbulance;

  /// Stop Work: what happened and the headcount
  ///
  /// In en, this message translates to:
  /// **'The fire service was called'**
  String get stopWorkDidFire;

  /// Stop Work: what happened and the headcount
  ///
  /// In en, this message translates to:
  /// **'The police were called'**
  String get stopWorkDidPolice;

  /// Stop Work: what happened and the headcount
  ///
  /// In en, this message translates to:
  /// **'Power or machines were switched off'**
  String get stopWorkDidPower;

  /// Stop Work: what happened and the headcount
  ///
  /// In en, this message translates to:
  /// **'How many people were hurt?'**
  String get stopWorkHowManyHurt;

  /// Stop Work: what happened and the headcount
  ///
  /// In en, this message translates to:
  /// **'How many were taken to hospital?'**
  String get stopWorkHowManyHospital;

  /// Stop Work: what happened and the headcount
  ///
  /// In en, this message translates to:
  /// **'Which hospital?'**
  String get stopWorkHospitalName;

  /// Stop Work: what happened and the headcount
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{Nobody was hurt} =1{1 person was hurt} other{{count} people were hurt}}'**
  String stopWorkHurt(int count);

  /// Stop Work: what happened and the headcount
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 taken to hospital} other{{count} taken to hospital}}'**
  String stopWorkHospital(int count);

  /// Stop Work: what happened and the headcount
  ///
  /// In en, this message translates to:
  /// **'Anything else (optional)'**
  String get stopWorkResponseNote;

  /// Stop Work: what happened and the headcount
  ///
  /// In en, this message translates to:
  /// **'Do not write the names of people who were hurt. Report an incident for the details.'**
  String get stopWorkNoNames;

  /// Stop Work: what happened and the headcount
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get stopWorkSaveResponse;

  /// Stop Work: what happened and the headcount
  ///
  /// In en, this message translates to:
  /// **'Count my crew'**
  String get stopWorkCountMine;

  /// Stop Work: what happened and the headcount
  ///
  /// In en, this message translates to:
  /// **'Count the whole site'**
  String get stopWorkCountWhole;

  /// Stop Work: what happened and the headcount
  ///
  /// In en, this message translates to:
  /// **'Crew of {name}'**
  String stopWorkCountCrew(String name);

  /// Stop Work: what happened and the headcount
  ///
  /// In en, this message translates to:
  /// **'Whole site, counted by {name}'**
  String stopWorkCountSite(String name);

  /// Stop Work: what happened and the headcount
  ///
  /// In en, this message translates to:
  /// **'{here} of {expected} accounted for'**
  String stopWorkCounted(int here, int expected);

  /// Stop Work: what happened and the headcount
  ///
  /// In en, this message translates to:
  /// **'How many were at work?'**
  String get stopWorkExpected;

  /// Stop Work: what happened and the headcount
  ///
  /// In en, this message translates to:
  /// **'How many are accounted for?'**
  String get stopWorkAccounted;

  /// Stop Work: what happened and the headcount
  ///
  /// In en, this message translates to:
  /// **'Everyone is here'**
  String get stopWorkEveryoneHere;

  /// Stop Work: what happened and the headcount
  ///
  /// In en, this message translates to:
  /// **'This is more than were at work.'**
  String get stopWorkTooMany;

  /// Stop Work: what happened and the headcount
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 person is missing. Tell the emergency services.} other{{count} people are missing. Tell the emergency services.}}'**
  String stopWorkMissing(int count);

  /// Stop Work: what happened and the headcount
  ///
  /// In en, this message translates to:
  /// **'Who is missing, or where they were last seen (optional)'**
  String get stopWorkCountNote;

  /// Stop Work: what happened and the headcount
  ///
  /// In en, this message translates to:
  /// **'Save headcount'**
  String get stopWorkSaveCount;

  /// Stop Work: what happened and the headcount
  ///
  /// In en, this message translates to:
  /// **'Headcount saved.'**
  String get stopWorkCountSaved;

  /// Stop Work: what happened and the headcount
  ///
  /// In en, this message translates to:
  /// **'Saved.'**
  String get stopWorkResponseSaved;

  /// Stop Work: what happened and the headcount
  ///
  /// In en, this message translates to:
  /// **'First record what happened.'**
  String get stopWorkNeedResponse;

  /// Stop Work: what happened and the headcount
  ///
  /// In en, this message translates to:
  /// **'First confirm that everyone is accounted for.'**
  String get stopWorkNeedCount;

  /// Stop Work: what happened and the headcount
  ///
  /// In en, this message translates to:
  /// **'Anyone can stop unsafe work: occupants, visitors and crew. Record it for someone who has no account.'**
  String get stopWorkAnyone;

  /// Stop Work: what happened and the headcount
  ///
  /// In en, this message translates to:
  /// **'Next: open this stop in the list and record what happened. Foremen count their crews.'**
  String get stopWorkNextStep;

  /// Phase 3c: notifications and camera.
  ///
  /// In en, this message translates to:
  /// **'No camera was found on this device.'**
  String get camNoCamera;

  /// Phase 3c: notifications and camera.
  ///
  /// In en, this message translates to:
  /// **'The camera could not be opened. Allow camera access for this site in your browser, or choose a photo instead.'**
  String get camCannotOpen;

  /// Phase 3c: notifications and camera.
  ///
  /// In en, this message translates to:
  /// **'Could not switch camera.'**
  String get camSwitchFailed;

  /// Phase 3c: notifications and camera.
  ///
  /// In en, this message translates to:
  /// **'The photo could not be taken. Please try again.'**
  String get camTakeFailed;

  /// Phase 3c: notifications and camera.
  ///
  /// In en, this message translates to:
  /// **'Switch camera'**
  String get camSwitch;

  /// Phase 3c: notifications and camera.
  ///
  /// In en, this message translates to:
  /// **'Choose a photo instead'**
  String get camChoosePhoto;

  /// Phase 3c: notifications and camera.
  ///
  /// In en, this message translates to:
  /// **'Take photo'**
  String get camTakePhoto;

  /// Phase 3c: notifications and camera.
  ///
  /// In en, this message translates to:
  /// **'Taking photo'**
  String get camTakingPhoto;

  /// Phase 3c: Analytics and Reports.
  ///
  /// In en, this message translates to:
  /// **'Analytics is available to Admins and Site Managers.'**
  String get anNoAccess;

  /// Phase 3c: Analytics and Reports.
  ///
  /// In en, this message translates to:
  /// **'Meetings, attendance, concerns, actions, alerts and learning at a glance.'**
  String get anSubtitle;

  /// Phase 3c: Analytics and Reports.
  ///
  /// In en, this message translates to:
  /// **'Date range'**
  String get anDateRange;

  /// Phase 3c: Analytics and Reports.
  ///
  /// In en, this message translates to:
  /// **'All dates'**
  String get anAllDates;

  /// Phase 3c: Analytics and Reports.
  ///
  /// In en, this message translates to:
  /// **'Clear date range'**
  String get anClearDates;

  /// Phase 3c: Analytics and Reports.
  ///
  /// In en, this message translates to:
  /// **'Choose your filters and tap Refresh to load the dashboard.'**
  String get anEmpty;

  /// Phase 3c: Analytics and Reports.
  ///
  /// In en, this message translates to:
  /// **'No data for the selected filters.'**
  String get anNoData;

  /// Phase 3c: Analytics and Reports.
  ///
  /// In en, this message translates to:
  /// **'Safety Meetings'**
  String get anSafetyMeetings;

  /// Phase 3c: Analytics and Reports.
  ///
  /// In en, this message translates to:
  /// **'Attendance'**
  String get anAttendance;

  /// Phase 3c: Analytics and Reports.
  ///
  /// In en, this message translates to:
  /// **'Meetings by site'**
  String get anMeetingsBySite;

  /// Phase 3c: Analytics and Reports.
  ///
  /// In en, this message translates to:
  /// **'Meetings by date'**
  String get anMeetingsByDate;

  /// Phase 3c: Analytics and Reports.
  ///
  /// In en, this message translates to:
  /// **'Attendance %'**
  String get anAttendancePercent;

  /// Phase 3c: Analytics and Reports.
  ///
  /// In en, this message translates to:
  /// **'Concerns by category'**
  String get anConcernsByCategory;

  /// Phase 3c: Analytics and Reports.
  ///
  /// In en, this message translates to:
  /// **'Completion Rate'**
  String get anCompletionRate;

  /// Phase 3c: Analytics and Reports.
  ///
  /// In en, this message translates to:
  /// **'Alerts by severity'**
  String get anAlertsBySeverity;

  /// Phase 3c: Analytics and Reports.
  ///
  /// In en, this message translates to:
  /// **'Alerts by category'**
  String get anAlertsByCategory;

  /// Phase 3c: Analytics and Reports.
  ///
  /// In en, this message translates to:
  /// **'Total'**
  String get anTotal;

  /// Phase 3c: Analytics and Reports.
  ///
  /// In en, this message translates to:
  /// **'Open'**
  String get anOpen;

  /// Phase 3c: Analytics and Reports.
  ///
  /// In en, this message translates to:
  /// **'In Progress'**
  String get anInProgress;

  /// Phase 3c: Analytics and Reports.
  ///
  /// In en, this message translates to:
  /// **'Completed'**
  String get anCompleted;

  /// Phase 3c: Analytics and Reports.
  ///
  /// In en, this message translates to:
  /// **'Overdue'**
  String get anOverdue;

  /// Phase 3c: Analytics and Reports.
  ///
  /// In en, this message translates to:
  /// **'Present'**
  String get anPresent;

  /// Phase 3c: Analytics and Reports.
  ///
  /// In en, this message translates to:
  /// **'Absent'**
  String get anAbsent;

  /// Phase 3c: Analytics and Reports.
  ///
  /// In en, this message translates to:
  /// **'Active'**
  String get anActive;

  /// Phase 3c: Analytics and Reports.
  ///
  /// In en, this message translates to:
  /// **'Acknowledged'**
  String get anAcknowledged;

  /// Phase 3c: Analytics and Reports.
  ///
  /// In en, this message translates to:
  /// **'Resolved'**
  String get anResolved;

  /// Phase 3c: Analytics and Reports.
  ///
  /// In en, this message translates to:
  /// **'Reports are available to Admins and Site Managers.'**
  String get repNoAccess;

  /// Phase 3c: Analytics and Reports.
  ///
  /// In en, this message translates to:
  /// **'Generate a report on {category}.'**
  String repSubtitle(String category);

  /// Phase 3c: Analytics and Reports.
  ///
  /// In en, this message translates to:
  /// **'Report'**
  String get repReport;

  /// Phase 3c: Analytics and Reports.
  ///
  /// In en, this message translates to:
  /// **'Generating…'**
  String get repGenerating;

  /// Phase 3c: Analytics and Reports.
  ///
  /// In en, this message translates to:
  /// **'Generate Report'**
  String get repGenerate;

  /// Phase 3c: Analytics and Reports.
  ///
  /// In en, this message translates to:
  /// **'No results for the selected filters.'**
  String get repEmpty;

  /// Phase 3c: Analytics and Reports.
  ///
  /// In en, this message translates to:
  /// **'Foreman: {id}'**
  String repForeman(String id);

  /// Phase 3c: Analytics and Reports.
  ///
  /// In en, this message translates to:
  /// **'{activities} activities · {points} meeting points'**
  String repActivitiesPoints(int activities, int points);

  /// Phase 3c: Analytics and Reports.
  ///
  /// In en, this message translates to:
  /// **'Attendance: {present} present, {absent} absent'**
  String repAttendance(int present, int absent);

  /// Phase 3c: Analytics and Reports.
  ///
  /// In en, this message translates to:
  /// **'{concerns} concerns · {actions} corrective actions'**
  String repConcernsActions(int concerns, int actions);

  /// Phase 3c: Analytics and Reports.
  ///
  /// In en, this message translates to:
  /// **'Created {date}'**
  String repCreated(String date);

  /// Phase 3c: Analytics and Reports.
  ///
  /// In en, this message translates to:
  /// **'Resolved {date}'**
  String repResolvedOn(String date);

  /// Phase 3c: Analytics and Reports.
  ///
  /// In en, this message translates to:
  /// **'Assigned: {name}'**
  String repAssigned(String name);

  /// Phase 3c: Analytics and Reports.
  ///
  /// In en, this message translates to:
  /// **'Due {date}'**
  String repDue(String date);

  /// Phase 3c: final consistency fixes.
  ///
  /// In en, this message translates to:
  /// **'Failed to load your profile.'**
  String get sessionProfileLoadFailed;

  /// Phase 3c: final consistency fixes.
  ///
  /// In en, this message translates to:
  /// **'Sign-out failed. Please try again.'**
  String get sessionSignOutFailed;

  /// Phase 3c: final consistency fixes.
  ///
  /// In en, this message translates to:
  /// **'Sign in to choose your language.'**
  String get sessionSignInForLanguage;

  /// Phase 3c: final consistency fixes.
  ///
  /// In en, this message translates to:
  /// **'Search AHAs and drafts'**
  String get raSearchAhas;

  /// Phase 3c: shared Print / PDF button failure message.
  ///
  /// In en, this message translates to:
  /// **'Could not prepare the PDF. Please try again.'**
  String get commonPdfFailed;

  /// Upgrade Phase 1: Site Manager Weekly Planner.
  ///
  /// In en, this message translates to:
  /// **'Weekly Planner'**
  String get wpTitle;

  /// Upgrade Phase 1: Site Manager Weekly Planner.
  ///
  /// In en, this message translates to:
  /// **'Choose the work, the days and the Foremen'**
  String get wpSubtitle;

  /// Upgrade Phase 1: Site Manager Weekly Planner.
  ///
  /// In en, this message translates to:
  /// **'Not started'**
  String get wpNotStarted;

  /// Upgrade Phase 1: Site Manager Weekly Planner.
  ///
  /// In en, this message translates to:
  /// **'Draft'**
  String get wpDraft;

  /// Upgrade Phase 1: Site Manager Weekly Planner.
  ///
  /// In en, this message translates to:
  /// **'Published'**
  String get wpPublished;

  /// Upgrade Phase 1: Site Manager Weekly Planner.
  ///
  /// In en, this message translates to:
  /// **'No published Safety Plan for this site'**
  String get wpNoBaselineTitle;

  /// Upgrade Phase 1: Site Manager Weekly Planner.
  ///
  /// In en, this message translates to:
  /// **'Work can be planned once the Safety Plan is published.'**
  String get wpNoBaselineBody;

  /// Upgrade Phase 1: Site Manager Weekly Planner.
  ///
  /// In en, this message translates to:
  /// **'The Gantt has a newer revision'**
  String get wpGanttStaleTitle;

  /// Upgrade Phase 1: Site Manager Weekly Planner.
  ///
  /// In en, this message translates to:
  /// **'Extract the current Gantt revision before planning from it. You can still add activities by hand.'**
  String get wpGanttStaleBody;

  /// Upgrade Phase 1: Site Manager Weekly Planner.
  ///
  /// In en, this message translates to:
  /// **'This week is published'**
  String get wpPublishedTitle;

  /// Upgrade Phase 1: Site Manager Weekly Planner.
  ///
  /// In en, this message translates to:
  /// **'Crews can see their work. You can add work at any time; changing or cancelling work asks for a reason.'**
  String get wpPublishedBody;

  /// Upgrade Phase 1: Site Manager Weekly Planner.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{To plan (1)} other{To plan ({count})}}'**
  String wpToPlan(int count);

  /// Upgrade Phase 1: Site Manager Weekly Planner.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Planned (1)} other{Planned ({count})}}'**
  String wpPlanned(int count);

  /// Upgrade Phase 1: Site Manager Weekly Planner.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Needs attention (1)} other{Needs attention ({count})}}'**
  String wpNeedsAttention(int count);

  /// Upgrade Phase 1: Site Manager Weekly Planner.
  ///
  /// In en, this message translates to:
  /// **'Nothing planned yet. Assign a Foreman to an activity above.'**
  String get wpNothingYet;

  /// Upgrade Phase 1: Site Manager Weekly Planner.
  ///
  /// In en, this message translates to:
  /// **'Nothing planned yet. Tap \"Schedule work\" to start.'**
  String get wpNothingPlannedNoGantt;

  /// Upgrade Phase 1: Site Manager Weekly Planner.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 Gantt row has no clear dates; check it in the Gantt review.} other{{count} Gantt rows have no clear dates; check them in the Gantt review.}}'**
  String wpUndated(int count);

  /// Upgrade Phase 1: Site Manager Weekly Planner.
  ///
  /// In en, this message translates to:
  /// **'From the Gantt'**
  String get wpFromGantt;

  /// Upgrade Phase 1: Site Manager Weekly Planner.
  ///
  /// In en, this message translates to:
  /// **'Assign Foreman'**
  String get wpAssignForeman;

  /// Upgrade Phase 1: Site Manager Weekly Planner.
  ///
  /// In en, this message translates to:
  /// **'Change Foreman'**
  String get wpChangeForeman;

  /// Upgrade Phase 1: Site Manager Weekly Planner.
  ///
  /// In en, this message translates to:
  /// **'Adjust crew'**
  String get wpAdjustCrew;

  /// Upgrade Phase 1: Site Manager Weekly Planner.
  ///
  /// In en, this message translates to:
  /// **'Tick who works on this activity. The Foreman\'s crew is ticked already; add or remove people only for this activity.'**
  String get wpAdjustCrewHint;

  /// Upgrade Phase 1: Site Manager Weekly Planner.
  ///
  /// In en, this message translates to:
  /// **'Crew for this activity'**
  String get wpCrewLabel;

  /// Upgrade Phase 1: Site Manager Weekly Planner.
  ///
  /// In en, this message translates to:
  /// **'Save crew'**
  String get wpSaveCrew;

  /// Upgrade Phase 1: Site Manager Weekly Planner.
  ///
  /// In en, this message translates to:
  /// **'No crew yet'**
  String get wpNoCrew;

  /// Upgrade Phase 1: Site Manager Weekly Planner.
  ///
  /// In en, this message translates to:
  /// **'Choose the Foreman'**
  String get wpChooseForeman;

  /// Upgrade Phase 1: Site Manager Weekly Planner.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{No crew yet} =1{Crew: 1 worker} other{Crew: {count} workers}}'**
  String wpCrewCount(int count);

  /// Upgrade Phase 1: Site Manager Weekly Planner.
  ///
  /// In en, this message translates to:
  /// **'No Foreman is assigned to this site yet.'**
  String get wpNoForemen;

  /// Upgrade Phase 1: Site Manager Weekly Planner.
  ///
  /// In en, this message translates to:
  /// **'Urgent make-safe'**
  String get wpMakeSafe;

  /// Planner button opening the separate urgent make-safe dialog (distinct from the make-safe badge on entries).
  ///
  /// In en, this message translates to:
  /// **'Urgent make-safe work'**
  String get wpUrgentMakeSafeWork;

  /// Upgrade Phase 1: Site Manager Weekly Planner.
  ///
  /// In en, this message translates to:
  /// **'More'**
  String get wpMore;

  /// Upgrade Phase 1: Site Manager Weekly Planner.
  ///
  /// In en, this message translates to:
  /// **'Change days and sub-activities'**
  String get wpEditDays;

  /// Upgrade Phase 1: Site Manager Weekly Planner.
  ///
  /// In en, this message translates to:
  /// **'Reason for changing a published week'**
  String get wpChangeReasonTitle;

  /// Upgrade Phase 1: Site Manager Weekly Planner.
  ///
  /// In en, this message translates to:
  /// **'Planned: {activity}'**
  String wpPlannedDone(String activity);

  /// Upgrade Phase 1: Site Manager Weekly Planner.
  ///
  /// In en, this message translates to:
  /// **'No published Safety Plan activity has this name.'**
  String get wpNoMatch;

  /// Upgrade Phase 1: Site Manager Weekly Planner.
  ///
  /// In en, this message translates to:
  /// **'More than one published activity has this name.'**
  String get wpMultipleMatches;

  /// Upgrade Phase 1: Site Manager Weekly Planner.
  ///
  /// In en, this message translates to:
  /// **'Crews'**
  String get wpCrews;

  /// Upgrade Phase 1: Site Manager Weekly Planner.
  ///
  /// In en, this message translates to:
  /// **'Crews'**
  String get wpCrewsTitle;

  /// Upgrade Phase 1: Site Manager Weekly Planner.
  ///
  /// In en, this message translates to:
  /// **'No workers are assigned to this site yet.'**
  String get wpNoWorkers;

  /// Upgrade Phase 1: Site Manager Weekly Planner.
  ///
  /// In en, this message translates to:
  /// **'No primary Foreman'**
  String get wpNoPrimaryForeman;

  /// Upgrade Phase 1: Site Manager Weekly Planner.
  ///
  /// In en, this message translates to:
  /// **'Foreman: {name}'**
  String wpPrimaryForemanIs(String name);

  /// Upgrade Phase 1: Site Manager Weekly Planner.
  ///
  /// In en, this message translates to:
  /// **'Publish week'**
  String get wpPublishWeek;

  /// Upgrade Phase 1: Site Manager Weekly Planner.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 activity planned} other{{count} activities planned}}'**
  String wpPublishReady(int count);

  /// Upgrade Phase 1: Site Manager Weekly Planner.
  ///
  /// In en, this message translates to:
  /// **'Plan at least one activity to publish the week.'**
  String get wpPublishNeedsWork;

  /// Upgrade Phase 1: Site Manager Weekly Planner.
  ///
  /// In en, this message translates to:
  /// **'Publish this week?'**
  String get wpPublishTitle;

  /// Upgrade Phase 1: Site Manager Weekly Planner.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 activity} other{{count} activities}} · {people, plural, =1{1 person} other{{people} people}}'**
  String wpPublishSummary(int count, int people);

  /// Upgrade Phase 1: Site Manager Weekly Planner.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 activity has no Foreman yet} other{{count} activities have no Foreman yet}}'**
  String wpPublishMissingForeman(int count);

  /// Upgrade Phase 1: Site Manager Weekly Planner.
  ///
  /// In en, this message translates to:
  /// **'The Foremen and their crews are told. You can still add work afterwards.'**
  String get wpPublishAfter;

  /// Upgrade Phase 1: Site Manager Weekly Planner.
  ///
  /// In en, this message translates to:
  /// **'Not yet'**
  String get wpNotYet;

  /// Upgrade Phase 1: Site Manager Weekly Planner.
  ///
  /// In en, this message translates to:
  /// **'Week published.'**
  String get wpPublishedDone;

  /// Upgrade Phase 1: Safety Officer dashboard, Reviews inbox, This Week on Site.
  ///
  /// In en, this message translates to:
  /// **'Weekly Planner'**
  String get navWeeklyPlanner;

  /// Upgrade Phase 1: Safety Officer dashboard, Reviews inbox, This Week on Site.
  ///
  /// In en, this message translates to:
  /// **'This Week on Site'**
  String get navThisWeekOnSite;

  /// Upgrade Phase 1: Safety Officer dashboard, Reviews inbox, This Week on Site.
  ///
  /// In en, this message translates to:
  /// **'Reviews'**
  String get navReviews;

  /// Upgrade Phase 1: Safety Officer dashboard, Reviews inbox, This Week on Site.
  ///
  /// In en, this message translates to:
  /// **'Plan Reviews'**
  String get navPlanReviews;

  /// Upgrade Phase 1: Safety Officer dashboard, Reviews inbox, This Week on Site.
  ///
  /// In en, this message translates to:
  /// **'This Week on Site'**
  String get twTitle;

  /// Upgrade Phase 1: Safety Officer dashboard, Reviews inbox, This Week on Site.
  ///
  /// In en, this message translates to:
  /// **'Each site\'s planned work, read-only'**
  String get twSubtitle;

  /// Upgrade Phase 1: Safety Officer dashboard, Reviews inbox, This Week on Site.
  ///
  /// In en, this message translates to:
  /// **'Reviews'**
  String get inboxTitle;

  /// Upgrade Phase 1: Safety Officer dashboard, Reviews inbox, This Week on Site.
  ///
  /// In en, this message translates to:
  /// **'Weekly safety reviews waiting for you'**
  String get inboxSubtitle;

  /// Upgrade Phase 1: Safety Officer dashboard, Reviews inbox, This Week on Site.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{Nothing waiting} =1{1 waiting} other{{count} waiting}}'**
  String dashSoPlanReviewsWaiting(int count);

  /// Upgrade Phase 1: Safety Officer dashboard, Reviews inbox, This Week on Site.
  ///
  /// In en, this message translates to:
  /// **'Check the information extracted from the Safety Plan against its source pages, then verify it.'**
  String get dashSoPlanReviewsBody;

  /// Upgrade Phase 1: Safety Officer dashboard, Reviews inbox, This Week on Site.
  ///
  /// In en, this message translates to:
  /// **'No Safety Plan is waiting for your review.'**
  String get dashSoPlanReviewsNone;

  /// Upgrade Phase 1: Safety Officer dashboard, Reviews inbox, This Week on Site.
  ///
  /// In en, this message translates to:
  /// **'Could not load the Safety Plan reviews. Please try again.'**
  String get dashSoPlanReviewsError;

  /// Upgrade Phase 1: Safety Officer dashboard, Reviews inbox, This Week on Site.
  ///
  /// In en, this message translates to:
  /// **'{title} · v{version} · {items, plural, =0{nothing to verify} =1{1 item to verify} other{{items} items to verify}}'**
  String dashSoPlanReviewItem(int items, String title, int version);

  /// Upgrade Phase 1: Safety Officer dashboard, Reviews inbox, This Week on Site.
  ///
  /// In en, this message translates to:
  /// **'Review now'**
  String get dashSoPlanReviewOpen;

  /// Upgrade Phase 1: Safety Officer dashboard, Reviews inbox, This Week on Site.
  ///
  /// In en, this message translates to:
  /// **'Open Safety Plan Reviews'**
  String get dashSoPlanReviewsOpenAll;

  /// Upgrade Phase 1: Safety Officer dashboard, Reviews inbox, This Week on Site.
  ///
  /// In en, this message translates to:
  /// **'Who still needs which briefing'**
  String get dashSoBriefingsHint;

  /// Upgrade Phase 1: Safety Officer dashboard, Reviews inbox, This Week on Site.
  ///
  /// In en, this message translates to:
  /// **'Weekly safety reviews'**
  String get dashSoReviewsHint;

  /// Upgrade Phase 1: Safety Officer dashboard, Reviews inbox, This Week on Site.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{Nothing waiting} =1{1 weekly review waiting} other{{count} weekly reviews waiting}}'**
  String dashSoReviewsWaiting(int count);

  /// Upgrade Phase 1: Safety Officer dashboard, Reviews inbox, This Week on Site.
  ///
  /// In en, this message translates to:
  /// **'Each site\'s planned work, read-only'**
  String get dashSoThisWeekHint;

  /// Weekly Planner: several Gantt rows resolve to one published activity
  ///
  /// In en, this message translates to:
  /// **'This activity appears in more than one Gantt row this week. Check the Gantt, then plan it once with \"Schedule work\".'**
  String get wpDuplicateRows;

  /// Planning work in one step (Site Manager)
  ///
  /// In en, this message translates to:
  /// **'Schedule work'**
  String get pwTitle;

  /// Planning work in one step (Site Manager)
  ///
  /// In en, this message translates to:
  /// **'1. What work?'**
  String get pwWhat;

  /// Planning work in one step (Site Manager)
  ///
  /// In en, this message translates to:
  /// **'Tap one or several activities.'**
  String get pwWhatHint;

  /// Planning work in one step (Site Manager)
  ///
  /// In en, this message translates to:
  /// **'Search activities'**
  String get pwSearch;

  /// Planning work in one step (Site Manager)
  ///
  /// In en, this message translates to:
  /// **'Other activities'**
  String get pwOtherWork;

  /// Planning work in one step (Site Manager)
  ///
  /// In en, this message translates to:
  /// **'Not in the list? Add it'**
  String get pwAddOwnTitle;

  /// Planning work in one step (Site Manager)
  ///
  /// In en, this message translates to:
  /// **'Name of the work'**
  String get pwAddOwnLabel;

  /// Planning work in one step (Site Manager)
  ///
  /// In en, this message translates to:
  /// **'Work that is not in the Safety Plan goes to the Safety Officer, who sets its controls before it starts.'**
  String get pwAddOwnNote;

  /// Planning work in one step (Site Manager)
  ///
  /// In en, this message translates to:
  /// **'Not in the Safety Plan'**
  String get pwNotInPlan;

  /// Planning work in one step (Site Manager)
  ///
  /// In en, this message translates to:
  /// **'Add'**
  String get pwAdd;

  /// Planning work in one step (Site Manager)
  ///
  /// In en, this message translates to:
  /// **'Remove'**
  String get pwRemove;

  /// Planning work in one step (Site Manager)
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Chosen: 1 activity} other{Chosen: {count} activities}}'**
  String pwChosen(int count);

  /// Planning work in one step (Site Manager)
  ///
  /// In en, this message translates to:
  /// **'Add a sub-activity'**
  String get pwSubLabel;

  /// Planning work in one step (Site Manager)
  ///
  /// In en, this message translates to:
  /// **'For example: lay the scaffold base'**
  String get pwSubHint;

  /// Planning work in one step (Site Manager)
  ///
  /// In en, this message translates to:
  /// **'Sub-activities: {items}'**
  String pwSubActivities(String items);

  /// Planning work in one step (Site Manager)
  ///
  /// In en, this message translates to:
  /// **'Sub-activities'**
  String get pwSubTitle;

  /// Planning work in one step (Site Manager)
  ///
  /// In en, this message translates to:
  /// **'2. Which days?'**
  String get pwWhen;

  /// Planning work in one step (Site Manager)
  ///
  /// In en, this message translates to:
  /// **'Tap any days, in any week.'**
  String get pwWhenHint;

  /// Planning work in one step (Site Manager)
  ///
  /// In en, this message translates to:
  /// **'Today'**
  String get pwToday;

  /// Planning work in one step (Site Manager)
  ///
  /// In en, this message translates to:
  /// **'Tomorrow'**
  String get pwTomorrow;

  /// Planning work in one step (Site Manager)
  ///
  /// In en, this message translates to:
  /// **'Rest of this week'**
  String get pwRestOfWeek;

  /// Planning work in one step (Site Manager)
  ///
  /// In en, this message translates to:
  /// **'Next week (Mon–Sat)'**
  String get pwNextWeek;

  /// Planning work in one step (Site Manager)
  ///
  /// In en, this message translates to:
  /// **'Clear days'**
  String get pwClearDays;

  /// Planning work in one step (Site Manager)
  ///
  /// In en, this message translates to:
  /// **'Previous month'**
  String get pwPrevMonth;

  /// Planning work in one step (Site Manager)
  ///
  /// In en, this message translates to:
  /// **'Next month'**
  String get pwNextMonth;

  /// Planning work in one step (Site Manager)
  ///
  /// In en, this message translates to:
  /// **'3. Which Foremen?'**
  String get pwWho;

  /// Planning work in one step (Site Manager)
  ///
  /// In en, this message translates to:
  /// **'Choose Foremen only. Each Foreman brings their own crew.'**
  String get pwWhoHint;

  /// Planning work in one step (Site Manager)
  ///
  /// In en, this message translates to:
  /// **'No Foreman yet? You can save now and assign one before publishing.'**
  String get pwWhoLater;

  /// Planning work in one step (Site Manager)
  ///
  /// In en, this message translates to:
  /// **'Different Foremen for each activity'**
  String get pwEachOwn;

  /// Planning work in one step (Site Manager)
  ///
  /// In en, this message translates to:
  /// **'For example a mason Foreman and an electrical Foreman'**
  String get pwEachOwnHint;

  /// Planning work in one step (Site Manager)
  ///
  /// In en, this message translates to:
  /// **'Urgent'**
  String get pwUrgent;

  /// Planning work in one step (Site Manager)
  ///
  /// In en, this message translates to:
  /// **'The Foreman and crew are reminded that this work is urgent.'**
  String get pwUrgentHint;

  /// Planning work in one step (Site Manager)
  ///
  /// In en, this message translates to:
  /// **'Mark as urgent'**
  String get pwMarkUrgent;

  /// Planning work in one step (Site Manager)
  ///
  /// In en, this message translates to:
  /// **'No longer urgent'**
  String get pwUnmarkUrgent;

  /// Planning work in one step (Site Manager)
  ///
  /// In en, this message translates to:
  /// **'Choose the work'**
  String get pwNeedWork;

  /// Planning work in one step (Site Manager)
  ///
  /// In en, this message translates to:
  /// **'Choose the days'**
  String get pwNeedDays;

  /// Planning work in one step (Site Manager)
  ///
  /// In en, this message translates to:
  /// **'{work, plural, =1{1 activity} other{{work} activities}} · {days, plural, =1{1 day} other{{days} days}} · {foremen, plural, =0{no Foreman yet} =1{1 Foreman} other{{foremen} Foremen}}'**
  String pwSummary(int work, int days, int foremen);

  /// Planning work in one step (Site Manager)
  ///
  /// In en, this message translates to:
  /// **'Schedule'**
  String get pwSave;

  /// Planning work in one step (Site Manager)
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{Nothing was added} =1{1 job added to the schedule} other{{count} jobs added to the schedule}}'**
  String pwSavedTitle(int count);

  /// Planning work in one step (Site Manager)
  ///
  /// In en, this message translates to:
  /// **'The crews can see it now.'**
  String get pwSavedVisible;

  /// Planning work in one step (Site Manager)
  ///
  /// In en, this message translates to:
  /// **'The crews cannot see it yet. Publish to tell them.'**
  String get pwSavedDraft;

  /// Planning work in one step (Site Manager)
  ///
  /// In en, this message translates to:
  /// **'Publish and tell the crews'**
  String get pwPublishNow;

  /// Planning work in one step (Site Manager)
  ///
  /// In en, this message translates to:
  /// **'Keep planning'**
  String get pwPublishLater;

  /// Planning work in one step (Site Manager)
  ///
  /// In en, this message translates to:
  /// **'Not added'**
  String get pwSkipped;

  /// Planning work in one step (Site Manager)
  ///
  /// In en, this message translates to:
  /// **'Left out until they finish project induction: {names}'**
  String pwLeftOut(String names);

  /// Planning work in one step (Site Manager)
  ///
  /// In en, this message translates to:
  /// **'Leave without saving?'**
  String get pwDiscardTitle;

  /// Planning work in one step (Site Manager)
  ///
  /// In en, this message translates to:
  /// **'What you chose will be lost.'**
  String get pwDiscardBody;

  /// Planning work in one step (Site Manager)
  ///
  /// In en, this message translates to:
  /// **'Leave'**
  String get pwDiscardLeave;

  /// Planning work in one step (Site Manager)
  ///
  /// In en, this message translates to:
  /// **'Stay'**
  String get pwDiscardStay;

  /// Planning work in one step (Site Manager)
  ///
  /// In en, this message translates to:
  /// **'All projects'**
  String get pwAllProjects;

  /// Planning work in one step (Site Manager)
  ///
  /// In en, this message translates to:
  /// **'Every project\'s work this week. Red is urgent. Tap any work or project to plan its week.'**
  String get pwAllProjectsHint;

  /// Planning work in one step (Site Manager)
  ///
  /// In en, this message translates to:
  /// **'Search projects'**
  String get pwSearchProjects;

  /// Planning work in one step (Site Manager)
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{No work planned} =1{1 job planned} other{{count} jobs planned}}'**
  String pwActivitiesCount(int count);

  /// Planning work in one step (Site Manager)
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 needs a Foreman} other{{count} need a Foreman}}'**
  String pwNeedForeman(int count);

  /// One activity on the week calendar that has no Foreman yet
  ///
  /// In en, this message translates to:
  /// **'Needs a Foreman'**
  String get pwNeedsForeman;

  /// Planning work in one step (Site Manager)
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 urgent} other{{count} urgent}}'**
  String pwUrgentCount(int count);

  /// Planning work in one step (Site Manager)
  ///
  /// In en, this message translates to:
  /// **'No Safety Plan yet'**
  String get pwNoPlanYet;

  /// Planning work in one step (Site Manager)
  ///
  /// In en, this message translates to:
  /// **'Controls: {text}'**
  String pwControls(String text);

  /// Planning work in one step (Site Manager)
  ///
  /// In en, this message translates to:
  /// **'The Safety Officer has not set the controls yet'**
  String get pwControlsNeeded;

  /// Planning work in one step (Site Manager)
  ///
  /// In en, this message translates to:
  /// **'Set controls'**
  String get pwSetControls;

  /// Planning work in one step (Site Manager)
  ///
  /// In en, this message translates to:
  /// **'Change controls'**
  String get pwChangeControls;

  /// Planning work in one step (Site Manager)
  ///
  /// In en, this message translates to:
  /// **'What must the crew do to work safely?'**
  String get pwControlsLabel;

  /// Planning work in one step (Site Manager)
  ///
  /// In en, this message translates to:
  /// **'Controls saved. The crew can see them.'**
  String get pwControlsSaved;

  /// Planning work in one step (Site Manager)
  ///
  /// In en, this message translates to:
  /// **'Tap a Foreman to choose their crew. Foremen can also do this themselves.'**
  String get pwCrewsHint;

  /// Planning work in one step (Site Manager)
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 worker has no Foreman} other{{count} workers have no Foreman}}'**
  String pwNoForemanWorkers(int count);

  /// Planning work in one step (Site Manager)
  ///
  /// In en, this message translates to:
  /// **'Crew of {name}'**
  String pwCrewOf(String name);

  /// Planning work in one step (Site Manager)
  ///
  /// In en, this message translates to:
  /// **'My crew'**
  String get pwMyCrew;

  /// Planning work in one step (Site Manager)
  ///
  /// In en, this message translates to:
  /// **'Choose who works with you. They are added to the work the Site Manager gives you.'**
  String get pwMyCrewHint;

  /// Planning work in one step (Site Manager)
  ///
  /// In en, this message translates to:
  /// **'Crew saved.'**
  String get pwCrewSaved;

  /// Planning work in one step (Site Manager)
  ///
  /// In en, this message translates to:
  /// **'Weather'**
  String get pwReasonWeather;

  /// Planning work in one step (Site Manager)
  ///
  /// In en, this message translates to:
  /// **'Materials or equipment'**
  String get pwReasonMaterials;

  /// Planning work in one step (Site Manager)
  ///
  /// In en, this message translates to:
  /// **'People not available'**
  String get pwReasonPeople;

  /// Planning work in one step (Site Manager)
  ///
  /// In en, this message translates to:
  /// **'Safety'**
  String get pwReasonSafety;

  /// Planning work in one step (Site Manager)
  ///
  /// In en, this message translates to:
  /// **'The plan changed'**
  String get pwReasonPlan;

  /// Planning work in one step (Site Manager)
  ///
  /// In en, this message translates to:
  /// **'Another reason'**
  String get pwReasonOther;

  /// Planning work in one step (Site Manager)
  ///
  /// In en, this message translates to:
  /// **'Days already worked stay on the schedule.'**
  String get pwPastDays;

  /// Upgrade Phase 2: alert categories and acknowledgement.
  ///
  /// In en, this message translates to:
  /// **'Activity briefing'**
  String get alertCatA;

  /// Upgrade Phase 2: alert categories and acknowledgement.
  ///
  /// In en, this message translates to:
  /// **'Urgent safety alert'**
  String get alertCatB;

  /// Upgrade Phase 2: alert categories and acknowledgement.
  ///
  /// In en, this message translates to:
  /// **'Activity reminder'**
  String get alertCatC;

  /// Upgrade Phase 2: alert categories and acknowledgement.
  ///
  /// In en, this message translates to:
  /// **'Training & acknowledgement'**
  String get alertCatD;

  /// Upgrade Phase 2: alert categories and acknowledgement.
  ///
  /// In en, this message translates to:
  /// **'Follow-up: not yet acknowledged'**
  String get alertEscalated;

  /// Upgrade Phase 2: alert categories and acknowledgement.
  ///
  /// In en, this message translates to:
  /// **'Acknowledge'**
  String get alertAcknowledge;

  /// Upgrade Phase 2: alert categories and acknowledgement.
  ///
  /// In en, this message translates to:
  /// **'Acknowledged'**
  String get alertAcknowledged;

  /// Upgrade Phase 2: alert categories and acknowledgement.
  ///
  /// In en, this message translates to:
  /// **'Acknowledge this alert?'**
  String get alertAckTitle;

  /// Upgrade Phase 2: alert categories and acknowledgement.
  ///
  /// In en, this message translates to:
  /// **'This only records that you have seen it.'**
  String get alertAckMeansSeen;

  /// Upgrade Phase 2: alert categories and acknowledgement.
  ///
  /// In en, this message translates to:
  /// **'It does not mean the hazard is controlled, that a corrective action is complete, or that work can continue. Stop Work and clearance checks still apply.'**
  String get alertAckNotControlled;

  /// Upgrade Phase 2: alert categories and acknowledgement.
  ///
  /// In en, this message translates to:
  /// **'It does not count as completing the briefing or training.'**
  String get alertAckNotCompleted;

  /// Upgrade Phase 2: alert categories and acknowledgement.
  ///
  /// In en, this message translates to:
  /// **'I have seen it'**
  String get alertAckConfirm;

  /// Upgrade Phase 2: alert categories and acknowledgement.
  ///
  /// In en, this message translates to:
  /// **'To acknowledge ({count})'**
  String alertFilterToAck(int count);

  /// Upgrade Phase 2: alert categories and acknowledgement.
  ///
  /// In en, this message translates to:
  /// **'Nothing is waiting for your acknowledgement.'**
  String get alertNoneToAck;

  /// Safety Officer sends an alert to a site's crew.
  ///
  /// In en, this message translates to:
  /// **'Send safety alert'**
  String get alertSendTitle;

  /// Safety Officer alert message.
  ///
  /// In en, this message translates to:
  /// **'Message'**
  String get alertSendMessage;

  /// Confirmation after a Safety Officer sends an alert.
  ///
  /// In en, this message translates to:
  /// **'Alert sent to {count} people.'**
  String alertSentTo(int count);

  /// Upgrade Phase 2: alert categories and acknowledgement.
  ///
  /// In en, this message translates to:
  /// **'Who has seen it'**
  String get alertWhoSeen;

  /// Upgrade Phase 2: alert categories and acknowledgement.
  ///
  /// In en, this message translates to:
  /// **'{done} of {total} acknowledged'**
  String alertAckSummary(int done, int total);

  /// Upgrade Phase 2: alert categories and acknowledgement.
  ///
  /// In en, this message translates to:
  /// **'Acknowledged means seen — not that the hazard is controlled or that work can continue.'**
  String get alertAckSheetNote;

  /// Upgrade Phase 2: alert categories and acknowledgement.
  ///
  /// In en, this message translates to:
  /// **'Opened, not acknowledged'**
  String get alertRecipientRead;

  /// Upgrade Phase 2: alert categories and acknowledgement.
  ///
  /// In en, this message translates to:
  /// **'Not opened yet'**
  String get alertRecipientUnread;

  /// Upgrade Phase 2: alert categories and acknowledgement.
  ///
  /// In en, this message translates to:
  /// **'Unnamed person'**
  String get alertUnnamed;

  /// Upgrade Phase 2: alert categories and acknowledgement.
  ///
  /// In en, this message translates to:
  /// **'Nobody has been sent this alert.'**
  String get alertNobodyAlerted;

  /// UPGRADE PHASE 3b: project induction.
  ///
  /// In en, this message translates to:
  /// **'Project Induction'**
  String get navProjectInduction;

  /// UPGRADE PHASE 3b: project induction.
  ///
  /// In en, this message translates to:
  /// **'Prepare the induction in English and Kiswahili, record the AI language check, then adopt it.'**
  String get indSubtitleAdmin;

  /// UPGRADE PHASE 3b: project induction.
  ///
  /// In en, this message translates to:
  /// **'Check each version\'s safety meaning, run inductions and follow the register.'**
  String get indSubtitleOfficer;

  /// UPGRADE PHASE 3b: project induction.
  ///
  /// In en, this message translates to:
  /// **'Publish verified versions, run induction sessions and sign off people awaiting sign-off.'**
  String get indSubtitleManager;

  /// UPGRADE PHASE 3b: project induction.
  ///
  /// In en, this message translates to:
  /// **'Your project induction. You acknowledge it yourself, on your own account.'**
  String get indSubtitleCrew;

  /// UPGRADE PHASE 3b: project induction.
  ///
  /// In en, this message translates to:
  /// **'Project'**
  String get indProject;

  /// UPGRADE PHASE 3b: project induction.
  ///
  /// In en, this message translates to:
  /// **'No projects yet.'**
  String get indNoProjects;

  /// UPGRADE PHASE 3b: project induction.
  ///
  /// In en, this message translates to:
  /// **'Content'**
  String get indTabContent;

  /// UPGRADE PHASE 3b: project induction.
  ///
  /// In en, this message translates to:
  /// **'Register'**
  String get indTabRegister;

  /// UPGRADE PHASE 3b: project induction.
  ///
  /// In en, this message translates to:
  /// **'Induction not started'**
  String get indStatusNotApplicable;

  /// UPGRADE PHASE 3b: project induction.
  ///
  /// In en, this message translates to:
  /// **'Not inducted – Not cleared'**
  String get indStatusNotInducted;

  /// UPGRADE PHASE 3b: project induction.
  ///
  /// In en, this message translates to:
  /// **'Awaiting sign-off'**
  String get indStatusAwaitingSignOff;

  /// UPGRADE PHASE 3b: project induction.
  ///
  /// In en, this message translates to:
  /// **'Signed off'**
  String get indStatusGrandfathered;

  /// UPGRADE PHASE 3b: project induction.
  ///
  /// In en, this message translates to:
  /// **'Inducted'**
  String get indStatusInducted;

  /// UPGRADE PHASE 3b: project induction.
  ///
  /// In en, this message translates to:
  /// **'Re-acknowledgement due'**
  String get indStatusReAck;

  /// UPGRADE PHASE 3b: project induction.
  ///
  /// In en, this message translates to:
  /// **'Refresher due – Not cleared'**
  String get indStatusExpired;

  /// UPGRADE PHASE 3b: project induction.
  ///
  /// In en, this message translates to:
  /// **'Draft'**
  String get indVersionDraft;

  /// UPGRADE PHASE 3b: project induction.
  ///
  /// In en, this message translates to:
  /// **'Adopted – waiting for a Safety Officer'**
  String get indVersionAdopted;

  /// UPGRADE PHASE 3b: project induction.
  ///
  /// In en, this message translates to:
  /// **'Verified – ready to publish'**
  String get indVersionVerified;

  /// UPGRADE PHASE 3b: project induction.
  ///
  /// In en, this message translates to:
  /// **'Published – current'**
  String get indVersionPublished;

  /// UPGRADE PHASE 3b: project induction.
  ///
  /// In en, this message translates to:
  /// **'Replaced'**
  String get indVersionSuperseded;

  /// UPGRADE PHASE 3b: project induction.
  ///
  /// In en, this message translates to:
  /// **'Version {number}'**
  String indVersionTitle(int number);

  /// UPGRADE PHASE 3b: project induction.
  ///
  /// In en, this message translates to:
  /// **'No induction yet for this project.'**
  String get indNoVersions;

  /// UPGRADE PHASE 3b: project induction.
  ///
  /// In en, this message translates to:
  /// **'New draft'**
  String get indNewDraft;

  /// UPGRADE PHASE 3b: project induction.
  ///
  /// In en, this message translates to:
  /// **'Edit English and Kiswahili'**
  String get indEditDraft;

  /// UPGRADE PHASE 3b: project induction.
  ///
  /// In en, this message translates to:
  /// **'Edit Kiswahili'**
  String get indEditKiswahili;

  /// UPGRADE PHASE 3b: project induction.
  ///
  /// In en, this message translates to:
  /// **'Record AI language check'**
  String get indRecordCheck;

  /// UPGRADE PHASE 3b: project induction.
  ///
  /// In en, this message translates to:
  /// **'Adopt'**
  String get indAdopt;

  /// UPGRADE PHASE 3b: project induction.
  ///
  /// In en, this message translates to:
  /// **'Verify safety meaning'**
  String get indVerify;

  /// UPGRADE PHASE 3b: project induction.
  ///
  /// In en, this message translates to:
  /// **'Return to the Admin'**
  String get indReturn;

  /// UPGRADE PHASE 3b: project induction.
  ///
  /// In en, this message translates to:
  /// **'Publish'**
  String get indPublish;

  /// UPGRADE PHASE 3b: project induction.
  ///
  /// In en, this message translates to:
  /// **'Both languages complete'**
  String get indComplete;

  /// UPGRADE PHASE 3b: project induction.
  ///
  /// In en, this message translates to:
  /// **'Both languages are not complete yet'**
  String get indIncomplete;

  /// UPGRADE PHASE 3b: project induction.
  ///
  /// In en, this message translates to:
  /// **'AI language check recorded for this text'**
  String get indChecked;

  /// UPGRADE PHASE 3b: project induction.
  ///
  /// In en, this message translates to:
  /// **'AI language check needed for this text'**
  String get indNotChecked;

  /// UPGRADE PHASE 3b: project induction.
  ///
  /// In en, this message translates to:
  /// **'{count} items flagged by the AI check'**
  String indCheckFlagged(int count);

  /// UPGRADE PHASE 3b: project induction.
  ///
  /// In en, this message translates to:
  /// **'AI language-quality check only (interim). It approves nothing, does not verify safety meaning and is not a substitute for review by a qualified native Kiswahili speaker.'**
  String get indCheckNotice;

  /// UPGRADE PHASE 3b: project induction.
  ///
  /// In en, this message translates to:
  /// **'Returned: {reason}'**
  String indReturnedReason(String reason);

  /// UPGRADE PHASE 3b: project induction.
  ///
  /// In en, this message translates to:
  /// **'A Safety Officer edited the Kiswahili. A different Safety Officer must verify this version.'**
  String get indEditedBySo;

  /// UPGRADE PHASE 3b: project induction.
  ///
  /// In en, this message translates to:
  /// **'You worked on this version, so another Safety Officer must verify it.'**
  String get indYouCannotVerify;

  /// UPGRADE PHASE 3b: project induction.
  ///
  /// In en, this message translates to:
  /// **'Done.'**
  String get indDone;

  /// UPGRADE PHASE 3b: project induction.
  ///
  /// In en, this message translates to:
  /// **'English'**
  String get indEnglish;

  /// UPGRADE PHASE 3b: project induction.
  ///
  /// In en, this message translates to:
  /// **'Kiswahili'**
  String get indKiswahili;

  /// UPGRADE PHASE 3b: project induction.
  ///
  /// In en, this message translates to:
  /// **'Title'**
  String get indFieldTitle;

  /// UPGRADE PHASE 3b: project induction.
  ///
  /// In en, this message translates to:
  /// **'Section heading'**
  String get indFieldHeading;

  /// UPGRADE PHASE 3b: project induction.
  ///
  /// In en, this message translates to:
  /// **'What people must know'**
  String get indFieldBody;

  /// UPGRADE PHASE 3b: project induction.
  ///
  /// In en, this message translates to:
  /// **'Add section'**
  String get indAddSection;

  /// UPGRADE PHASE 3b: project induction.
  ///
  /// In en, this message translates to:
  /// **'Remove section'**
  String get indRemoveSection;

  /// UPGRADE PHASE 3b: project induction.
  ///
  /// In en, this message translates to:
  /// **'Section {number}'**
  String indSectionNumber(int number);

  /// UPGRADE PHASE 3b: project induction.
  ///
  /// In en, this message translates to:
  /// **'Write the Kiswahili yourself. Never use machine translation for safety instructions.'**
  String get indNoMachineTranslation;

  /// UPGRADE PHASE 3b: project induction.
  ///
  /// In en, this message translates to:
  /// **'Your Kiswahili changes go back to the Admin to adopt again. A different Safety Officer must then verify them.'**
  String get indSoEditNote;

  /// UPGRADE PHASE 3b: project induction.
  ///
  /// In en, this message translates to:
  /// **'English (for reference)'**
  String get indEnglishReference;

  /// UPGRADE PHASE 3b: project induction.
  ///
  /// In en, this message translates to:
  /// **'AI language-quality check'**
  String get indCheckTitle;

  /// UPGRADE PHASE 3b: project induction.
  ///
  /// In en, this message translates to:
  /// **'Record what the AI check found for exactly this version\'s text. A person still decides: the check approves nothing.'**
  String get indCheckIntro;

  /// UPGRADE PHASE 3b: project induction.
  ///
  /// In en, this message translates to:
  /// **'Areas the check covered (all are required)'**
  String get indCheckAreas;

  /// UPGRADE PHASE 3b: project induction.
  ///
  /// In en, this message translates to:
  /// **'Spelling'**
  String get indAreaSpelling;

  /// UPGRADE PHASE 3b: project induction.
  ///
  /// In en, this message translates to:
  /// **'Grammar'**
  String get indAreaGrammar;

  /// UPGRADE PHASE 3b: project induction.
  ///
  /// In en, this message translates to:
  /// **'Clarity'**
  String get indAreaClarity;

  /// UPGRADE PHASE 3b: project induction.
  ///
  /// In en, this message translates to:
  /// **'Natural phrasing'**
  String get indAreaNaturalPhrasing;

  /// UPGRADE PHASE 3b: project induction.
  ///
  /// In en, this message translates to:
  /// **'Consistency'**
  String get indAreaConsistency;

  /// UPGRADE PHASE 3b: project induction.
  ///
  /// In en, this message translates to:
  /// **'Same meaning as the English'**
  String get indAreaEnglishAlignment;

  /// UPGRADE PHASE 3b: project induction.
  ///
  /// In en, this message translates to:
  /// **'Flagged items'**
  String get indFindings;

  /// UPGRADE PHASE 3b: project induction.
  ///
  /// In en, this message translates to:
  /// **'Add a flagged item'**
  String get indAddFinding;

  /// UPGRADE PHASE 3b: project induction.
  ///
  /// In en, this message translates to:
  /// **'Area'**
  String get indFindingArea;

  /// UPGRADE PHASE 3b: project induction.
  ///
  /// In en, this message translates to:
  /// **'What was flagged'**
  String get indFindingConcern;

  /// UPGRADE PHASE 3b: project induction.
  ///
  /// In en, this message translates to:
  /// **'Suggested correction (optional)'**
  String get indFindingSuggestion;

  /// UPGRADE PHASE 3b: project induction.
  ///
  /// In en, this message translates to:
  /// **'The AI was unsure – a person must decide'**
  String get indFindingUnsure;

  /// UPGRADE PHASE 3b: project induction.
  ///
  /// In en, this message translates to:
  /// **'The AI flagged it with confidence'**
  String get indFindingSure;

  /// UPGRADE PHASE 3b: project induction.
  ///
  /// In en, this message translates to:
  /// **'No issues found'**
  String get indNoFindings;

  /// UPGRADE PHASE 3b: project induction.
  ///
  /// In en, this message translates to:
  /// **'I have checked that the Kiswahili keeps the safety meaning of the English.'**
  String get indVerifyStatement;

  /// UPGRADE PHASE 3b: project induction.
  ///
  /// In en, this message translates to:
  /// **'What needs changing'**
  String get indReturnReason;

  /// UPGRADE PHASE 3b: project induction.
  ///
  /// In en, this message translates to:
  /// **'Publish this version?'**
  String get indPublishTitle;

  /// UPGRADE PHASE 3b: project induction.
  ///
  /// In en, this message translates to:
  /// **'From now on, induction applies on this project. People already on it are listed as Awaiting sign-off. Everyone added later must be inducted before a Pre-Start GO.'**
  String get indPublishFirst;

  /// UPGRADE PHASE 3b: project induction.
  ///
  /// In en, this message translates to:
  /// **'Everyone inducted or signed off on an earlier version becomes Re-acknowledgement due. Their Pre-Start GO is refused until they acknowledge this version themselves. STOP is always accepted.'**
  String get indPublishNext;

  /// UPGRADE PHASE 3b: project induction.
  ///
  /// In en, this message translates to:
  /// **'Show in {language}'**
  String indShowIn(String language);

  /// UPGRADE PHASE 3b: project induction.
  ///
  /// In en, this message translates to:
  /// **'Induction has not started on this project. It applies once the first version is published.'**
  String get indRegisterNotStarted;

  /// UPGRADE PHASE 3b: project induction.
  ///
  /// In en, this message translates to:
  /// **'No Foremen or Workers on this project\'s sites.'**
  String get indRegisterEmpty;

  /// UPGRADE PHASE 3b: project induction.
  ///
  /// In en, this message translates to:
  /// **'Choose people'**
  String get indChoosePeople;

  /// UPGRADE PHASE 3b: project induction.
  ///
  /// In en, this message translates to:
  /// **'Start induction session'**
  String get indStartSession;

  /// UPGRADE PHASE 3b: project induction.
  ///
  /// In en, this message translates to:
  /// **'Assisting Foreman (optional)'**
  String get indAssistingForeman;

  /// UPGRADE PHASE 3b: project induction.
  ///
  /// In en, this message translates to:
  /// **'No assisting Foreman'**
  String get indNoAssistant;

  /// UPGRADE PHASE 3b: project induction.
  ///
  /// In en, this message translates to:
  /// **'Sign off by name'**
  String get indSignOff;

  /// UPGRADE PHASE 3b: project induction.
  ///
  /// In en, this message translates to:
  /// **'Sign off {count} people by name? Each sign-off is recorded with your name. When a new version is published they must acknowledge it themselves.'**
  String indSignOffConfirm(int count);

  /// UPGRADE PHASE 3b: project induction.
  ///
  /// In en, this message translates to:
  /// **'Only people Awaiting sign-off can be signed off.'**
  String get indSignOffOnlyAwaiting;

  /// UPGRADE PHASE 3b: project induction.
  ///
  /// In en, this message translates to:
  /// **'Session open for {count} people'**
  String indSessionOpen(int count);

  /// UPGRADE PHASE 3b: project induction.
  ///
  /// In en, this message translates to:
  /// **'Each person acknowledges for themselves: on their own phone, or here by signing in with their own account.'**
  String get indSessionHint;

  /// UPGRADE PHASE 3b: project induction.
  ///
  /// In en, this message translates to:
  /// **'Acknowledge here'**
  String get indAckHere;

  /// UPGRADE PHASE 3b: project induction.
  ///
  /// In en, this message translates to:
  /// **'Close session'**
  String get indCloseSession;

  /// Induction: attach Safety Plan/discussion/signed forms to a session.
  ///
  /// In en, this message translates to:
  /// **'Add evidence'**
  String get indAddEvidence;

  /// Induction evidence kind: the project's Safety Plan.
  ///
  /// In en, this message translates to:
  /// **'Safety Plan'**
  String get indEvidenceSafetyPlan;

  /// Induction evidence kind: what was discussed.
  ///
  /// In en, this message translates to:
  /// **'Discussion record'**
  String get indEvidenceDiscussion;

  /// Induction evidence kind: signed acknowledgement form.
  ///
  /// In en, this message translates to:
  /// **'Signed acknowledgement form'**
  String get indEvidenceAcknowledgementForm;

  /// Induction evidence kind: consent form.
  ///
  /// In en, this message translates to:
  /// **'Consent form'**
  String get indEvidenceConsentForm;

  /// Induction evidence kind: other.
  ///
  /// In en, this message translates to:
  /// **'Other'**
  String get indEvidenceOther;

  /// Induction register: closed sessions with evidence.
  ///
  /// In en, this message translates to:
  /// **'Past sessions & evidence'**
  String get indPastSessions;

  /// Induction evidence attached confirmation.
  ///
  /// In en, this message translates to:
  /// **'{count} file(s) attached.'**
  String indEvidenceAdded(Object count);

  /// Induction register: open an attached evidence document.
  ///
  /// In en, this message translates to:
  /// **'Open document'**
  String get indEvidenceOpen;

  /// Induction register: evidence document could not be opened.
  ///
  /// In en, this message translates to:
  /// **'The document could not be opened on this device.'**
  String get indEvidenceOpenFailed;

  /// UPGRADE PHASE 3b: project induction.
  ///
  /// In en, this message translates to:
  /// **'Acknowledged'**
  String get indAcknowledgedHere;

  /// UPGRADE PHASE 3b: project induction.
  ///
  /// In en, this message translates to:
  /// **'A Foreman may help, but each person acknowledges for themselves.'**
  String get indForemanNoAck;

  /// UPGRADE PHASE 3b: project induction.
  ///
  /// In en, this message translates to:
  /// **'Induction sessions you are assisting'**
  String get indAssistingTitle;

  /// UPGRADE PHASE 3b: project induction.
  ///
  /// In en, this message translates to:
  /// **'No open induction session needs your help right now.'**
  String get indAssistingNone;

  /// UPGRADE PHASE 3b: project induction.
  ///
  /// In en, this message translates to:
  /// **'{name} acknowledges'**
  String indAssistedTitle(String name);

  /// UPGRADE PHASE 3b: project induction.
  ///
  /// In en, this message translates to:
  /// **'{name} reads each statement, then confirms with their own PIN. Nobody else may acknowledge for them.'**
  String indAssistedIntro(String name);

  /// UPGRADE PHASE 3b: project induction.
  ///
  /// In en, this message translates to:
  /// **'You are cleared on this project.'**
  String get indMyCleared;

  /// UPGRADE PHASE 3b: project induction.
  ///
  /// In en, this message translates to:
  /// **'You were on this project when induction started. You are not blocked while you await sign-off.'**
  String get indMyAwaiting;

  /// UPGRADE PHASE 3b: project induction.
  ///
  /// In en, this message translates to:
  /// **'Until you acknowledge, your Pre-Start GO is refused. You can always report a STOP.'**
  String get indMyNotCleared;

  /// UPGRADE PHASE 3b: project induction.
  ///
  /// In en, this message translates to:
  /// **'Ask your Site Manager or Safety Officer to start your induction.'**
  String get indMyNoSession;

  /// UPGRADE PHASE 3b: project induction.
  ///
  /// In en, this message translates to:
  /// **'Read the induction, then confirm each statement yourself.'**
  String get indMyReadFirst;

  /// UPGRADE PHASE 3b: project induction.
  ///
  /// In en, this message translates to:
  /// **'I received this project induction myself.'**
  String get indStatementReceivedMyself;

  /// UPGRADE PHASE 3b: project induction.
  ///
  /// In en, this message translates to:
  /// **'I understand the site rules, hazards and emergency arrangements explained to me.'**
  String get indStatementUnderstood;

  /// UPGRADE PHASE 3b: project induction.
  ///
  /// In en, this message translates to:
  /// **'I had the chance to ask questions.'**
  String get indStatementHadChanceToAsk;

  /// UPGRADE PHASE 3b: project induction.
  ///
  /// In en, this message translates to:
  /// **'Which phone are you using?'**
  String get indDeviceQuestion;

  /// UPGRADE PHASE 3b: project induction.
  ///
  /// In en, this message translates to:
  /// **'My own phone'**
  String get indDeviceOwn;

  /// UPGRADE PHASE 3b: project induction.
  ///
  /// In en, this message translates to:
  /// **'A shared site phone (I signed in just now)'**
  String get indDeviceShared;

  /// UPGRADE PHASE 3b: project induction.
  ///
  /// In en, this message translates to:
  /// **'Acknowledge my induction'**
  String get indAcknowledge;

  /// UPGRADE PHASE 3b: project induction.
  ///
  /// In en, this message translates to:
  /// **'Your induction is recorded.'**
  String get indAcknowledged;

  /// UPGRADE PHASE 3b: project induction.
  ///
  /// In en, this message translates to:
  /// **'Project induction is separate from activity briefings, safety meetings and alerts.'**
  String get indSeparateNote;

  /// UPGRADE PHASE 3b: project induction.
  ///
  /// In en, this message translates to:
  /// **'{label}: {count}'**
  String indStatusLegend(String label, int count);

  /// UPGRADE PHASE 3b: project induction.
  ///
  /// In en, this message translates to:
  /// **'Not cleared – project induction'**
  String get preStartInductionTitle;

  /// UPGRADE PHASE 3b: project induction.
  ///
  /// In en, this message translates to:
  /// **'You have not completed this project\'s induction. A GO will not be accepted until you acknowledge it yourself.'**
  String get preStartInductionNotInducted;

  /// UPGRADE PHASE 3b: project induction.
  ///
  /// In en, this message translates to:
  /// **'This project\'s induction has been updated. Acknowledge the new version yourself before a GO.'**
  String get preStartInductionReAck;

  /// UPGRADE PHASE 3b: project induction.
  ///
  /// In en, this message translates to:
  /// **'Your induction refresher is due. A GO will not be accepted until it is renewed.'**
  String get preStartInductionExpired;

  /// UPGRADE PHASE 3b: project induction.
  ///
  /// In en, this message translates to:
  /// **'You can still report a STOP at any time.'**
  String get preStartInductionStop;

  /// UPGRADE PHASE 3b: project induction.
  ///
  /// In en, this message translates to:
  /// **'Open Project Induction'**
  String get preStartOpenInduction;

  /// UPGRADE PHASE 3b: project induction.
  ///
  /// In en, this message translates to:
  /// **'Not confirmed yet. This GO is saved on your phone only. It is not approved until the safety service confirms it once you have signal.'**
  String get preStartGoNotConfirmed;

  /// UPGRADE PHASE 3b: project induction.
  ///
  /// In en, this message translates to:
  /// **'Your project induction is not complete, so this GO will be refused when it is sent. Do not start work. You can still report a STOP.'**
  String get preStartGoWillBeRefused;

  /// UPGRADE PHASE 3b: project induction.
  ///
  /// In en, this message translates to:
  /// **'Your GO was not accepted'**
  String get preStartGoRejectedTitle;

  /// UPGRADE PHASE 3b: project induction.
  ///
  /// In en, this message translates to:
  /// **'The GO you saved without signal was refused: you are not cleared because your project induction is not complete. Do not start work. Complete your induction, then do the check again. You can still report a STOP.'**
  String get preStartGoRejectedInduction;

  /// UPGRADE PHASE 3b: project induction.
  ///
  /// In en, this message translates to:
  /// **'The check you saved without signal was refused by the safety service. Do not start work. Open the waiting list to see why, then do the check again.'**
  String get preStartGoRejectedOther;

  /// UPGRADE PHASE 3b: project induction.
  ///
  /// In en, this message translates to:
  /// **'You are not cleared: your project induction is not complete. You can\'t record a GO until you acknowledge it. You can still report a STOP.'**
  String get preStartErrorInduction;

  /// UPGRADE PHASE 3b: project induction.
  ///
  /// In en, this message translates to:
  /// **'That could not be done. Please try again.'**
  String get indErrGeneric;

  /// UPGRADE PHASE 3b: project induction.
  ///
  /// In en, this message translates to:
  /// **'You can\'t verify work you carried out. Another reviewer must check it.'**
  String get indErrNotIndependent;

  /// UPGRADE PHASE 3b: project induction.
  ///
  /// In en, this message translates to:
  /// **'Record the AI language check of exactly this text first.'**
  String get indErrNeedsCheck;

  /// UPGRADE PHASE 3b: project induction.
  ///
  /// In en, this message translates to:
  /// **'The check was for different text. Check the current text again.'**
  String get indErrCheckStale;

  /// UPGRADE PHASE 3b: project induction.
  ///
  /// In en, this message translates to:
  /// **'This project already has a version in progress. Finish or change that one.'**
  String get indErrInProgress;

  /// UPGRADE PHASE 3b: project induction.
  ///
  /// In en, this message translates to:
  /// **'Someone chosen is already inducted on the current version.'**
  String get indErrAlreadyInducted;

  /// UPGRADE PHASE 3b: project induction.
  ///
  /// In en, this message translates to:
  /// **'Publish this project\'s induction first.'**
  String get indErrNotPublished;

  /// UPGRADE PHASE 3b: project induction.
  ///
  /// In en, this message translates to:
  /// **'This induction session has closed.'**
  String get indErrSessionClosed;

  /// UPGRADE PHASE 3b: project induction.
  ///
  /// In en, this message translates to:
  /// **'The induction has been updated. Ask for a new session on the new version.'**
  String get indErrSessionOutdated;

  /// UPGRADE PHASE 3b: project induction.
  ///
  /// In en, this message translates to:
  /// **'On a shared phone, sign out and sign in yourself, then acknowledge within 10 minutes.'**
  String get indErrSharedSignIn;

  /// UPGRADE PHASE 3b: project induction.
  ///
  /// In en, this message translates to:
  /// **'That is the same Kiswahili as the current text.'**
  String get indErrSameKiswahili;

  /// UPGRADE PHASE 3b: project induction.
  ///
  /// In en, this message translates to:
  /// **'Everyone chosen must be an active Foreman or Worker on this project\'s sites.'**
  String get indErrNotOnProject;

  /// UPGRADE PHASE 3b: project induction.
  ///
  /// In en, this message translates to:
  /// **'You can\'t induct yourself.'**
  String get indErrSelf;

  /// UPGRADE PHASE 3b: project induction.
  ///
  /// In en, this message translates to:
  /// **'Both languages must be complete, with the same sections.'**
  String get indErrIncomplete;

  /// UPGRADE PHASE 3b: project induction.
  ///
  /// In en, this message translates to:
  /// **'Someone chosen is not awaiting sign-off.'**
  String get indErrNotAwaiting;

  /// UPGRADE PHASE 3b: project induction.
  ///
  /// In en, this message translates to:
  /// **'Played {percent} % — watch until no more than 2 seconds are left unplayed.'**
  String vidWatchToEnd(int percent);
}

class _AppLocalizationsDelegate
    extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  Future<AppLocalizations> load(Locale locale) {
    return SynchronousFuture<AppLocalizations>(lookupAppLocalizations(locale));
  }

  @override
  bool isSupported(Locale locale) =>
      <String>['en', 'sw'].contains(locale.languageCode);

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}

AppLocalizations lookupAppLocalizations(Locale locale) {
  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'en':
      return AppLocalizationsEn();
    case 'sw':
      return AppLocalizationsSw();
  }

  throw FlutterError(
    'AppLocalizations.delegate failed to load unsupported locale "$locale". This is likely '
    'an issue with the localizations generation tool. Please file an issue '
    'on GitHub with a reproducible sample app and the gen-l10n configuration '
    'that was used.',
  );
}
