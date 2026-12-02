/// The platform authorization role model (PROJECT_CONTEXT.md §12–19).
///
/// JVA Safety uses exactly four platform authorization roles, stored on
/// [UserProfile.platformRole] (Firestore field `platformRole`). The type
/// itself keeps the name `AppRole` for historical/call-site continuity —
/// only the *field* it is stored in was renamed from `role` to
/// `platformRole` — but every value and capability below reflects the new
/// 4-role model, not the old 7-role one.
///
/// This is a migration down from an earlier 7-value model
/// (`systemAdministrator` / `organizationAdministrator` / `safetyManager` /
/// `siteSuperintendent` / `siteSupervisor` / `foreman` / `worker`). The
/// mapping:
///
///  - `systemAdministrator` -> [admin]
///  - `organizationAdministrator` -> split: org-creation and
///    project/site/activity/Foreman management moved to [siteManager];
///    Safety Learning library, Safety Meeting Point library management and
///    org-wide oversight moved to [admin]
///  - `safetyManager` -> folded into [siteManager]
///  - `siteSuperintendent` -> [siteManager]
///  - `siteSupervisor` -> merged into [foreman]
///  - `foreman` -> [foreman] (unchanged)
///  - `worker` -> [worker] (unchanged)
///
/// A role grants authority only within the holder's own organization(s) —
/// [admin] is the sole platform-level exception (PROJECT_CONTEXT.md §12,
/// §18): it exists so the very first account on a fresh deployment can
/// operate before any organization exists to scope it to. It is never
/// reachable through registration or through the in-app review flow — see
/// `functions/src/scripts/approve_account.ts`'s `bootstrap-admin` command,
/// the only path that can grant it, gated on possession of service-account
/// credentials rather than any in-app authorization.
///
/// [worker] has no approval or assignment authority at all over other
/// accounts. [foreman] approves/manages [worker] accounts within their own
/// assigned site(s) only.
///
/// [safetyOfficer] ("Safety Officer") is a fifth, separate role added after
/// that migration — a JV ALMA C.I.S. employee responsible for safety
/// oversight across every project and site of their organization. It is
/// NOT the historical `safetyManager` value, which stays unrecognised by
/// [tryFromId] (fail closed), so no stale document can silently become one.
/// Only an Admin grants, changes or suspends it (enforced in
/// `functions/src/approval_callable.ts`); it reviews no accounts, manages
/// no organization content, and its membership `siteIds` is always empty —
/// its scope is the whole organization. Feature access for this role is
/// added in later phases; every capability flag below is `false` for it.
enum AppRole {
  admin,
  siteManager,
  foreman,
  worker,
  safetyOfficer;

  /// The value stored in the Firestore `platformRole` field.
  String get id => name;

  String get label => switch (this) {
    AppRole.admin => 'Admin',
    AppRole.siteManager => 'Site Manager',
    AppRole.foreman => 'Foreman / Site Supervisor',
    AppRole.worker => 'Worker',
    AppRole.safetyOfficer => 'Safety Officer',
  };

  /// Whether this role may review pending accounts (approve/reject) and
  /// assign an organization, role and worker type.
  ///
  /// [foreman] is included here — unlike the old model's excluded
  /// `siteSupervisor` — because §16 now grants Foreman approval authority
  /// over Workers on their own assigned site(s), and site assignment exists
  /// as a concept in the data model. The callables scope this further to
  /// "within the caller's own site(s)/organization(s)"; this flag only says
  /// the role family is capable of reviewing at all.
  bool get canReviewPendingAccounts => switch (this) {
    AppRole.admin => true,
    AppRole.siteManager => true,
    AppRole.foreman => true,
    AppRole.worker => false,
    AppRole.safetyOfficer => false,
  };

  /// Whether this role has platform-wide authority not scoped to any single
  /// organization — only [admin].
  bool get isPlatformLevel => this == AppRole.admin;

  /// Whether this role may review completed Daily Safety Meetings
  /// organization-wide (`AdminDailySafetyMeetingsScreen`) — a read-only
  /// authority, distinct from [canReviewPendingAccounts].
  ///
  /// DECISION: [foreman] is deliberately **excluded** here, even though the
  /// old model's merged-in `siteSupervisor` value had this flag. Per
  /// PROJECT_CONTEXT.md §16/§21/§22A, the Foreman's role with respect to
  /// Daily Safety Meetings is to **conduct and record** them in their own
  /// Meeting Workspace, not to review other Foremen's meetings in the
  /// read-only Administrator meeting list — that reviewing capacity belongs
  /// to [siteManager] and [admin] only ("Reviewed by: Site Manager / Site
  /// Superintendent, Admin" — §22A). A Foreman already sees their own
  /// meeting history through the Meeting Workspace, which does not use this
  /// flag.
  bool get canReviewDailySafetyMeetings => switch (this) {
    // R1: the system-only Admin reviews no operational safety record.
    AppRole.admin => false,
    AppRole.siteManager => true,
    AppRole.foreman => false,
    AppRole.worker => false,
    AppRole.safetyOfficer => false,
  };

  /// Whether this role may assign [AppRole] values to other users.
  ///
  /// Same grant as [canReviewPendingAccounts]: the two are exercised
  /// together at review time (an approver assigns organization, role and
  /// worker type in one action), so they share one authority boundary today.
  bool get canAssignRole => canReviewPendingAccounts;

  /// Only privileged roles may be granted through account review — a Worker
  /// is a legitimate assignment outcome, but cannot *be* the reviewer, and
  /// this app never lets a target choose its own role.
  bool get isAuthorizedReviewerRole => canReviewPendingAccounts;

  /// Whether this role may create a new organization, becoming its
  /// operational manager (PROJECT_CONTEXT.md §12, "Organization Hierarchy").
  /// [admin] may also create organizations as part of platform-level
  /// administration.
  bool get canCreateOrganization => switch (this) {
    AppRole.admin => true,
    AppRole.siteManager => true,
    AppRole.foreman => false,
    AppRole.worker => false,
    AppRole.safetyOfficer => false,
  };

  /// Whether this role manages the NON-video Safety Learning library items.
  /// R1: no role does — the system-only Admin no longer authors safety
  /// content, and non-video learning is being retired (video-only model).
  /// Existing items stay readable as historical records.
  bool get canManageSafetyLearningLibrary => false;

  /// Whether this role may add, edit, deactivate and set quizzes on VIDEO
  /// learning items (Safety Videos) — organization-wide, not just their own
  /// sites. Every other learning type stays [canManageSafetyLearningLibrary]
  /// only. Mirrors `requireLibraryAuthor` in `safety_learning_callable.ts`,
  /// which is the real authority: this only decides what the UI offers.
  bool get canAuthorSafetyVideos => switch (this) {
    // R1: the system-only Admin authors no safety content.
    AppRole.admin => false,
    AppRole.siteManager => true,
    AppRole.foreman => false,
    AppRole.worker => false,
    AppRole.safetyOfficer => false,
  };

  /// Whether this role manages the Safety Meeting Point library — a Site
  /// Manager, matching `requireOrganizationScopedManager` in
  /// `safety_meeting_point_callable.ts`. R1: never the system-only Admin.
  bool get canManageSafetyMeetingPointLibrary => this == AppRole.siteManager;

  /// Whether this role may approve/manage Foreman accounts within the
  /// organization(s) it manages (PROJECT_CONTEXT.md §16).
  bool get canApproveForemen => switch (this) {
    AppRole.admin => true,
    AppRole.siteManager => true,
    AppRole.foreman => false,
    AppRole.worker => false,
    AppRole.safetyOfficer => false,
  };

  /// Whether this role may approve/register Worker accounts within its own
  /// assigned site(s) (PROJECT_CONTEXT.md §16).
  bool get canApproveWorkers => switch (this) {
    AppRole.admin => true,
    AppRole.siteManager => true,
    AppRole.foreman => true,
    AppRole.worker => false,
    AppRole.safetyOfficer => false,
  };

  /// Whether this role may manage projects/sites/activities and the
  /// workforce for the organization(s) it manages — [siteManager] and
  /// [admin] (PROJECT_CONTEXT.md §12). R1: for the system-only [admin] this
  /// covers organization STRUCTURE and PEOPLE only (projects, sites, site
  /// workers); activities, emergency information and every other safety
  /// action are refused server-side and hidden in the app.
  bool get canManageOrgContent => switch (this) {
    AppRole.admin => true,
    AppRole.siteManager => true,
    AppRole.foreman => false,
    AppRole.worker => false,
    AppRole.safetyOfficer => false,
  };

  /// Whether this role may READ safety information across every project and
  /// site of its organization (meetings, pre-starts, incidents, hazards,
  /// corrective actions, inspections, learning compliance, ...) — PHASE 2.
  ///
  /// Deliberately separate from [canManageOrgContent] and
  /// [canReviewPendingAccounts]: it says nothing about writing, approving,
  /// assigning or administering. [safetyOfficer] holds it with no other
  /// authority (read-only oversight); [admin] and [siteManager] hold it
  /// alongside their existing management powers. Mirrors
  /// `isOrgWideSafetyReader` in `firestore.rules` and
  /// `functions/src/safety_oversight.ts` for the Safety Officer — the real
  /// authority; this only decides what the UI offers.
  bool get canOverseeSafety => switch (this) {
    // R1: the system-only Admin has no safety oversight.
    AppRole.admin => false,
    AppRole.siteManager => true,
    AppRole.foreman => false,
    AppRole.worker => false,
    AppRole.safetyOfficer => true,
  };

  /// Whether a membership with this role may HOLD corrective-action
  /// remediation work — be assigned an action and submit its evidence.
  ///
  /// An explicit allowlist: exactly [siteManager], [foreman] and [worker].
  /// [safetyOfficer] verifies, never remediates; [admin] is a platform
  /// role, not a site crew member. A legacy or unrecognised stored value
  /// never reaches here ([tryFromId] returns null), so it is refused too.
  /// Mirrors `CORRECTIVE_ACTION_ASSIGNABLE_ROLES` in
  /// `functions/src/corrective_action_callable.ts` — the real authority.
  bool get canHoldCorrectiveActionWork => switch (this) {
    AppRole.admin => false,
    AppRole.siteManager => true,
    AppRole.foreman => true,
    AppRole.worker => true,
    AppRole.safetyOfficer => false,
  };

  /// Parses a stored value, returning null when [id] is unrecognised.
  ///
  /// Never throws: unlike [AccountStatus], a malformed role must fail closed
  /// by granting nothing, not by denying the whole profile.
  static AppRole? tryFromId(String? id) {
    if (id == null) return null;
    for (final role in AppRole.values) {
      if (role.id == id) return role;
    }
    return null;
  }
}
