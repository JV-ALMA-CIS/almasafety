/// PHASE 3c: hazard, incident and corrective-action labels in the user's
/// language.
///
/// The domain enums keep their English `label`s (exports, PDFs, tests and
/// server payloads use them); the screens show these instead. What people
/// wrote — descriptions, notes, titles, names, evidence — is never passed
/// through here: it is shown as recorded.
library;

import 'package:intl/intl.dart';

import '../core/errors/app_exception.dart';
import '../features/authentication/domain/account_status.dart';
import '../features/authentication/domain/worker_type.dart';
import '../features/corrective_actions/domain/corrective_action_evidence.dart';
import '../features/corrective_actions/domain/corrective_action_status.dart';
import '../features/corrective_actions/presentation/report_progress.dart';
import '../features/daily_safety_meetings/domain/daily_safety_meeting.dart';
import '../features/daily_safety_meetings/data/meeting_review_service.dart';
import '../features/daily_safety_meetings/domain/daily_safety_meeting_status.dart';
import '../features/daily_safety_meetings/domain/field_day.dart';
import '../features/daily_safety_meetings/domain/meeting_attendance_status.dart';
import '../features/daily_safety_meetings/domain/meeting_concern_category.dart';
import '../features/daily_safety_meetings/domain/meeting_evidence_type.dart';
import '../features/hazards/domain/hazard_category.dart';
import '../features/hazards/domain/hazard_kind.dart';
import '../features/hazards/domain/hazard_status.dart';
import '../features/incidents/domain/incident_enums.dart';
import '../features/incidents/domain/incident_reporting.dart';
import '../features/inspections/domain/inspection.dart';
import '../features/safety_meetings/domain/safety_meeting.dart';
import '../features/man_hours/domain/man_hours.dart';
import '../features/learning_videos/domain/video_models.dart';
import '../features/notifications/domain/notification_type.dart';
import '../features/organizations/domain/organization_record_status.dart';
import '../features/reports/domain/report_category.dart';
import '../features/pre_start_checks/domain/pre_start_answer.dart';
import '../features/risk_assessments/domain/risk_assessment.dart';
import '../features/safety_alerts/domain/safety_alert_category.dart';
import '../features/safety_alerts/domain/safety_alert_severity.dart';
import '../features/safety_alerts/domain/safety_alert_status.dart';
import '../features/safety_plans/domain/ai_extraction_models.dart';
import '../features/safety_plans/domain/safety_plan_models.dart';
import 'generated/app_localizations.dart';

String localizedHazardKind(AppLocalizations l10n, HazardKind kind) =>
    switch (kind) {
      HazardKind.hazard => l10n.hazardKindHazard,
      HazardKind.nearMiss => l10n.hazardKindNearMiss,
    };

/// The plain-language question a worker answers on the report form.
String localizedHazardPrompt(AppLocalizations l10n, HazardKind kind) =>
    switch (kind) {
      HazardKind.hazard => l10n.hazardPromptHazard,
      HazardKind.nearMiss => l10n.hazardPromptNearMiss,
    };

String localizedHazardCategory(
  AppLocalizations l10n,
  HazardCategory category,
) => switch (category) {
  HazardCategory.workingAtHeight => l10n.hazardCategoryWorkingAtHeight,
  HazardCategory.electrical => l10n.hazardCategoryElectrical,
  HazardCategory.equipment => l10n.hazardCategoryEquipment,
  HazardCategory.ppe => l10n.hazardCategoryPpe,
  HazardCategory.housekeeping => l10n.hazardCategoryHousekeeping,
  HazardCategory.environment => l10n.hazardCategoryEnvironment,
  HazardCategory.chemical => l10n.hazardCategoryChemical,
  HazardCategory.fire => l10n.hazardCategoryFire,
  HazardCategory.other => l10n.hazardCategoryOther,
};

String localizedHazardStatus(AppLocalizations l10n, HazardStatus status) =>
    switch (status) {
      HazardStatus.reported => l10n.hazardStatusReported,
      HazardStatus.acknowledged => l10n.hazardStatusAcknowledged,
      HazardStatus.correctiveActionCreated =>
        l10n.hazardStatusCorrectiveActionCreated,
      HazardStatus.closed => l10n.hazardStatusClosed,
    };

String localizedIncidentType(AppLocalizations l10n, IncidentType type) =>
    switch (type) {
      IncidentType.injury => l10n.incidentTypeInjury,
      IncidentType.propertyDamage => l10n.incidentTypePropertyDamage,
      IncidentType.environmental => l10n.incidentTypeEnvironmental,
      IncidentType.dangerousOccurrence => l10n.incidentTypeDangerousOccurrence,
      IncidentType.other => l10n.incidentTypeOther,
    };

String localizedIncidentTypeHint(AppLocalizations l10n, IncidentType type) =>
    switch (type) {
      IncidentType.injury => l10n.incidentTypeHintInjury,
      IncidentType.propertyDamage => l10n.incidentTypeHintPropertyDamage,
      IncidentType.environmental => l10n.incidentTypeHintEnvironmental,
      IncidentType.dangerousOccurrence =>
        l10n.incidentTypeHintDangerousOccurrence,
      IncidentType.other => l10n.incidentTypeHintOther,
    };

String localizedIncidentSeverity(
  AppLocalizations l10n,
  IncidentSeverity severity,
) => switch (severity) {
  IncidentSeverity.minor => l10n.incidentSeverityMinor,
  IncidentSeverity.moderate => l10n.incidentSeverityModerate,
  IncidentSeverity.serious => l10n.incidentSeveritySerious,
};

String localizedIncidentSeverityGuidance(
  AppLocalizations l10n,
  IncidentSeverity severity,
) => switch (severity) {
  IncidentSeverity.minor => l10n.incidentSeverityGuidanceMinor,
  IncidentSeverity.moderate => l10n.incidentSeverityGuidanceModerate,
  IncidentSeverity.serious => l10n.incidentSeverityGuidanceSerious,
};

String localizedIncidentStatus(AppLocalizations l10n, IncidentStatus status) =>
    switch (status) {
      IncidentStatus.reported => l10n.incidentStatusReported,
      IncidentStatus.underInvestigation =>
        l10n.incidentStatusUnderInvestigation,
      IncidentStatus.closed => l10n.incidentStatusClosed,
    };

String localizedReportingLevel(
  AppLocalizations l10n,
  IncidentReportingLevel level,
) => switch (level) {
  IncidentReportingLevel.immediate => l10n.reportingLevelImmediate,
  IncidentReportingLevel.lostTime => l10n.reportingLevelLostTime,
  IncidentReportingLevel.medical => l10n.reportingLevelMedical,
  IncidentReportingLevel.minorDamage => l10n.reportingLevelMinorDamage,
  IncidentReportingLevel.firstAid => l10n.reportingLevelFirstAid,
};

String localizedReportingLevelDescription(
  AppLocalizations l10n,
  IncidentReportingLevel level,
) => switch (level) {
  IncidentReportingLevel.immediate => l10n.reportingLevelDescImmediate,
  IncidentReportingLevel.lostTime => l10n.reportingLevelDescLostTime,
  IncidentReportingLevel.medical => l10n.reportingLevelDescMedical,
  IncidentReportingLevel.minorDamage => l10n.reportingLevelDescMinorDamage,
  IncidentReportingLevel.firstAid => l10n.reportingLevelDescFirstAid,
};

/// A reporting step's name. The steps the server defines (see
/// `functions/src/incident_reporting.ts`) are known by id; any other step
/// keeps the label stored on the incident.
String localizedReportingStep(AppLocalizations l10n, ReportingStep step) =>
    localizedReportingStepLabel(l10n, step.id, step.label);

String localizedReportingStepLabel(
  AppLocalizations l10n,
  String id,
  String recordedLabel,
) => switch (id) {
  'notifyCor' => l10n.reportingStepNotifyCor,
  'immediatePhone' => l10n.reportingStepImmediatePhone,
  'sealSite' => l10n.reportingStepSealSite,
  'notify24h' => l10n.reportingStepNotify24h,
  'email24h' => l10n.reportingStepEmail24h,
  'form3394' => l10n.reportingStepForm3394,
  _ => recordedLabel,
};

String localizedCorrectiveActionStatus(
  AppLocalizations l10n,
  CorrectiveActionStatus status,
) => switch (status) {
  CorrectiveActionStatus.open => l10n.caStatusOpen,
  CorrectiveActionStatus.inProgress => l10n.caStatusInProgress,
  CorrectiveActionStatus.submittedForReview => l10n.caStatusSubmittedForReview,
  CorrectiveActionStatus.completed => l10n.caStatusCompleted,
  CorrectiveActionStatus.overdue => l10n.caStatusOverdue,
};

String localizedEvidenceKind(
  AppLocalizations l10n,
  CorrectiveActionEvidenceKind kind,
) => switch (kind) {
  CorrectiveActionEvidenceKind.photo => l10n.caEvidencePhoto,
  CorrectiveActionEvidenceKind.confirmation => l10n.caEvidenceConfirmation,
};

String localizedEvidenceKindHint(
  AppLocalizations l10n,
  CorrectiveActionEvidenceKind kind,
) => switch (kind) {
  CorrectiveActionEvidenceKind.photo => l10n.caEvidencePhotoHint,
  CorrectiveActionEvidenceKind.confirmation => l10n.caEvidenceConfirmationHint,
};

String localizedReportProgress(AppLocalizations l10n, ReportProgress p) =>
    switch (p.stage) {
      ReportStage.closed => l10n.progressClosed,
      ReportStage.awaitingReview => l10n.progressAwaitingReview,
      ReportStage.waitingForInvestigation => l10n.progressWaitingInvestigation,
      ReportStage.underInvestigation => l10n.progressUnderInvestigation,
      ReportStage.readyToClose => l10n.progressReadyToClose,
      ReportStage.actionsInProgress => l10n.progressActionsInProgress(
        p.done,
        p.total,
      ),
      ReportStage.beingFixed => l10n.progressBeingFixed,
      ReportStage.reported => l10n.progressReported,
      ReportStage.acknowledged => l10n.progressAcknowledged,
    };

/// "5 min ago", "in 3 h" — [relativeTime] in the user's language.
String localizedRelativeTime(
  AppLocalizations l10n,
  DateTime time,
  DateTime now,
) {
  final diff = time.difference(now);
  final d = diff.abs();
  final String amount;
  if (d.inMinutes < 60) {
    amount = l10n.timeMinutes(d.inMinutes);
  } else if (d.inHours < 48) {
    amount = l10n.timeHours(d.inHours);
  } else {
    amount = l10n.timeDays(d.inDays);
  }
  return diff.isNegative ? l10n.timeAgo(amount) : l10n.timeIn(amount);
}

/// An error to show the user. In English the service's own message is
/// kept word for word (it is often more specific); in another language the
/// common failures get a translated message, and anything else keeps the
/// service's English message rather than guessing.
String localizedError(AppLocalizations l10n, AppException error) {
  // A crew member's turn on the Foreman's device is over.
  if (error.message == 'Enter your PIN again.') return l10n.crewPinAgain;
  if (l10n.localeName.startsWith('en')) return error.message;
  return switch (error) {
    StillWorkingException() => l10n.errorStillWorking,
    PermissionDeniedException() => l10n.errorPermissionDenied,
    NetworkException() => l10n.errorNetwork,
    AuthException() => l10n.errorSignIn,
    ServerUpdateRequiredException() => l10n.errorUpdateRequired,
    _ => error.message,
  };
}

/// PHASE 3c: inspections. The kind, answer and status are stored by id;
/// only their display label changes with the language.
String localizedInspectionKind(AppLocalizations l10n, InspectionKind kind) =>
    switch (kind) {
      InspectionKind.daily => l10n.inspectionKindDaily,
      InspectionKind.weekly => l10n.inspectionKindWeekly,
      InspectionKind.environmental => l10n.inspectionKindEnvironmental,
      InspectionKind.welfare => l10n.inspectionKindWelfare,
      InspectionKind.planControls => l10n.inspectionKindPlanControls,
      InspectionKind.freeform => l10n.inspectionKindFreeform,
      InspectionKind.other => l10n.inspectionKindOther,
    };

/// How a daily meeting's recorder is displayed: their role, except a
/// subcontractor-type recorder, shown by the D-4 designation
/// ("Subcontractor Safety Officer") because the subcontractor's Safety
/// Officer works through the shared Foreman account. Empty when the
/// designation is absent/unknown (meetings recorded before it existed).
String localizedRecorderDesignation(
  AppLocalizations l10n,
  String? designation,
) => switch (designation) {
  'safetyOfficer' => l10n.roleSafetyOfficer,
  'ssho' => l10n.officerSsho,
  'siteEngineer' => l10n.officerSiteEngineer,
  'subcontractorSafetyOfficer' => l10n.mtgSubcontractorSafetyOfficer,
  'foreman' => l10n.roleForeman,
  'siteManager' => l10n.roleSiteManager,
  'worker' => l10n.roleWorker,
  'admin' => l10n.roleAdmin,
  _ => '',
};

/// The recorder's designation and, for a shared Foreman account, the name
/// of the Safety Officer who shares it. Empty when there is neither.
String localizedMeetingRecorder(
  AppLocalizations l10n,
  DailySafetyMeeting meeting,
) => [
  localizedRecorderDesignation(l10n, meeting.recorderDesignation),
  if (meeting.safetyOfficerName case final name?)
    l10n.ownSafetyOfficerLine(name),
].where((part) => part.isNotEmpty).join(' · ');

String localizedInspectionResult(
  AppLocalizations l10n,
  InspectionResult result,
) => switch (result) {
  InspectionResult.ok => l10n.inspectionResultOk,
  InspectionResult.notOk => l10n.inspectionResultNotOk,
  InspectionResult.na => l10n.inspectionResultNa,
};

String localizedInspectionStatus(
  AppLocalizations l10n,
  InspectionStatus status,
) => switch (status) {
  InspectionStatus.inProgress => l10n.inspectionStatusInProgress,
  InspectionStatus.submitted => l10n.inspectionStatusSubmitted,
  InspectionStatus.signedOff => l10n.inspectionStatusSignedOff,
};

String localizedMeetingKind(AppLocalizations l10n, SafetyMeetingKind kind) =>
    switch (kind) {
      SafetyMeetingKind.weeklyEmployee => l10n.meetingKindWeekly,
      SafetyMeetingKind.monthlySupervisory => l10n.meetingKindMonthly,
    };

String localizedMeetingSchedule(
  AppLocalizations l10n,
  SafetyMeetingKind kind,
) => switch (kind) {
  SafetyMeetingKind.weeklyEmployee => l10n.meetingScheduleWeekly,
  SafetyMeetingKind.monthlySupervisory => l10n.meetingScheduleMonthly,
};

String localizedMeetingAudience(
  AppLocalizations l10n,
  SafetyMeetingKind kind,
) => switch (kind) {
  SafetyMeetingKind.weeklyEmployee => l10n.meetingAudienceWeekly,
  SafetyMeetingKind.monthlySupervisory => l10n.meetingAudienceMonthly,
};

String localizedDailyMeetingStatus(
  AppLocalizations l10n,
  DailySafetyMeetingStatus status,
) => switch (status) {
  DailySafetyMeetingStatus.inProgress => l10n.dailyMeetingStatusInProgress,
  DailySafetyMeetingStatus.completed => l10n.dailyMeetingStatusCompleted,
};

String localizedAttendanceStatus(
  AppLocalizations l10n,
  MeetingAttendanceStatus status,
) => switch (status) {
  MeetingAttendanceStatus.present => l10n.attendancePresent,
  MeetingAttendanceStatus.late => l10n.attendanceLate,
  MeetingAttendanceStatus.absent => l10n.attendanceAbsent,
};

String localizedConcernCategory(
  AppLocalizations l10n,
  MeetingConcernCategory category,
) => switch (category) {
  MeetingConcernCategory.safety => l10n.concernCategorySafety,
  MeetingConcernCategory.equipment => l10n.concernCategoryEquipment,
  MeetingConcernCategory.environment => l10n.concernCategoryEnvironment,
  MeetingConcernCategory.worker => l10n.concernCategoryWorker,
  MeetingConcernCategory.other => l10n.concernCategoryOther,
};

String localizedEvidenceType(AppLocalizations l10n, MeetingEvidenceType type) =>
    switch (type) {
      MeetingEvidenceType.handwrittenNotes => l10n.evidenceTypeHandwrittenNotes,
      MeetingEvidenceType.signInSheet => l10n.evidenceTypeSignInSheet,
      MeetingEvidenceType.briefingPhoto => l10n.evidenceTypeBriefingPhoto,
      MeetingEvidenceType.document => l10n.evidenceTypeDocument,
      MeetingEvidenceType.other => l10n.evidenceTypeOther,
    };

/// [briefingLabel] in the reader's language.
String localizedBriefingLabel(AppLocalizations l10n, String status) =>
    switch (status) {
      'satisfied' => l10n.briefingSatisfied,
      'required' => l10n.briefingRequired,
      _ => l10n.briefingNone,
    };

/// [OversightRow.stateLabel] in the reader's language.
String localizedOversightState(AppLocalizations l10n, OversightRow row) =>
    switch (row.state) {
      'missing' => l10n.ovStateMissing,
      'overdue' => l10n.ovStateOverdue,
      'returned' => l10n.ovStateReturned,
      'notStarted' => l10n.ovStateNotStarted,
      'inProgress' => l10n.ovStateInProgress,
      'submitted' =>
        row.submissionCount > 1
            ? l10n.ovStateResubmitted(row.submissionCount)
            : l10n.ovStateSubmitted,
      'published' => l10n.ovStatePublished,
      'accepted' => l10n.ovStateAccepted,
      _ => row.state,
    };

String localizedPlanVersionStatus(
  AppLocalizations l10n,
  PlanVersionStatus status,
) => switch (status) {
  PlanVersionStatus.draft => l10n.planStatusDraft,
  PlanVersionStatus.inReview => l10n.planStatusInReview,
  PlanVersionStatus.reviewed => l10n.planStatusReviewed,
  PlanVersionStatus.published => l10n.planStatusPublished,
  PlanVersionStatus.superseded => l10n.planStatusSuperseded,
  PlanVersionStatus.withdrawn => l10n.planStatusWithdrawn,
};

/// [documentRoleLabel] in the reader's language.
String localizedDocumentRole(AppLocalizations l10n, String role) =>
    switch (role) {
      'safetyPlan' => l10n.docRoleSafetyPlan,
      'aha' => l10n.docRoleAha,
      'gantt' => l10n.docRoleGantt,
      'approvalEvidence' => l10n.docRoleApproval,
      'appendix' => l10n.docRoleAppendix,
      'drawing' => l10n.docRoleDrawing,
      _ => l10n.docRoleOther,
    };

/// [PlanVersion.label] in the reader's language.
String localizedPlanVersionLabel(AppLocalizations l10n, PlanVersion v) =>
    l10n.planVersionLabel(
      v.versionNumber,
      v.isAmendment ? l10n.planAmendment : l10n.planOriginal,
    );

/// [PlanItemType.label] in the reader's language.
String localizedPlanItemType(AppLocalizations l10n, PlanItemType type) =>
    switch (type) {
      PlanItemType.site => l10n.planItemTypeSite,
      PlanItemType.emergencyInfo => l10n.planItemTypeEmergencyInfo,
      PlanItemType.workPackage => l10n.planItemTypeWorkPackage,
      PlanItemType.activity => l10n.planItemTypeActivity,
      PlanItemType.aha => l10n.planItemTypeAha,
      PlanItemType.hazard => l10n.planItemTypeHazard,
      PlanItemType.control => l10n.planItemTypeControl,
    };

/// The form label of a Safety Plan item field, by its stored field name.
/// Unknown names are shown as they are.
String localizedPlanFieldLabel(AppLocalizations l10n, String name) =>
    switch (name) {
      'name' => l10n.pdFieldName,
      'code' => l10n.pdFieldCode,
      'location' => l10n.pdFieldLocation,
      'projectName' => l10n.pdFieldProjectName,
      'projectCode' => l10n.pdFieldProjectCode,
      'client' => l10n.pdFieldClient,
      'scopeOfWork' => l10n.pdFieldScopeOfWork,
      'sequence' => l10n.pdFieldSequence,
      'dependencies' => l10n.pdFieldDependencies,
      'equipment' => l10n.pdFieldEquipment,
      'description' => l10n.pdFieldDescription,
      'trade' => l10n.pdFieldTrade,
      'workTypes' => l10n.pdFieldWorkTypes,
      'title' => l10n.pdFieldTitle,
      'riskRating' => l10n.pdFieldRiskRating,
      'controlType' => l10n.pdFieldControlType,
      'clinicName' => l10n.pdFieldClinicName,
      'clinicAddress' => l10n.pdFieldClinicAddress,
      'clinicPhones' => l10n.pdFieldClinicPhones,
      'ambulancePhone' => l10n.pdFieldAmbulancePhone,
      'otherNumbers' => l10n.pdFieldOtherNumbers,
      'assemblyPoint' => l10n.pdFieldAssemblyPoint,
      'firstAidKitLocation' => l10n.pdFieldFirstAidKitLocation,
      'firstAiders' => l10n.pdFieldFirstAiders,
      'notes' => l10n.pdFieldNotes,
      _ => name,
    };

/// The upload dialog's document type choices, keyed by stored role id.
Map<String, String> localizedUploadDocumentRoles(AppLocalizations l10n) => {
  'safetyPlan': l10n.pdRoleSafetyPlan,
  'appendix': l10n.pdRoleAppendix,
  'aha': l10n.pdRoleAha,
  'gantt': l10n.pdRoleGantt,
  'drawing': l10n.pdRoleDrawing,
  'approvalEvidence': l10n.pdRoleApproval,
  'other': l10n.pdRoleOther,
};

/// A plan item's stored verification status (or `withdrawn`) as a badge.
String localizedPlanItemStatus(AppLocalizations l10n, String status) =>
    switch (status) {
      'verified' => l10n.planItemStatusVerified,
      'unverified' => l10n.planItemStatusUnverified,
      'disputed' => l10n.planItemStatusDisputed,
      'withdrawn' => l10n.planItemStatusWithdrawn,
      _ => status,
    };

/// A plan issue's stored type id (`gap`, `ambiguity`, `conflict`).
String localizedPlanIssueType(AppLocalizations l10n, String type) =>
    switch (type) {
      'gap' => l10n.planIssueTypeGap,
      'ambiguity' => l10n.planIssueTypeAmbiguity,
      'conflict' => l10n.planIssueTypeConflict,
      _ => type,
    };

/// A plan issue's stored resolution id.
String localizedPlanIssueResolution(AppLocalizations l10n, String resolution) =>
    switch (resolution) {
      'clarifiedFromSource' => l10n.planResolutionClarified,
      'correctedFromSource' => l10n.planResolutionCorrected,
      'deferredToAmendment' => l10n.planResolutionDeferred,
      'notApplicable' => l10n.planResolutionNotApplicable,
      'decided' => l10n.planResolutionDecided,
      _ => resolution,
    };

/// What an advisory note is about: a finding's category, or the type of an
/// issue (also what findings read before 2026-12-08 carry).
String localizedNoteKind(AppLocalizations l10n, String? kind) => switch (kind) {
  'extractionUncertainty' || 'ambiguity' => l10n.axUnclear,
  'sourceInconsistency' || 'conflict' => l10n.axDiffer,
  'sourceStatedIncomplete' || 'gap' => l10n.axPending,
  _ => l10n.axNote,
};

/// [AiProposalFlag.label] in the reader's language.
String localizedAiFlag(AppLocalizations l10n, AiProposalFlag flag) =>
    switch (flag.type) {
      'notVerbatim' => l10n.aiFlagNotVerbatim,
      'aiClassification' => l10n.aiFlagClassification,
      'parentUnresolved' => l10n.aiFlagParentUnresolved,
      'ambiguity' => l10n.aiFlagAmbiguity,
      'missing' => l10n.aiFlagMissing,
      'conflict' => l10n.aiFlagConflict,
      _ => flag.type,
    };

/// [AiCitation.label] in the reader's language; the document title and
/// section stay as written.
String localizedAiCitation(AppLocalizations l10n, AiCitation c) =>
    '${l10n.aiCitationLabel(c.documentTitle, '${c.page}')}'
    '${c.section == null ? '' : ' · ${c.section}'}';

/// A stored control type id (`ppe`, `procedure`, ...).
String localizedControlType(AppLocalizations l10n, String type) =>
    switch (type) {
      'ppe' => l10n.controlTypePpe,
      'procedure' => l10n.controlTypeProcedure,
      'training' => l10n.controlTypeTraining,
      'inspection' => l10n.controlTypeInspection,
      'permit' => l10n.controlTypePermit,
      'engineering' => l10n.controlTypeEngineering,
      'other' => l10n.controlTypeOther,
      _ => type,
    };

/// [reviewStatusLabel] in the reader's language.
String localizedReviewStatus(AppLocalizations l10n, String status) =>
    switch (status) {
      'reviewed' => l10n.reviewStatusReviewed,
      'reopened' => l10n.reviewStatusReopened,
      _ => l10n.reviewStatusPending,
    };

/// [findingCategories] in the reader's language, by kind then category id.
Map<String, String> localizedFindingCategories(
  AppLocalizations l10n,
  String kind,
) => switch (kind) {
  'operational' => {
    'planCoverage': l10n.findingPlanCoverage,
    'schedule': l10n.findingSchedule,
    'other': l10n.findingOtherOperational,
  },
  'learningContent' => {
    'videoMissing': l10n.findingVideoMissing,
    'videoOutdated': l10n.findingVideoOutdated,
    'videoUnsuitable': l10n.findingVideoUnsuitable,
    'languageMissing': l10n.findingLanguageMissing,
    'other': l10n.findingOtherContent,
  },
  _ => const {},
};

/// [findingCategoryLabel] in the reader's language.
String localizedFindingCategory(
  AppLocalizations l10n,
  String kind,
  String category,
) => localizedFindingCategories(l10n, kind)[category] ?? category;

/// [SafetyAlertSeverity.label] in the reader's language.
String localizedAlertSeverity(AppLocalizations l10n, SafetyAlertSeverity s) =>
    switch (s) {
      SafetyAlertSeverity.low => l10n.alertSeverityLow,
      SafetyAlertSeverity.medium => l10n.alertSeverityMedium,
      SafetyAlertSeverity.high => l10n.alertSeverityHigh,
      SafetyAlertSeverity.critical => l10n.alertSeverityCritical,
    };

/// The plain-language hint beside each alert severity.
String localizedAlertSeverityHint(
  AppLocalizations l10n,
  SafetyAlertSeverity s,
) => switch (s) {
  SafetyAlertSeverity.low => l10n.alertSeverityHintLow,
  SafetyAlertSeverity.medium => l10n.alertSeverityHintMedium,
  SafetyAlertSeverity.high => l10n.alertSeverityHintHigh,
  SafetyAlertSeverity.critical => l10n.alertSeverityHintCritical,
};

/// [SafetyAlertStatus.label] in the reader's language.
String localizedAlertStatus(AppLocalizations l10n, SafetyAlertStatus s) =>
    switch (s) {
      SafetyAlertStatus.active => l10n.alertStatusActive,
      SafetyAlertStatus.acknowledged => l10n.alertStatusAcknowledged,
      SafetyAlertStatus.resolved => l10n.alertStatusResolved,
    };

/// [SafetyAlertCategory.label] in the reader's language.
String localizedAlertCategory(AppLocalizations l10n, SafetyAlertCategory c) =>
    switch (c) {
      SafetyAlertCategory.safety => l10n.alertCategorySafety,
      SafetyAlertCategory.equipment => l10n.alertCategoryEquipment,
      SafetyAlertCategory.environment => l10n.alertCategoryEnvironment,
      SafetyAlertCategory.weather => l10n.alertCategoryWeather,
      SafetyAlertCategory.site => l10n.alertCategorySite,
      SafetyAlertCategory.other => l10n.alertCategoryOther,
    };

/// [monthLabel] ("September 2026" for `2026-09`) in the reader's language.
/// English is exactly [monthLabel].
String localizedMonthLabel(AppLocalizations l10n, String month) {
  if (l10n.localeName.startsWith('en')) return monthLabel(month);
  final parts = month.split('-');
  final year = parts.isEmpty ? null : int.tryParse(parts[0]);
  final m = parts.length == 2 ? int.tryParse(parts[1]) : null;
  if (year == null || m == null) return month;
  try {
    return DateFormat('MMMM y', l10n.localeName).format(DateTime(year, m));
  } on Object {
    return monthLabel(month);
  }
}

/// [shortDay] ("25 Oct") in the reader's language. English is exactly
/// [shortDay].
String localizedShortDay(AppLocalizations l10n, DateTime date) {
  if (l10n.localeName.startsWith('en')) return shortDay(date);
  try {
    return DateFormat('d MMM', l10n.localeName).format(date);
  } on Object {
    return shortDay(date);
  }
}

/// [RiskAssessmentStatus.label] in the reader's language.
String localizedRiskAssessmentStatus(
  AppLocalizations l10n,
  RiskAssessmentStatus status,
) => switch (status) {
  RiskAssessmentStatus.draft => l10n.riskStatusDraft,
  RiskAssessmentStatus.accepted => l10n.riskStatusAccepted,
  RiskAssessmentStatus.superseded => l10n.riskStatusSuperseded,
};

/// [AccountStatus.label] in the reader's language.
String localizedAccountStatus(AppLocalizations l10n, AccountStatus status) =>
    switch (status) {
      AccountStatus.pending => l10n.accountStatusPending,
      AccountStatus.active => l10n.accountStatusActive,
      AccountStatus.suspended => l10n.accountStatusSuspended,
      AccountStatus.rejected => l10n.accountStatusRejected,
    };

/// [WorkerType.label] in the reader's language.
String localizedWorkerType(AppLocalizations l10n, WorkerType type) =>
    switch (type) {
      WorkerType.jvaEmployee => l10n.workerTypeJvaEmployee,
      WorkerType.contractor => l10n.workerTypeContractor,
      WorkerType.subcontractor => l10n.workerTypeSubcontractor,
      WorkerType.other => l10n.workerTypeOther,
    };

/// A sign-in, registration or account-approval failure in the reader's
/// language. English is the service's own message, word for word. Other
/// languages match the services' fixed messages (AuthService,
/// UserProfileRepository, AccountApprovalService); a message the server
/// wrote itself is shown as given.
String localizedAccountError(AppLocalizations l10n, AppException error) {
  if (l10n.localeName.startsWith('en')) return error.message;
  final message = error.message;
  final known = switch (message) {
    'Enter a valid email address.' => l10n.authInvalidEmail,
    'This account has been disabled. Contact your administrator.' =>
      l10n.authUserDisabled,
    'Incorrect email or password.' => l10n.authWrongCredentials,
    'Too many attempts. Please wait and try again.' => l10n.authTooManyRequests,
    'Sign-in is unavailable right now. Contact your administrator.' =>
      l10n.authOperationNotAllowed,
    'An account already exists for that email address. Sign in instead.' =>
      l10n.authEmailInUse,
    'Choose a stronger password of at least 8 characters.' =>
      l10n.authWeakPassword,
    'Something went wrong. Please try again.' => l10n.authSomethingWrong,
    'Registration did not complete. Please try again.' =>
      l10n.authRegistrationIncomplete,
    'Cannot reach the safety service right now. Please try again.' =>
      l10n.authCannotReachService,
    'Cannot reach the safety database right now. Please try again.' =>
      l10n.authCannotReachDatabase,
    'Something went wrong loading your profile. Please try again.' =>
      l10n.authProfileLoadFailed,
    'That account no longer exists.' => l10n.accountNotFound,
    'That user already belongs to that organization.' =>
      l10n.accountAlreadyMember,
    'That account has already changed. Refresh to see its current status.' =>
      l10n.accountChanged,
    'That request was missing required information. Please try again.' =>
      l10n.accountMissingInfo,
    'Failed to load your profile.' => l10n.sessionProfileLoadFailed,
    'Sign-out failed. Please try again.' => l10n.sessionSignOutFailed,
    'Sign in to choose your language.' => l10n.sessionSignInForLanguage,
    _ => null,
  };
  if (known != null) return known;
  if (error is AuthException) {
    return message.endsWith('is unavailable right now. Please try again later.')
        ? l10n.authServiceUnavailable
        : l10n.authSomethingWrong;
  }
  return localizedError(l10n, error);
}

/// A daily briefing's stored status (`proposed`, `returned`, `published`).
/// English shows the stored value as before; an unknown value is shown as
/// stored.
String localizedBriefingStatus(AppLocalizations l10n, String status) {
  if (l10n.localeName.startsWith('en')) return status;
  return switch (status) {
    'proposed' => l10n.briefingStatusProposed,
    'returned' => l10n.briefingStatusReturned,
    'published' => l10n.briefingStatusPublished,
    _ => status,
  };
}

/// A daily-briefing failure. English is the service's message; the
/// service's own "could not load" wrapper (which carries a raw error) is
/// replaced by a plain sentence in other languages.
String localizedBriefingError(AppLocalizations l10n, AppException error) {
  if (l10n.localeName.startsWith('en')) return error.message;
  if (error is DataException &&
      error.message.startsWith('Could not load daily briefings')) {
    return l10n.brLoadFailed;
  }
  return localizedError(l10n, error);
}

/// PHASE 3c: organizations. A project's or site's status is stored by id;
/// only its display label changes with the language.
String localizedOrganizationRecordStatus(
  AppLocalizations l10n,
  OrganizationRecordStatus status,
) => switch (status) {
  OrganizationRecordStatus.active => l10n.orgRecordActive,
  OrganizationRecordStatus.inactive => l10n.orgRecordInactive,
};

/// PHASE 3c: video library. A video language code ('en', 'sw') as a word
/// inside a sentence; English output equals [videoLanguageNames].
String localizedVideoLanguage(AppLocalizations l10n, String? code) =>
    switch (code) {
      'en' => l10n.videoLangEnglish,
      'sw' => l10n.videoLangKiswahili,
      _ => code ?? '',
    };

/// [videoStatusLabel] in the reader's language. The status stays an id.
String localizedVideoStatus(AppLocalizations l10n, String? status) =>
    switch (status) {
      'draft' => l10n.videoStatusDraft,
      'inReview' => l10n.videoStatusInReview,
      'approved' => l10n.videoStatusApproved,
      'rejected' => l10n.videoStatusRejected,
      'published' => l10n.videoStatusPublished,
      'superseded' => l10n.videoStatusSuperseded,
      'withdrawn' => l10n.videoStatusWithdrawn,
      _ => l10n.videoStatusNone,
    };

/// [PreparationItem.stateLabel] in the reader's language.
String localizedPreparationState(AppLocalizations l10n, PreparationItem i) =>
    switch (i.state) {
      'noVideo' => l10n.prepNoVideo,
      'draft' => l10n.prepDraft,
      'inReview' => l10n.videoStatusInReview,
      'approved' => l10n.videoStatusApproved,
      'rejected' => l10n.prepRejected,
      'reviewRequired' => l10n.prepReviewRequired,
      'withdrawn' => l10n.prepWithdrawn,
      'archived' => l10n.prepArchived,
      'languageGap' => l10n.prepMissing(
        i.missingLanguages
            .map((c) => localizedVideoLanguage(l10n, c))
            .join(', '),
      ),
      _ => i.state,
    };

/// [PreparationItem.whenLabel] in the reader's language.
String localizedPreparationWhen(AppLocalizations l10n, PreparationItem i) =>
    i.daysUntil <= 0
    ? l10n.prepToday
    : i.daysUntil == 1
    ? l10n.prepTomorrow
    : l10n.prepInDays(i.daysUntil, i.firstScheduledDay);

/// [WorkspaceActivity.cannotPrepare] in the reader's language.
String? localizedCannotPrepare(AppLocalizations l10n, WorkspaceActivity a) =>
    a.gapBlocked
    ? l10n.vidGapBlocked
    : !a.verified
    ? l10n.vidNotVerified
    : !a.hasHazards
    ? l10n.vidNoHazards
    : null;

/// The in-person reviewer's capacity, stored by id.
String localizedReviewerCapacity(AppLocalizations l10n, String capacity) =>
    capacity == 'ceoOrProjectManager'
    ? l10n.vidCapacityCeo
    : l10n.vidCapacityQa;

/// PHASE 3c: a Pre-Start answer's label. English is exactly
/// [PreStartAnswer.label]; the stored id is unchanged.
String localizedPreStartAnswer(AppLocalizations l10n, PreStartAnswer a) =>
    switch (a) {
      PreStartAnswer.yes => l10n.preStartYes,
      PreStartAnswer.fixed => l10n.preStartAnswerFixed,
      PreStartAnswer.cannotFix => l10n.preStartAnswerCannotFix,
    };

/// PHASE 3c: an app-written Pre-Start picture caption (see
/// `pre_start_visuals.dart`), drawn in the user's language. The pictures
/// are chosen from the English caption, which is returned unchanged when it
/// is not one of the app's own captions.
String localizedPreStartVisual(AppLocalizations l10n, String label) =>
    switch (label) {
      'Helmet' => l10n.preStartPicHelmet,
      'Hi-vis vest' => l10n.preStartPicHiVis,
      'Safety boots' => l10n.preStartPicBoots,
      'Gloves' => l10n.preStartPicGloves,
      'Eye protection' => l10n.preStartPicEyes,
      'Cords & plugs' => l10n.preStartPicCords,
      'Hand & power tools' => l10n.preStartPicTools,
      'Machinery' => l10n.preStartPicMachinery,
      'Barriers' => l10n.preStartPicBarriers,
      'Hazards' => l10n.preStartPicHazards,
      'Tidy area' => l10n.preStartPicTidy,
      'Exit route' => l10n.preStartPicExit,
      'Assembly point' => l10n.preStartPicAssembly,
      'Extinguisher' => l10n.preStartPicExtinguisher,
      'First aid' => l10n.preStartPicFirstAid,
      'Rested' => l10n.preStartPicRested,
      'Not unwell' => l10n.preStartPicNotUnwell,
      'No alcohol / drugs' => l10n.preStartPicNoAlcohol,
      'Controls in place' => l10n.preStartPicControls,
      'Working at height' => l10n.preStartPicHeight,
      'Electrical' => l10n.preStartPicElectrical,
      'Fire / hot work' => l10n.preStartPicFire,
      'Excavation' => l10n.preStartPicExcavation,
      'Confined space' => l10n.preStartPicConfined,
      'Lifting' => l10n.preStartPicLifting,
      'Hazardous substances' => l10n.preStartPicSubstances,
      'Hearing protection' => l10n.preStartPicHearing,
      'Vehicles & plant' => l10n.preStartPicVehicles,
      'Hand tools' => l10n.preStartPicHandTools,
      'Harness' => l10n.preStartPicHarness,
      'Dust mask' => l10n.preStartPicMask,
      'Work clothes' => l10n.preStartPicClothes,
      'Falling objects' => l10n.preStartPicFallingObjects,
      'Dust & fumes' => l10n.preStartPicFumes,
      'Sharp edges' => l10n.preStartPicSharp,
      'Slips & trips' => l10n.preStartPicSlips,
      'Heavy loads' => l10n.preStartPicHeavy,
      'Sun & heat' => l10n.preStartPicHeat,
      _ => label,
    };

final RegExp _preStartOldCheck = RegExp(
  r"^This Pre-Start Check was for (\S+) and could not be sent that day\. "
  r"Please do today's check\.$",
);

/// PHASE 3c: a known Pre-Start service or offline-queue message in the
/// user's language, or null when [message] is not one of them. English
/// returns [message] itself.
String? localizedPreStartMessage(AppLocalizations l10n, String message) {
  if (l10n.localeName.startsWith('en')) return message;
  final old = _preStartOldCheck.firstMatch(message);
  if (old != null) return l10n.preStartErrorOldCheck(old.group(1)!);
  // UPGRADE PHASE 3b: a GO refused because induction is not complete.
  if (message.contains("You can't record a GO until then")) {
    return l10n.preStartErrorInduction;
  }
  return switch (message) {
    "You have already completed today's Pre-Start Check." =>
      l10n.preStartErrorAlreadyDone,
    'Please say what you fixed, or what is wrong, for every "No" answer.' =>
      l10n.preStartErrorNoteNeeded,
    "Today's questions have changed. Please reopen the check and try "
        'again.' =>
      l10n.preStartErrorQuestionsChanged,
    'The Daily Pre-Start Check is completed by workers.' =>
      l10n.preStartErrorWorkersOnly,
    "You have no scheduled work today, so there is no Pre-Start Check to "
        "do. Your Site Manager's weekly schedule sets your work." =>
      l10n.preStartErrorNoWork,
    "No signal. Open the app once with signal each morning so the "
        "Pre-Start questions are on your phone, then you can do today's "
        'check without signal.' =>
      l10n.preStartErrorNoSignalLoad,
    'No signal, and this could not be saved on this phone. Please try '
        'again once you have signal.' =>
      l10n.preStartErrorNotSavedOnPhone,
    'Please sign in again, then try once more.' => l10n.errorSignIn,
    'You do not have permission to do that.' => l10n.errorPermissionDenied,
    _ => null,
  };
}

/// PHASE 3c: a Pre-Start error in the user's language. English is exactly
/// [AppException.message]; in another language the known messages and
/// error kinds are translated, and anything else becomes a general "could
/// not be sent" message rather than untranslated service text.
String localizedPreStartError(AppLocalizations l10n, AppException error) {
  if (l10n.localeName.startsWith('en')) return error.message;
  final known = localizedPreStartMessage(l10n, error.message);
  if (known != null) return known;
  return switch (error) {
    PermissionDeniedException() => l10n.errorPermissionDenied,
    NetworkException() => l10n.errorNetwork,
    AuthException() => l10n.errorSignIn,
    ServerUpdateRequiredException() => l10n.errorUpdateRequired,
    _ => l10n.preStartErrorGeneric,
  };
}

/// PHASE 3c: an outbox entry's stored label in the user's language. The
/// label stays stored in English (it is a record); a label the app does
/// not know, or the free text after a known prefix (a briefing topic or a
/// meeting point title), is shown as stored.
String localizedOutboxLabel(AppLocalizations l10n, String label) {
  if (l10n.localeName.startsWith('en')) return label;
  const briefing = 'Supplementary briefing - ';
  const point = 'Meeting point - ';
  if (label.startsWith(briefing)) {
    return l10n.outboxLabelSupplementaryBriefing(
      label.substring(briefing.length),
    );
  }
  if (label.startsWith(point)) {
    return l10n.outboxLabelMeetingPoint(label.substring(point.length));
  }
  return switch (label) {
    "Start today's meeting" => l10n.outboxLabelStartMeeting,
    'Meeting attendance' => l10n.outboxLabelMeetingAttendance,
    'Meeting concern' => l10n.outboxLabelMeetingConcern,
    'Remove meeting point' => l10n.outboxLabelRemoveMeetingPoint,
    'Meeting summary' => l10n.fdSummaryTitle,
    'Incident report' => l10n.outboxLabelIncident,
    'Hazard report' => l10n.outboxLabelHazard,
    'Stop Work' => l10n.outboxLabelStopWork,
    'Near-miss report' => l10n.outboxLabelNearMiss,
    'Inspection answer' => l10n.outboxLabelInspectionAnswer,
    'Inspection submitted' => l10n.outboxLabelInspectionSubmitted,
    'Man-hours' => l10n.mhManHours,
    'Notification opened' => l10n.outboxLabelNotificationOpened,
    'Daily Pre-Start Check' => l10n.preStartTitle,
    'Video watched (declared)' => l10n.outboxLabelVideoWatched,
    'Video playback' => l10n.outboxLabelVideoPlayback,
    'Briefing acknowledgement' => l10n.outboxLabelBriefingAck,
    'Video acknowledgement' => l10n.outboxLabelVideoAck,
    _ => label,
  };
}

/// PHASE 3c: why an outbox entry could not be sent, in the user's
/// language. English is the stored reason word for word. In another
/// language the known reasons are translated and any other server reason
/// becomes "The safety service refused this entry." rather than
/// untranslated service text. The stored reason is never changed.
String localizedOutboxError(AppLocalizations l10n, String error) {
  if (l10n.localeName.startsWith('en')) return error;
  if (error ==
      'No signal, and not enough space on this phone to keep the '
          'photo. Try again without the photo, or once you have signal.') {
    return l10n.outboxNoSpacePhoto;
  }
  return localizedPreStartMessage(l10n, error) ?? l10n.outboxRefused;
}

/// PHASE 3c: a notification's type in the user's language. English is
/// exactly [AppNotificationType.label]; the stored id is unchanged.
String localizedNotificationType(
  AppLocalizations l10n,
  AppNotificationType type,
) => switch (type) {
  AppNotificationType.safetyAlert => l10n.notifTypeSafetyAlert,
  AppNotificationType.correctiveAction => l10n.notifTypeCorrectiveAction,
  AppNotificationType.safetyMeeting => l10n.notifTypeSafetyMeeting,
  AppNotificationType.safetyLearning => l10n.notifTypeSafetyBriefing,
  AppNotificationType.hazard => l10n.notifTypeHazard,
  AppNotificationType.incident => l10n.notifTypeIncident,
  AppNotificationType.inspection => l10n.notifTypeInspection,
  AppNotificationType.riskAssessment => l10n.notifTypeRiskAssessment,
  AppNotificationType.system => l10n.notifTypeSystem,
  AppNotificationType.stopWork => l10n.notifTypeStopWork,
};

/// PHASE 3c: why marking notifications read failed. English is the
/// service's message word for word; another language gets the common
/// failures translated and otherwise a general message, never the
/// untranslated service text.
String localizedNotificationError(AppLocalizations l10n, AppException error) {
  if (l10n.localeName.startsWith('en')) return error.message;
  return switch (error) {
    PermissionDeniedException() => l10n.errorPermissionDenied,
    NetworkException() => l10n.errorNetwork,
    AuthException() => l10n.errorSignIn,
    ServerUpdateRequiredException() => l10n.errorUpdateRequired,
    _ => l10n.notifUpdateFailed,
  };
}

/// PHASE 3c: a report category in the user's language. English is exactly
/// [ReportCategory.label].
String localizedReportCategory(AppLocalizations l10n, ReportCategory c) =>
    switch (c) {
      ReportCategory.dailySafetyMeetings => l10n.navDailySafetyMeetings,
      ReportCategory.safetyAlerts => l10n.navSafetyAlerts,
      ReportCategory.correctiveActions => l10n.navCorrectiveActions,
    };

/// PHASE 3c: why a report or the Analytics dashboard could not load.
/// English is the message word for word; another language gets the common
/// failures through [localizedError] and otherwise "Could not load this.
/// Please try again.", never untranslated service text.
String localizedReportError(AppLocalizations l10n, AppException error) {
  if (l10n.localeName.startsWith('en')) return error.message;
  return switch (error) {
    PermissionDeniedException() ||
    NetworkException() ||
    AuthException() ||
    ServerUpdateRequiredException() => localizedError(l10n, error),
    _ => l10n.loadErrorGeneric,
  };
}
