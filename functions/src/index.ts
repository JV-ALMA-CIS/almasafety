/**
 * JVA Safety Cloud Functions.
 *
 * Current scope: the authentication/user identity/account-review foundation,
 * plus the Organization -> Project -> Site record foundation.
 *
 * The privileged operations in this stage — approving a registered account,
 * assigning its organization/role/worker type, rejecting it — live in
 * `account_approval.ts` as plain functions, invoked two ways:
 *
 *  - `scripts/approve_account.ts`, run by an operator under service-account
 *    credentials. Its `bootstrap-admin` command is the ONLY path anywhere
 *    that can create the platform-level System Administrator
 *    (PROJECT_CONTEXT.md §18) — there is no in-app path to it, and no
 *    "first registered user becomes admin" shortcut. Once that account
 *    exists, it can review pending accounts in-app like any other reviewer
 *    role, including bootstrapping the first Organization Administrator or
 *    Site Superintendent for a new organization.
 *  - the callables in `approval_callable.ts`, which let an in-app reviewer
 *    act on the pending queue. Their caller check reads the caller's own
 *    `role` field and verifies it is one of the reviewer-authorized roles.
 *
 * `organization_callable.ts` holds the second privileged surface: creating
 * and editing organizations, projects and sites, gated on `admin` (any
 * organization) or `siteManager` (the organization(s) they manage). Same
 * pattern — `firestore.rules` denies every client write to those three
 * collections, and these callables are the only path through.
 *
 * The Admin SDK app is initialized here so both the callables and the
 * operator scripts resolve getAuth()/getFirestore() against one app.
 */

import {setGlobalOptions} from "firebase-functions";
import {initializeApp} from "firebase-admin/app";

// For cost control, cap the number of concurrently running containers.
setGlobalOptions({maxInstances: 10});

initializeApp();

export {
  approveAccount,
  addMembership,
  denyAccount,
  reinstateAccount,
  isAccountStatus,
  isAppRole,
  isWorkerType,
  ACCOUNT_STATUSES,
  APP_ROLES,
  WORKER_TYPES,
} from "./account_approval";

export {
  listPendingApprovals,
  approvePendingAccount,
  rejectPendingAccount,
  listOrganizationUsers,
  suspendActiveAccount,
  reinstateSuspendedAccount,
  suspendMembership,
  reinstateMembership,
  addOrganizationMembership,
  addAllActiveUsersToOrganization,
  changeMembershipRole,
  setOfficerTitle,
} from "./approval_callable";

export {
  createOrganization,
  updateOrganization,
  createProject,
  updateProject,
  createSite,
  updateSite,
  isRecordStatus,
  RECORD_STATUSES,
} from "./organization_callable";

export {
  assignWorkerToSite,
  removeWorkerFromSite,
} from "./site_assignment_callable";

// Retired 2026-12-02 (product direction: activities come from the adopted
// Safety Plan): the manual-activity model (createActivity, updateActivity,
// getSiteActivities, activity assignments) and the standalone Safety
// Learning module (learning items, requirements, knowledge checks, uploads,
// deletions, worker learning records, "Needed today"). Their historical
// records stay in Firestore, read-only.

export {
  createSafetyMeetingPoint,
  updateSafetyMeetingPoint,
  activateSafetyMeetingPoint,
  deactivateSafetyMeetingPoint,
} from "./safety_meeting_point_callable";

export {
  updateDailySafetyMeeting,
  completeDailySafetyMeeting,
  recordMeetingAttendance,
  setMeetingSummary,
  addMeetingConcern,
  updateMeetingConcern,
  removeMeetingConcern,
  setMeetingPointNote,
  removeMeetingPointNote,
  saveMeetingForemanPoint,
  removeMeetingForemanPoint,
  addMeetingEvidence,
  removeMeetingEvidence,
} from "./daily_safety_meeting_callable";

export {
  getMyPreStartCheck,
  submitPreStartCheck,
  getSiteCrewPreStartChecks,
} from "./pre_start_check_callable";

export {
  createCorrectiveAction,
  updateCorrectiveActionStatus,
  submitCorrectiveActionForReview,
} from "./corrective_action_callable";

export {
  createHazard,
  acknowledgeHazard,
  linkHazardCorrectiveAction,
  closeHazard,
} from "./hazard_callable";

export {
  createIncident,
  startIncidentInvestigation,
  linkIncidentCorrectiveAction,
  closeIncident,
} from "./incident_callable";

export {
  setIncidentReportingLevel,
  recordIncidentReportingStep,
} from "./incident_reporting";

export {
  installDefaultInspectionTemplates,
  listStandardInspectionTemplates,
  saveInspectionTemplate,
  startInspection,
  startPlanInspection,
  createFreeformInspection,
  addInspectionAttachments,
  recordInspectionItem,
  submitInspection,
  signOffInspection,
} from "./inspection_callable";

export {recordSafetyMeeting} from "./safety_meeting_callable";

export {updateSiteEmergencyInfo} from "./site_emergency_callable";

export {
  saveManHours,
  markManHoursReported,
  getManHoursSuggestion,
} from "./man_hours_callable";

export {registerPushToken, unregisterPushToken} from "./push_callable";

export {
  onCorrectiveActionWritten,
  onCorrectiveActionUpdated,
  onHazardReported,
  onIncidentReported,
  onInspectionUpdated,
  onRiskAssessmentCreated,
  onSafetyAlertCreated,
  onSafetyPlanVersionTransition,
  sendDailyReminders,
} from "./notification_triggers";

export {
  onBriefingRequirementCreated,
  onVideoVersionPublished,
  sendBriefingReminders,
} from "./briefing_notifications";

export {
  getDailyBriefings,
  reviewDailyBriefing,
  acknowledgeDailyBriefing,
  prepareDailyBriefingsSunday,
  prepareDailyBriefingsAfterWeekIssued,
  deliverDailyBriefingNotifications,
  reconcileDailyBriefingsAfterScheduleChange,
} from "./daily_briefing_callable";

export {
  saveRiskAssessment,
  acceptRiskAssessment,
  reviseRiskAssessment,
  discardRiskAssessmentDraft,
} from "./risk_assessment_callable";

export {
  createSafetyAlert,
  acknowledgeSafetyAlert,
  resolveSafetyAlert,
} from "./safety_alert_callable";

export {
  markNotificationRead,
  markAllNotificationsRead,
} from "./notification_callable";

export {getLearningCompliance} from "./learning_compliance_callable";

export {
  publishDailySafetyMeeting,
  returnMeetingForCorrection,
  acceptMeetingReview,
  getMeetingOversight,
} from "./meeting_review_callable";

export {
  setVideoVersionDetails,
  archiveVideo,
  restoreVideo,
  getVideoPreparationQueue,
} from "./video_governance_callable";

export {
  getMyFieldDay,
  startScheduledMeeting,
  setScheduledMeetingAhaCoverage,
  recordSupplementaryBriefing,
} from "./field_operations_callable";

export {
  getSafetyPlanAiExtraction,
  runSafetyPlanAiExtraction,
  adoptSafetyPlanAiProposal,
  adoptAllSafetyPlanAiProposals,
  decideSafetyPlanAdvisoryNote,
  rejectSafetyPlanAiProposal,
  deferSafetyPlanAiProposal,
} from "./ai_extraction_callable";

export {
  runProjectGanttExtraction,
  getProjectGanttExtraction,
} from "./gantt_extraction_callable";

export {
  recordNotificationInteraction,
  retryNotificationPushes,
} from "./notification_pipeline";

export {
  recordStopWork,
  recordStopWorkEmergency,
  recordStopWorkHeadcount,
  linkStopWorkBlockingAction,
  unlinkStopWorkBlockingAction,
  authorizeStopWorkResumption,
} from "./stop_work_callable";

export {
  createSafetyPlan,
  startSafetyPlanVersion,
  withdrawSafetyPlanVersion,
  addSafetyPlanItem,
  correctSafetyPlanItem,
  withdrawSafetyPlanItem,
  verifySafetyPlanItem,
  verifyAllSafetyPlanItems,
  raiseSafetyPlanIssue,
  resolveSafetyPlanIssue,
  completeSafetyPlanReview,
  reopenSafetyPlanVersion,
  determineSafetyPlanAmendmentImpact,
  publishSafetyPlanVersion,
  getPlanProjectIdentity,
  submitSafetyPlanForReview,
  startSafetyPlanReview,
  returnSafetyPlanToAdmin,
  getSafetyPlanVersionSummary,
  getSafetyPlanReviewQueue,
  getSafetyPlanPublicationQueue,
} from "./safety_plan_callable";

export {
  startSiteGanttRevisionUpload,
  startSafetyPlanDocumentUpload,
  uploadSafetyPlanDocumentChunk,
  completeSafetyPlanDocumentUpload,
  readSafetyPlanDocumentChunk,
} from "./safety_plan_document_callable";

export {
  getSiteScheduleCatalogue,
  getOrganizationPublishedPlanCatalogues,
  createScheduleWeek,
  populateScheduleFromGantt,
  issueScheduleWeek,
  scheduleActivity,
  updateScheduledActivity,
  confirmScheduleCrew,
  cancelScheduledActivity,
  resequenceSchedule,
  getScheduledActivityStatus,
  retryScheduleRebase,
  listMakeSafeRecords,
  reviewMakeSafeEntry,
  getScheduleWeekView,
} from "./schedule_callable";

// UPGRADE PHASE 1 — primary crews for the Weekly Planner.
export {getSiteCrews, setPrimaryForeman, setForemanCrew} from
  "./crew_callable";

// 2026-12-16 — planning several activities, dates and Foremen in one step.
export {scheduleWork, checkManualActivity, getScheduleOverview} from
  "./schedule_planning_callable";

// UPGRADE PHASE 2 — the alert engine: acknowledgement (seen only), the
// acknowledgement view, escalation (policy pending) and category C
// activity reminders.
export {
  acknowledgeAlert,
  getAlertAcknowledgements,
  escalateAlerts,
  onWeekPublishedSendActivityReminders,
  onPublishedEntryAssignmentChanged,
  sendSafetyAlert,
  sendDailyActivityReminders,
  watchForStorms,
} from "./alert_engine";

// UPGRADE PHASE 3a: project induction (induction_callable.ts).
export {
  saveInductionDraft,
  editInductionKiswahili,
  recordInductionLanguageCheck,
  adoptInductionVersion,
  returnInductionVersion,
  verifyInductionVersion,
  publishInductionVersion,
  getInductionProgramme,
  getInductionRegister,
  signOffAwaitingWorkers,
  startInductionSession,
  closeInductionSession,
  getForemanAssistedInductionSessions,
  acknowledgeInduction,
  recordAssistedInductionAcknowledgement,
  attachInductionEvidence,
  getMyInduction,
  expireInductionRefreshersDaily,
} from "./induction_callable";
// Correction C1: a break in project membership ends induction clearance.
export {onMembershipChangedForInduction} from "./induction_membership";

// R4 — safety learning video lifecycle and learning workflows.
export {
  getVideoWorkspace,
  getVideoDetail,
  createVideo,
  createLibraryVideo,
  getVideoLibrary,
  getPublishedVideos,
  linkVideoToActivities,
  createVideoVersion,
  startVideoUpload,
  attachVideoLink,
  uploadVideoChunk,
  completeVideoUpload,
  submitVideoForReview,
  recordVideoDecision,
  publishVideoVersion,
  approveVideoSharedWorkTypes,
  withdrawVideoVersion,
  readVideoChunk,
  recordVideoPlayback,
  acknowledgeLearning,
  recordAssistedLearning,
  recordAlternativeBriefing,
  acknowledgeAlternativeBriefing,
  recordAssistedBriefingAcknowledgement,
  getMyBriefings,
  getCrewBriefings,
  raiseLearningConcern,
  listLearningConcerns,
  respondToLearningConcern,
} from "./video_callable";

// P1 — weekly safety coordination (Safety Officer review of scheduled work).
export {
  getSafetyReviewQueue,
  getEntrySafetyReview,
  recordEntrySafetyReview,
  raiseSafetyFinding,
  respondToSafetyFinding,
  listLearningContentIssues,
  respondToLearningContentIssue,
  closeSafetyFinding,
} from "./safety_review_callable";

// From the reporter to the Site Manager.
export {
  setOwnSafetyOfficerName,
  recordIncidentActionsTaken,
  saveIncidentReview,
  addIncidentAttachment,
  removeIncidentAttachment,
} from "./incident_report_callable";

// Workers without a phone, on their Foreman's device, each with their PIN.
export {getCrewToday, startCrewSession, endCrewSession} from
  "./crew_session";

// Sign in with a 4-digit PIN on a trusted device.
export {
  setLoginPin,
  trustPinDevice,
  signInWithPin,
} from "./login_pin_callable";
