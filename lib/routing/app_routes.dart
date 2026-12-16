/// Named route paths for the app. Kept as plain string constants so
/// go_router config and any `context.go(...)` calls stay typo-safe.
class AppRoutes {
  AppRoutes._();

  static const String sessionLoading = '/session-loading';
  static const String login = '/login';
  static const String register = '/register';

  /// Where a self-registered user waits until an approver acts on their
  /// account.
  static const String pendingApproval = '/pending-approval';
  static const String accessDenied = '/access-denied';

  /// The approval inbox, reachable only by a user whose role authorizes
  /// reviewing pending accounts. Note this is an *operational* route: it
  /// also requires an active account, like everything else in the shell.
  static const String pendingApprovals = '/pending-approvals';

  /// The Active Users list, gated the same as [pendingApprovals]: any role
  /// that may review pending accounts may also manage already-reviewed ones.
  static const String activeUsers = '/active-users';

  /// The Suspended/Rejected Users list, gated the same as [pendingApprovals].
  static const String suspendedUsers = '/suspended-users';

  /// The Sites screen for one organization/project. Reachable by Admin (any
  /// organization) or [AppRole.siteManager] (JV ALMA CIS-wide, per the
  /// single-company model) — see [SitesScreen]'s `canManage` getter. Reached
  /// via a card tap on [AppRoutes.projects]'s [ProjectsScreen], not a
  /// standalone nav destination. [manageSiteWorkers] is where a Site
  /// Manager's actual write authority over a site (worker assignment) is
  /// exposed.
  static const String manageSites = '/administration/sites';

  /// The worker-assignment screen for one site. Reachable by Admin (any
  /// organization) or [AppRole.siteManager] (the organization(s) they
  /// manage) — see [SiteWorkersScreen]'s `canManage` getter. This is where
  /// `assignWorkerToSite`/`removeWorkerFromSite` are actually exposed in the
  /// UI.
  static const String manageSiteWorkers = '/administration/sites/workers';

  /// The Safety Meeting Points management screen. Reachable by Admin (any
  /// organization) or an [AppRole.siteManager] of the matching organization
  /// — field-level content a Site Manager prepares for their own Foremen
  /// (PROJECT_CONTEXT.md §12/§16), NOT the same `admin`-only shape as
  /// [manageSafetyLearning] — see [SafetyMeetingPointsScreen]'s `canManage`
  /// getter.
  static const String manageSafetyMeetingPoints =
      '/administration/safety-meeting-points';

  /// The administrator-facing Daily Safety Meetings list for one
  /// organization — a review/history function, not the foreman's
  /// operational meeting workspace ([AppRoutes.dailySafetyMeetings]). Gated
  /// the same as [manageSafetyMeetingPoints]; see
  /// [AdminDailySafetyMeetingsScreen]'s `canManage` getter.
  ///
  /// This is a System Administrator's path to an *other* organization's
  /// meetings (via the Organizations drill-down); a reviewer viewing their
  /// own organization's meetings reaches the same screen through
  /// [dailySafetyMeetings] instead, which dispatches by role — see
  /// [DailySafetyMeetingsRouterScreen].
  static const String manageDailySafetyMeetings =
      '/administration/daily-safety-meetings';

  static const String dashboard = '/dashboard';

  /// A Foreman's read-only view of the Workers assigned to their own
  /// site(s) — see [MyWorkersScreen]. Not route-gated beyond the
  /// authenticated-user redirect: the screen itself is a no-op for any
  /// role other than a site-assigned Foreman, matching the pattern used by
  /// [DailySafetyMeetingScreen]/[DailySafetyMeetingsRouterScreen].
  static const String workers = '/workers';

  /// The sidebar's "Operations" destination and the app's single Projects
  /// entry point: resolves the signed-in user's one (JV ALMA CIS)
  /// organization directly and shows [ProjectsScreen] for it (see
  /// [ProjectsRouterScreen]) — the only way Projects is reached; there is
  /// no separate Organizations list to navigate through first. Tapping a
  /// project card from here carries `(organization, project)` forward as
  /// route `extra` to reach [AppRoutes.manageSites], and so on down to
  /// Activities/Workers.
  static const String projects = '/projects';
  static const String sites = '/sites';
  static const String safetyMeetingPoints = '/safety-meeting-points';

  /// The bottom-nav "Meetings" destination — dispatches by role via
  /// [DailySafetyMeetingsRouterScreen]: the foreman's own operational
  /// workspace, or the read-only organization-wide review screen for any
  /// other role [AppRole.canReviewDailySafetyMeetings] grants.
  static const String dailySafetyMeetings = '/daily-safety-meetings';
  static const String hazards = '/hazards';
  static const String incidents = '/incidents';

  /// The "Report a Safety Issue" chooser — one way in for hazards,
  /// near-misses and incidents.
  static const String reportSafetyIssue = '/report-safety-issue';

  /// Stops of work: the list, recording one (Foreman, Safety Officer) and
  /// authorising work to resume (Safety Officer only).
  static const String stopWork = '/stop-work';

  /// Daily site inspections and weekly HSE walk-downs.
  static const String inspections = '/inspections';

  /// Weekly employee and monthly supervisory safety meetings.
  static const String safetyMeetings = '/safety-meetings';

  /// Risk assessments — Activity Hazard Analyses (AHA).
  static const String riskAssessments = '/risk-assessments';

  /// Monthly man-hours per site (Safety Plan 8a).
  static const String manHours = '/man-hours';
  static const String correctiveActions = '/corrective-actions';
  static const String safetyAlerts = '/safety-alerts';
  static const String notifications = '/notifications';
  static const String reports = '/reports';
  static const String analytics = '/analytics';

  static const String administration = '/administration';

  /// Account, appearance, notifications and Sign Out — every role.
  static const String settings = '/settings';

  /// R2 Safety Plans: the landing page (Admin: plans and work in progress;
  /// Safety Officer: review queue; Site Manager: published baselines), one
  /// plan's versions, and one version's workspace. The plan and version
  /// screens take `org`, `plan` and `version` query parameters.
  static const String safetyPlans = '/safety-plans';
  static const String safetyPlan = '/safety-plans/plan';
  static const String safetyPlanVersion = '/safety-plans/version';

  /// R3 work schedule: the Site Manager's Weekly Planner (UPGRADE PHASE 1)
  /// and the Foreman's and Worker's read-only assigned work. Not the Safety
  /// Officer (she has [thisWeekOnSite]) and never the Admin.
  static const String workSchedule = '/work-schedule';

  /// UPGRADE PHASE 1: the Safety Officer's read-only "This Week on Site".
  static const String thisWeekOnSite = '/this-week-on-site';

  /// UPGRADE PHASE 1: the Safety Officer's Reviews inbox (weekly safety
  /// reviews).
  static const String reviews = '/reviews';

  /// R4: briefings before work — a Foreman's/Worker's own videos and
  /// acknowledgements, and the crew view (Foremen, Site Managers, Safety
  /// Officers). Never the Admin.
  static const String briefings = '/briefings';

  /// R4: the safety video library (Admin manages content; Safety Officer
  /// read-only).
  static const String learningVideos = '/learning-videos';

  /// UPGRADE PHASE 3b: project induction for all five roles (each sees
  /// only its own actions; the callables enforce them).
  static const String projectInduction = '/project-induction';

  /// R4: questions and concerns about videos and briefings.
  static const String learningConcerns = '/learning-concerns';
}
