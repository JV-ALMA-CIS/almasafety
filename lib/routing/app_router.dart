import '../l10n/l10n.dart';
import '../features/man_hours/presentation/man_hours_screen.dart';
import '../features/work_schedule/presentation/reviews_inbox_screen.dart';
import '../features/work_schedule/presentation/weekly_planner_screen.dart';
import '../features/work_schedule/presentation/work_schedule_screen.dart';
import '../features/learning_videos/presentation/briefings_screen.dart';
import '../features/induction/presentation/induction_screen.dart';
import '../features/learning_videos/presentation/learning_concerns_screen.dart';
import '../features/learning_videos/presentation/video_library_screen.dart';
import '../features/safety_plans/presentation/safety_plan_screen.dart';
import '../features/safety_plans/presentation/safety_plan_version_screen.dart';
import '../features/safety_plans/presentation/safety_plans_screen.dart';
import 'package:flutter/material.dart';
import '../features/inspections/presentation/inspections_screen.dart';
import '../features/risk_assessments/presentation/risk_assessments_screen.dart';
import '../features/safety_meetings/presentation/safety_meetings_screen.dart';
import '../features/safety_reporting/presentation/report_safety_issue_screen.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import '../core/services/session_controller.dart';
import '../core/widgets/placeholder_screen.dart';
import '../features/dashboard/presentation/dashboard_router_screen.dart';
import '../features/authentication/domain/account_status.dart';
import '../features/authentication/domain/app_role.dart';
import '../features/authentication/presentation/access_denied_screen.dart';
import '../features/authentication/presentation/administration_screen.dart';
import '../features/authentication/presentation/login_screen.dart';
import '../features/authentication/presentation/organization_users_screen.dart';
import '../features/authentication/presentation/pending_approval_screen.dart';
import '../features/authentication/presentation/pending_approvals_screen.dart';
import '../features/authentication/presentation/register_screen.dart';
import '../features/authentication/presentation/session_loading_screen.dart';
import '../features/organizations/domain/organization.dart';
import '../features/organizations/domain/project.dart';
import '../features/organizations/domain/site.dart';
import '../features/organizations/presentation/my_workers_screen.dart';
import '../features/organizations/presentation/projects_router_screen.dart';
import '../features/organizations/presentation/site_workers_screen.dart';
import '../features/organizations/presentation/sites_screen.dart';
import '../features/safety_meeting_points/presentation/my_safety_meeting_points_screen.dart';
import '../features/safety_meeting_points/presentation/safety_meeting_points_screen.dart';
import '../features/daily_safety_meetings/presentation/admin_daily_safety_meetings_screen.dart';
import '../features/daily_safety_meetings/presentation/daily_safety_meetings_router_screen.dart';
import '../features/hazards/presentation/hazards_router_screen.dart';
import '../features/incidents/presentation/incidents_screen.dart';
import '../features/analytics/presentation/analytics_screen.dart';
import '../features/corrective_actions/presentation/corrective_actions_router_screen.dart';
import '../features/notifications/presentation/notifications_screen.dart';
import '../features/reports/presentation/reports_screen.dart';
import '../features/safety_alerts/presentation/safety_alerts_screen.dart';
import '../features/settings/presentation/settings_screen.dart';
import '../features/stop_work/presentation/stop_work_screen.dart';
import 'app_routes.dart';
import '../core/navigation/overlay_history.dart';
import 'app_shell.dart';
import 'route_extra_codec.dart';

/// The routes reachable without a signed-in, approved account. Everything
/// else is operational and requires [AuthStatus.authenticated].
const Set<String> _publicRoutes = {AppRoutes.login, AppRoutes.register};

/// The only routes an [AppRole.safetyOfficer] may open — see [authRedirect].
///
/// Organization-wide safety oversight: features render read-only except
/// explicitly assigned safety-review actions such as plan, schedule and
/// daily-briefing review; the callables enforce those boundaries.
/// Deliberately absent: account review and user lists, Site and
/// Activity Workers (workforce assignment), the learning library and
/// meeting-point authoring, man-hours entry, and every other administration
/// route.
const Set<String> safetyOfficerRoutes = {
  AppRoutes.dashboard,
  AppRoutes.notifications,
  AppRoutes.settings,
  // Projects -> Sites (read-only drill-down).
  AppRoutes.projects,
  AppRoutes.manageSites,
  // BRIEF / WORK / REPORT / CORRECT.
  AppRoutes.reportSafetyIssue,
  AppRoutes.stopWork,
  AppRoutes.dailySafetyMeetings,
  AppRoutes.safetyMeetings,
  AppRoutes.hazards,
  AppRoutes.incidents,
  AppRoutes.inspections,
  AppRoutes.riskAssessments,
  AppRoutes.correctiveActions,
  AppRoutes.safetyAlerts,
  // LEARN / PROVE.
  AppRoutes.analytics,
  AppRoutes.reports,
  // R2: the Safety Plan review queue and workspace.
  AppRoutes.safetyPlans,
  AppRoutes.safetyPlan,
  AppRoutes.safetyPlanVersion,
  // UPGRADE PHASE 1 (G4): no operational schedule and no make-safe
  // review — a read-only "This Week on Site" and the Reviews inbox.
  AppRoutes.thisWeekOnSite,
  AppRoutes.reviews,
  // R4: crew briefings, the video library (read-only) and concerns.
  AppRoutes.briefings,
  AppRoutes.learningVideos,
  AppRoutes.learningConcerns,
  // UPGRADE PHASE 3b: verify induction content and run inductions.
  AppRoutes.projectInduction,
};

/// A SUSPENDED Safety Officer membership reaches only its dashboard (which
/// shows the suspension notice), notifications and Settings.
/// R1: every route the restricted, SYSTEM-ONLY Admin may reach — system
/// administration only: accounts and approvals, people and site
/// assignment, organization/project/site structure, notifications and
/// Settings. No operational safety screen (meetings, hazards, incidents,
/// inspections, corrective actions, alerts, Stop Work, risk assessments,
/// learning, man-hours, activities, analytics, reports) is in this list,
/// so a typed URL or stale link sends the Admin to the dashboard. UX only:
/// the callables and rules refuse the same actions and reads.
const Set<String> systemAdministratorRoutes = {
  AppRoutes.dashboard,
  AppRoutes.notifications,
  AppRoutes.settings,
  AppRoutes.administration,
  AppRoutes.pendingApprovals,
  AppRoutes.activeUsers,
  AppRoutes.suspendedUsers,
  AppRoutes.projects,
  AppRoutes.sites,
  AppRoutes.manageSites,
  AppRoutes.manageSiteWorkers,
  AppRoutes.workers,
  // R2: uploading and publishing Safety Plans (content governance).
  AppRoutes.safetyPlans,
  AppRoutes.safetyPlan,
  AppRoutes.safetyPlanVersion,
  // R4: video content governance only — never worker briefings,
  // acknowledgements or learning concerns (operational records).
  AppRoutes.learningVideos,
  // UPGRADE PHASE 3b: induction content (draft, AI check, adopt) only.
  AppRoutes.projectInduction,
};

/// UPGRADE PHASE 1: routes only an active Safety Officer opens.
const Set<String> _safetyOfficerOnlyRoutes = {
  AppRoutes.thisWeekOnSite,
  AppRoutes.reviews,
};

const Set<String> _suspendedSafetyOfficerRoutes = {
  AppRoutes.dashboard,
  AppRoutes.notifications,
  AppRoutes.settings,
};

/// App-wide router configuration.
///
/// Route guarding reads [SessionController.status]:
/// - [AuthStatus.loading]/[AuthStatus.loadingProfile]: show a loading
///   screen while Firebase restores the session / the profile loads.
/// - [AuthStatus.unauthenticated]/[AuthStatus.authenticating]/
///   [AuthStatus.error]: the login or registration screen, whichever the
///   user is on; those screens render the in-flight and error states
///   themselves.
/// - [AuthStatus.pending]: the pending-approval screen.
/// - [AuthStatus.suspended]/[AuthStatus.rejected]/
///   [AuthStatus.profileMissing]: /access-denied, which explains which of
///   the three applies.
/// - [AuthStatus.authenticated]: normal app access.
///
/// An operational route therefore requires BOTH a Firebase user and a loaded
/// profile with `accountStatus == active` — [AuthStatus.authenticated] is
/// the only status that falls through to the shell routes.
///
/// This redirect is a UX convenience only — it prevents showing screens the
/// user has no data for, but the actual authorization boundary is
/// firestore.rules. A modified client that skipped this redirect would
/// still be blocked from reading/writing data by the rules.
///
/// [canReviewPendingAccounts] gates [AppRoutes.pendingApprovals],
/// [AppRoutes.activeUsers] and [AppRoutes.suspendedUsers] — managing
/// already-reviewed users is part of the same review authority as reviewing
/// pending ones. [isPlatformAdministrator] additionally gates
/// [AppRoutes.administration]. A user whose role does not authorize the
/// route is sent to the dashboard exactly as if the route did not exist.
/// This is UX only — the callables behind these screens verify the same role
/// server-side against the caller's stored profile, and Firestore rules deny
/// every client a direct read of another user's document regardless.
///
/// Pure redirect decision, isolated from GoRouterState so it can be unit
/// tested directly. Returns the path to redirect to, or null to allow the
/// current [matchedLocation] to render. Every branch returns null when
/// already at its destination, so no redirect loop is possible.
///
/// [isSafetyOfficer]: the active membership's role is
/// [AppRole.safetyOfficer]. She reaches only [safetyOfficerRoutes] (PHASE 2:
/// the read-only oversight screens) — or, when [safetyOfficerActive] is
/// false (a suspended membership), only the dashboard, notifications and
/// Settings. Every other route sends her to the dashboard. Like every other
/// check here, UX only; the rules and callables enforce the same boundary.
String? authRedirect(
  AuthStatus status,
  String matchedLocation, {
  bool canReviewPendingAccounts = false,
  bool isPlatformAdministrator = false,
  bool canManageOrgContent = false,
  bool isSafetyOfficer = false,
  bool safetyOfficerActive = true,
}) {
  final publicRoute = _publicRoutes.contains(matchedLocation);
  final pendingRoute = matchedLocation == AppRoutes.pendingApproval;
  final deniedRoute = matchedLocation == AppRoutes.accessDenied;
  final loadingRoute = matchedLocation == AppRoutes.sessionLoading;
  final reviewRoute =
      matchedLocation == AppRoutes.pendingApprovals ||
      matchedLocation == AppRoutes.activeUsers ||
      matchedLocation == AppRoutes.suspendedUsers;
  // Org/project/site/activity/worker management — reachable by both `admin`
  // (any organization) and `siteManager` (the organization(s) they manage;
  // enforced server-side, this is UX only). `manageDailySafetyMeetings` is
  // the read-only Administrator meeting list (PROJECT_CONTEXT.md §22A),
  // which `siteManager` may also review. `manageSafetyMeetingPoints` is
  // field-level, per-organization content a Site Manager prepares for their
  // own Foremen (PROJECT_CONTEXT.md §12/§16) — see
  // `safety_meeting_point_callable.ts`'s `requireOrganizationScopedManager`
  // — deliberately NOT grouped with `manageSafetyLearning` below, which
  // stays `admin`-only.
  final administrationRoute =
      matchedLocation == AppRoutes.administration ||
      matchedLocation == AppRoutes.manageSites ||
      matchedLocation == AppRoutes.manageSiteWorkers ||
      matchedLocation == AppRoutes.manageDailySafetyMeetings ||
      matchedLocation == AppRoutes.manageSafetyMeetingPoints ||
      // R2: published Safety Plan baselines (Site Managers).
      matchedLocation == AppRoutes.safetyPlans ||
      matchedLocation == AppRoutes.safetyPlan ||
      matchedLocation == AppRoutes.safetyPlanVersion;

  switch (status) {
    case AuthStatus.loading:
    case AuthStatus.loadingProfile:
      return loadingRoute ? null : AppRoutes.sessionLoading;
    case AuthStatus.unauthenticated:
    case AuthStatus.authenticating:
    case AuthStatus.error:
      // Signed-out users may move freely between login and registration;
      // anything else lands on login.
      return publicRoute ? null : AppRoutes.login;
    case AuthStatus.pending:
      return pendingRoute ? null : AppRoutes.pendingApproval;
    case AuthStatus.suspended:
    case AuthStatus.rejected:
    case AuthStatus.profileMissing:
      return deniedRoute ? null : AppRoutes.accessDenied;
    case AuthStatus.authenticated:
      if (publicRoute || pendingRoute || deniedRoute || loadingRoute) {
        return AppRoutes.dashboard;
      }
      // Decisive for the system-only Admin (R1): its allowlist is the
      // whole answer — no operational safety route is reachable.
      if (isPlatformAdministrator) {
        return systemAdministratorRoutes.contains(matchedLocation)
            ? null
            : AppRoutes.dashboard;
      }
      // Decisive for a Safety Officer: her allowlist is the whole answer
      // (it includes a few read-only drill-downs that the manager-only
      // administration check below would otherwise refuse). A SUSPENDED
      // Safety Officer membership keeps only the minimal set.
      if (isSafetyOfficer && !isPlatformAdministrator) {
        final allowed = safetyOfficerActive
            ? safetyOfficerRoutes
            : _suspendedSafetyOfficerRoutes;
        return allowed.contains(matchedLocation) ? null : AppRoutes.dashboard;
      }
      if (_safetyOfficerOnlyRoutes.contains(matchedLocation)) {
        return AppRoutes.dashboard;
      }
      // Role-gated routes. An active user whose role does not authorize one
      // is treated exactly as they would be for any route they cannot
      // reach — sent to the dashboard, told nothing about what exists
      // behind it.
      if (reviewRoute && !canReviewPendingAccounts) {
        return AppRoutes.dashboard;
      }
      if (administrationRoute &&
          !isPlatformAdministrator &&
          !canManageOrgContent) {
        return AppRoutes.dashboard;
      }
      return null;
  }
}

GoRouter buildAppRouter(SessionController session) {
  return GoRouter(
    initialLocation: AppRoutes.sessionLoading,
    // Keeps drill-down context (`extra`) across browser Back/Forward.
    extraCodec: RouteExtraCodec(),
    // Browser/Android Back closes a pushed screen or dialog first.
    observers: [OverlayHistory.instance.observer()],
    refreshListenable: session,
    redirect: (context, state) => authRedirect(
      session.status,
      state.matchedLocation,
      // A non-Admin's role — including canReviewPendingAccounts/
      // canManageOrgContent — now lives on their active membership, not on
      // UserProfile.platformRole, which is admin-only under the multi-org
      // membership model. profile?.canX defaults to false rather than null,
      // so this must be `||`, not `??`, or the membership check would never
      // be reached.
      canReviewPendingAccounts:
          (session.profile?.canReviewPendingAccounts ?? false) ||
          (session.activeMembership?.role.canReviewPendingAccounts ?? false),
      isPlatformAdministrator:
          session.profile?.isPlatformAdministrator ?? false,
      canManageOrgContent:
          (session.profile?.canManageOrgContent ?? false) ||
          (session.activeMembership?.role.canManageOrgContent ?? false),
      isSafetyOfficer: session.activeMembership?.role == AppRole.safetyOfficer,
      safetyOfficerActive: session.isSafetyOversightReadOnly,
    ),
    routes: [
      GoRoute(
        path: AppRoutes.sessionLoading,
        builder: (context, state) => const SessionLoadingScreen(),
      ),
      GoRoute(
        path: AppRoutes.login,
        builder: (context, state) => const LoginScreen(),
      ),
      GoRoute(
        path: AppRoutes.register,
        builder: (context, state) => const RegisterScreen(),
      ),
      GoRoute(
        path: AppRoutes.pendingApproval,
        builder: (context, state) => const PendingApprovalScreen(),
      ),
      GoRoute(
        path: AppRoutes.accessDenied,
        builder: (context, state) => const AccessDeniedScreen(),
      ),
      ShellRoute(
        observers: [OverlayHistory.instance.observer()],
        builder: (context, state, child) => AppShell(child: child),
        routes: [
          GoRoute(
            path: AppRoutes.dashboard,
            builder: (context, state) => const DashboardRouterScreen(),
          ),
          GoRoute(
            path: AppRoutes.pendingApprovals,
            builder: (context, state) => const PendingApprovalsScreen(),
          ),
          GoRoute(
            path: AppRoutes.activeUsers,
            builder: (context, state) => OrganizationUsersScreen(
              statuses: const [AccountStatus.active],
              title: context.l10n.navActiveUsers,
            ),
          ),
          GoRoute(
            path: AppRoutes.suspendedUsers,
            builder: (context, state) => OrganizationUsersScreen(
              statuses: const [AccountStatus.suspended, AccountStatus.rejected],
              title: context.l10n.admSuspendedTitle,
            ),
          ),
          GoRoute(
            path: AppRoutes.workers,
            builder: (context, state) => const MyWorkersScreen(),
          ),
          GoRoute(
            path: AppRoutes.projects,
            builder: (context, state) => const ProjectsRouterScreen(),
          ),
          GoRoute(
            path: AppRoutes.sites,
            builder: (context, state) => const PlaceholderScreen(
              featureName: 'Sites',
              icon: Icons.location_city_outlined,
            ),
          ),
          GoRoute(
            path: AppRoutes.safetyMeetingPoints,
            builder: (context, state) => const MySafetyMeetingPointsScreen(),
          ),
          GoRoute(
            path: AppRoutes.dailySafetyMeetings,
            builder: (context, state) =>
                const DailySafetyMeetingsRouterScreen(),
          ),
          GoRoute(
            path: AppRoutes.hazards,
            builder: (context, state) => const HazardsRouterScreen(),
          ),
          GoRoute(
            path: AppRoutes.incidents,
            builder: (context, state) => const IncidentsScreen(),
          ),
          GoRoute(
            path: AppRoutes.inspections,
            builder: (context, state) => const InspectionsScreen(),
          ),
          GoRoute(
            path: AppRoutes.safetyMeetings,
            builder: (context, state) => const SafetyMeetingsScreen(),
          ),
          GoRoute(
            path: AppRoutes.riskAssessments,
            builder: (context, state) => const RiskAssessmentsScreen(),
          ),
          GoRoute(
            path: AppRoutes.manHours,
            builder: (context, state) => const ManHoursScreen(),
          ),
          GoRoute(
            path: AppRoutes.reportSafetyIssue,
            builder: (context, state) =>
                const ReportSafetyIssueScreen(embedded: true),
          ),
          GoRoute(
            path: AppRoutes.stopWork,
            builder: (context, state) => const StopWorkScreen(),
          ),
          GoRoute(
            path: AppRoutes.correctiveActions,
            builder: (context, state) => const CorrectiveActionsRouterScreen(),
          ),
          GoRoute(
            path: AppRoutes.safetyAlerts,
            builder: (context, state) => const SafetyAlertsScreen(),
          ),
          GoRoute(
            path: AppRoutes.notifications,
            builder: (context, state) => const NotificationsScreen(),
          ),
          GoRoute(
            path: AppRoutes.reports,
            builder: (context, state) => const ReportsScreen(),
          ),
          GoRoute(
            path: AppRoutes.analytics,
            builder: (context, state) => const AnalyticsScreen(),
          ),
          GoRoute(
            path: AppRoutes.administration,
            builder: (context, state) => const AdministrationScreen(),
          ),
          GoRoute(
            path: AppRoutes.settings,
            builder: (context, state) => const SettingsScreen(),
          ),
          GoRoute(
            path: AppRoutes.safetyPlans,
            builder: (context, state) => const SafetyPlansScreen(),
          ),
          GoRoute(
            path: AppRoutes.workSchedule,
            // UPGRADE PHASE 1: the Site Manager plans in the Weekly
            // Planner; Foremen and Workers see their work read-only.
            builder: (context, state) =>
                context.read<SessionController>().activeMembership?.role ==
                    AppRole.siteManager
                ? const WeeklyPlannerScreen()
                : const WorkScheduleScreen(),
          ),
          GoRoute(
            path: AppRoutes.thisWeekOnSite,
            builder: (context, state) => const WorkScheduleScreen(),
          ),
          GoRoute(
            path: AppRoutes.reviews,
            builder: (context, state) => const ReviewsInboxScreen(),
          ),
          GoRoute(
            path: AppRoutes.briefings,
            builder: (context, state) => BriefingsScreen(
              focusRequirementId: state.uri.queryParameters['requirement'],
              focusDailyBriefingId: state.uri.queryParameters['dailyBriefing'],
            ),
          ),
          GoRoute(
            path: AppRoutes.learningVideos,
            builder: (context, state) => const VideoLibraryScreen(),
          ),
          GoRoute(
            path: AppRoutes.projectInduction,
            builder: (context, state) => const InductionScreen(),
          ),
          GoRoute(
            path: AppRoutes.learningConcerns,
            builder: (context, state) => const LearningConcernsScreen(),
          ),
          GoRoute(
            path: AppRoutes.safetyPlan,
            builder: (context, state) {
              final q = state.uri.queryParameters;
              final org = q['org'];
              final plan = q['plan'];
              if (org == null || plan == null) {
                return const SafetyPlansScreen();
              }
              return SafetyPlanScreen(organizationId: org, planId: plan);
            },
          ),
          GoRoute(
            path: AppRoutes.safetyPlanVersion,
            builder: (context, state) {
              final q = state.uri.queryParameters;
              final org = q['org'];
              final plan = q['plan'];
              final version = q['version'];
              if (org == null || plan == null || version == null) {
                return const SafetyPlansScreen();
              }
              return SafetyPlanVersionScreen(
                organizationId: org,
                planId: plan,
                versionId: version,
                autoExtract: state.uri.queryParameters['extract'] == '1',
              );
            },
          ),
          GoRoute(
            path: AppRoutes.manageSites,
            // Reached only via a Card tap on ProjectsScreen, which supplies
            // the (organization, project) pair as `extra`. Typing this URL
            // directly (or refreshing on it) loses that context — there is
            // nothing to fall back to but Projects itself
            // ([ProjectsRouterScreen], which re-resolves the signed-in
            // user's own — single, JV ALMA CIS — organization; PHASE 1
            // removed the old Organizations-list fallback along with
            // Organizations as a nav destination).
            builder: (context, state) {
              final extra = state.extra;
              if (extra is! ({Organization organization, Project project})) {
                return const ProjectsRouterScreen();
              }
              return SitesScreen(
                organization: extra.organization,
                project: extra.project,
              );
            },
          ),
          GoRoute(
            path: AppRoutes.manageSiteWorkers,
            // Reached only via a Card tap on SitesScreen, which supplies
            // the (organization, project, site) triple as `extra` — the same
            // shape manageActivities uses. Same fallback reasoning as
            // manageSites above.
            builder: (context, state) {
              final extra = state.extra;
              if (extra
                  is! ({
                    Organization organization,
                    Project project,
                    Site site,
                  })) {
                return const ProjectsRouterScreen();
              }
              return SiteWorkersScreen(
                organization: extra.organization,
                project: extra.project,
                site: extra.site,
              );
            },
          ),
          GoRoute(
            path: AppRoutes.manageSafetyMeetingPoints,
            // Reachable directly from the sidebar's "Safety Meeting
            // Points" entry (no `extra` at all) — SafetyMeetingPointsScreen
            // already falls back to the signed-in user's own
            // activeOrganizationId when `organizationId` is omitted, so no
            // Organizations-list fallback is needed here.
            builder: (context, state) {
              final organization = state.extra;
              return SafetyMeetingPointsScreen(
                organizationId: organization is Organization
                    ? organization.id
                    : null,
              );
            },
          ),
          GoRoute(
            path: AppRoutes.manageDailySafetyMeetings,
            // Same `extra` contract as manageSafetyLearning above.
            builder: (context, state) {
              final organization = state.extra;
              if (organization is! Organization) {
                return const ProjectsRouterScreen();
              }
              return AdminDailySafetyMeetingsScreen(organization: organization);
            },
          ),
        ],
      ),
    ],
  );
}

/// Convenience accessor used by [main.dart] to build the router with the
/// session controller from Provider context.
GoRouter appRouterFrom(BuildContext context) {
  return buildAppRouter(context.read<SessionController>());
}
