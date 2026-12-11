import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jva_safety/core/errors/app_exception.dart';
import 'package:jva_safety/core/services/auth_service.dart';
import 'package:jva_safety/features/authentication/data/account_approval_service.dart';
import 'package:jva_safety/features/authentication/domain/account_status.dart';
import 'package:jva_safety/features/authentication/domain/worker_type.dart';
import 'package:jva_safety/core/widgets/async_error_view.dart';
import 'package:jva_safety/features/corrective_actions/domain/corrective_action_evidence.dart';
import 'package:jva_safety/features/corrective_actions/domain/corrective_action_status.dart';
import 'package:jva_safety/features/corrective_actions/presentation/report_progress.dart';
import 'package:jva_safety/features/daily_safety_meetings/data/meeting_review_service.dart';
import 'package:jva_safety/features/daily_safety_meetings/domain/daily_safety_meeting_status.dart';
import 'package:jva_safety/features/daily_safety_meetings/domain/field_day.dart';
import 'package:jva_safety/features/daily_safety_meetings/domain/meeting_attendance_status.dart';
import 'package:jva_safety/features/daily_safety_meetings/domain/meeting_concern_category.dart';
import 'package:jva_safety/features/daily_safety_meetings/domain/meeting_evidence_type.dart';
import 'package:jva_safety/features/daily_safety_meetings/presentation/meeting_concern_count.dart';
import 'package:jva_safety/features/safety_meetings/domain/safety_meeting.dart';
import 'package:jva_safety/features/safety_meetings/presentation/safety_meeting_style.dart';
import 'package:jva_safety/features/hazards/domain/hazard_category.dart';
import 'package:jva_safety/features/hazards/domain/hazard_kind.dart';
import 'package:jva_safety/features/hazards/domain/hazard_status.dart';
import 'package:jva_safety/features/incidents/domain/incident_enums.dart';
import 'package:jva_safety/features/incidents/domain/incident_reporting.dart';
import 'package:jva_safety/features/safety_plans/domain/ai_extraction_models.dart';
import 'package:jva_safety/features/safety_plans/domain/safety_plan_models.dart';
import 'package:jva_safety/features/work_schedule/domain/safety_review_models.dart';
import 'package:jva_safety/features/organizations/domain/organization_record_status.dart';
import 'package:jva_safety/features/pre_start_checks/domain/pre_start_answer.dart';
import 'package:jva_safety/features/learning_videos/domain/video_models.dart';
import 'package:jva_safety/features/man_hours/domain/man_hours.dart';
import 'package:jva_safety/features/risk_assessments/domain/risk_assessment.dart';
import 'package:jva_safety/features/safety_alerts/domain/safety_alert_category.dart';
import 'package:jva_safety/features/safety_alerts/domain/safety_alert_severity.dart';
import 'package:jva_safety/features/safety_alerts/domain/safety_alert_status.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:jva_safety/l10n/l10n.dart';
import 'package:jva_safety/l10n/safety_labels.dart';

/// PHASE 3c — hazard, incident and corrective-action labels.
void main() {
  final en = lookupAppLocalizations(const Locale('en'));
  final sw = lookupAppLocalizations(const Locale('sw'));

  /// Every value of an enum has a label in both languages, and the
  /// Kiswahili set has no blanks and no duplicates (two options reading
  /// the same would be indistinguishable on a choice list).
  void covers<T>(
    String name,
    List<T> values,
    String Function(AppLocalizations, T) label,
  ) {
    test('$name: every value has a distinct English and Kiswahili label', () {
      for (final l10n in [en, sw]) {
        final labels = [for (final v in values) label(l10n, v)];
        expect(labels.where((l) => l.trim().isEmpty), isEmpty);
        expect(labels.toSet(), hasLength(values.length), reason: '$labels');
      }
    });
  }

  covers('hazard kind', HazardKind.values, localizedHazardKind);
  covers('hazard prompt', HazardKind.values, localizedHazardPrompt);
  covers('hazard category', HazardCategory.values, localizedHazardCategory);
  covers('hazard status', HazardStatus.values, localizedHazardStatus);
  covers('incident type', IncidentType.values, localizedIncidentType);
  covers('incident type hint', IncidentType.values, localizedIncidentTypeHint);
  covers(
    'incident severity',
    IncidentSeverity.values,
    localizedIncidentSeverity,
  );
  covers(
    'severity guidance',
    IncidentSeverity.values,
    localizedIncidentSeverityGuidance,
  );
  covers('incident status', IncidentStatus.values, localizedIncidentStatus);
  covers(
    'reporting level',
    IncidentReportingLevel.values,
    localizedReportingLevel,
  );
  covers(
    'reporting level description',
    IncidentReportingLevel.values,
    localizedReportingLevelDescription,
  );
  covers(
    'corrective action status',
    CorrectiveActionStatus.values,
    localizedCorrectiveActionStatus,
  );
  covers(
    'evidence kind',
    CorrectiveActionEvidenceKind.values,
    localizedEvidenceKind,
  );
  covers('report stage', ReportStage.values, (l10n, stage) {
    return localizedReportProgress(
      l10n,
      ReportProgress(
        'English',
        Colors.green,
        Icons.check,
        stage: stage,
        done: 1,
        total: 3,
      ),
    );
  });

  test('English screen labels match the English the domain records', () {
    for (final c in HazardCategory.values) {
      expect(localizedHazardCategory(en, c), c.label, reason: c.name);
    }
    for (final s in IncidentSeverity.values) {
      expect(localizedIncidentSeverity(en, s), s.label, reason: s.name);
    }
  });

  group('reporting steps', () {
    test('the steps the server defines are translated by id', () {
      for (final id in [
        'notifyCor',
        'immediatePhone',
        'sealSite',
        'notify24h',
        'email24h',
        'form3394',
      ]) {
        final label = localizedReportingStepLabel(sw, id, 'Recorded');
        expect(label, isNot('Recorded'), reason: id);
        expect(label.trim(), isNotEmpty, reason: id);
      }
    });

    test('a step the app does not know keeps its recorded label', () {
      expect(
        localizedReportingStepLabel(sw, 'clientRep', 'Call the client rep'),
        'Call the client rep',
      );
    });
  });

  group('errors', () {
    test("English keeps the service's own message word for word", () {
      for (final e in const <AppException>[
        PermissionDeniedException('Only the Site Manager can close this.'),
        NetworkException('No connection to the server.'),
        DataException('This hazard was already closed.'),
      ]) {
        expect(localizedError(en, e), e.message);
      }
    });

    test('Kiswahili translates the common failures', () {
      expect(
        localizedError(sw, const PermissionDeniedException('Not allowed.')),
        sw.errorPermissionDenied,
      );
      expect(
        localizedError(sw, const NetworkException('Offline.')),
        sw.errorNetwork,
      );
      expect(
        localizedError(sw, const AuthException('Sign in again.')),
        sw.errorSignIn,
      );
      expect(
        localizedError(sw, const ServerUpdateRequiredException('Update.')),
        sw.errorUpdateRequired,
      );
    });

    test('Kiswahili keeps an unmapped message rather than guessing', () {
      expect(
        localizedError(sw, const DataException('This hazard was closed.')),
        'This hazard was closed.',
      );
    });
  });

  test('relative times read naturally in both languages', () {
    final now = DateTime(2026, 12, 9, 12);
    expect(
      localizedRelativeTime(en, now.subtract(const Duration(minutes: 5)), now),
      en.timeAgo(en.timeMinutes(5)),
    );
    expect(
      localizedRelativeTime(sw, now.add(const Duration(hours: 3)), now),
      sw.timeIn(sw.timeHours(3)),
    );
    expect(
      localizedRelativeTime(sw, now.subtract(const Duration(days: 4)), now),
      sw.timeAgo(sw.timeDays(4)),
    );
  });

  group('load errors (AsyncErrorView)', () {
    FirebaseException fb(String code) =>
        FirebaseException(plugin: 'cloud_firestore', code: code);

    test('English is exactly the existing message', () {
      for (final error in <Object?>[
        fb('permission-denied'),
        fb('unavailable'),
        fb('internal'),
        const DataException('That inspection could not be loaded.'),
        null,
      ]) {
        expect(localizedLoadError(en, error), describeLoadError(error));
      }
    });

    test('Kiswahili translates each known case', () {
      expect(
        localizedLoadError(sw, fb('permission-denied')),
        sw.loadErrorPermission,
      );
      expect(
        localizedLoadError(sw, fb('deadline-exceeded')),
        sw.loadErrorNoConnection,
      );
      expect(localizedLoadError(sw, fb('not-found')), sw.loadErrorNotFound);
      expect(
        localizedLoadError(sw, fb('resource-exhausted')),
        sw.loadErrorBusy,
      );
      expect(localizedLoadError(sw, fb('internal')), sw.loadErrorGeneric);
      expect(
        localizedLoadError(sw, const NetworkException('Offline.')),
        sw.errorNetwork,
      );
      expect(localizedLoadError(sw, null), sw.loadErrorGeneric);
    });
  });

  group('meetings (PHASE 3c)', () {
    covers('meeting kind', SafetyMeetingKind.values, localizedMeetingKind);
    covers(
      'daily meeting status',
      DailySafetyMeetingStatus.values,
      localizedDailyMeetingStatus,
    );
    covers(
      'attendance',
      MeetingAttendanceStatus.values,
      localizedAttendanceStatus,
    );
    covers(
      'concern category',
      MeetingConcernCategory.values,
      localizedConcernCategory,
    );
    covers(
      'meeting evidence type',
      MeetingEvidenceType.values,
      localizedEvidenceType,
    );

    test('English labels are exactly the existing English', () {
      for (final k in SafetyMeetingKind.values) {
        expect(localizedMeetingKind(en, k), k.label);
        expect(localizedMeetingSchedule(en, k), k.schedule);
        expect(localizedMeetingAudience(en, k), k.audience);
        for (final topic in k.defaultTopics) {
          expect(localizedMeetingTopic(en, topic), topic);
        }
      }
      for (final s in DailySafetyMeetingStatus.values) {
        expect(localizedDailyMeetingStatus(en, s), s.label);
      }
      for (final s in MeetingAttendanceStatus.values) {
        expect(localizedAttendanceStatus(en, s), s.label);
      }
      for (final c in MeetingConcernCategory.values) {
        expect(localizedConcernCategory(en, c), c.label);
      }
      for (final e in MeetingEvidenceType.values) {
        expect(localizedEvidenceType(en, e), e.label);
      }
      for (final b in ['satisfied', 'required', 'none', 'other']) {
        expect(localizedBriefingLabel(en, b), briefingLabel(b));
      }
      for (final count in [null, 0, 1, 3]) {
        expect(localizedConcernCountLabel(en, count), concernCountLabel(count));
      }
      final day = DateTime(2026, 10, 15);
      expect(formatMeetingDayFor(en, day), formatMeetingDay(day));
    });

    test('oversight states: English unchanged, Kiswahili translated, an '
        'unknown state kept as sent', () {
      for (final (state, n) in [
        ('missing', 1),
        ('overdue', 1),
        ('returned', 1),
        ('notStarted', 1),
        ('inProgress', 1),
        ('submitted', 1),
        ('submitted', 3),
        ('accepted', 1),
        ('somethingNew', 1),
      ]) {
        final row = OversightRow(
          siteId: 's',
          siteName: 'S',
          date: '2026-12-01',
          foremanUid: 'f',
          foremanName: 'F',
          meetingId: 'm',
          activityNames: const [],
          state: state,
          submissionCount: n,
        );
        expect(localizedOversightState(en, row), row.stateLabel);
        if (state == 'somethingNew') {
          expect(localizedOversightState(sw, row), 'somethingNew');
        } else {
          expect(localizedOversightState(sw, row), isNot(row.stateLabel));
        }
      }
    });

    test('checklist subjects: shown translated, typed subjects unchanged', () {
      for (final k in SafetyMeetingKind.values) {
        final shown = [
          for (final topic in k.defaultTopics) localizedMeetingTopic(sw, topic),
        ];
        expect(shown.toSet(), hasLength(k.defaultTopics.length));
        for (var i = 0; i < shown.length; i++) {
          expect(shown[i], isNot(k.defaultTopics[i]));
        }
      }
      expect(localizedMeetingTopic(sw, 'Heat stress'), 'Heat stress');
    });
  });

  group('Safety Plans and schedules', () {
    test('English labels equal the domain labels; Kiswahili differs', () {
      for (final type in PlanItemType.values) {
        expect(localizedPlanItemType(en, type), type.label);
        if (type != PlanItemType.aha) {
          expect(localizedPlanItemType(sw, type), isNot(type.label));
        }
      }
      for (final status in PlanVersionStatus.values) {
        expect(localizedPlanVersionStatus(en, status), status.label);
        expect(localizedPlanVersionStatus(sw, status), isNot(status.label));
      }
      for (final status in ['pending', 'reviewed', 'reopened']) {
        expect(localizedReviewStatus(en, status), reviewStatusLabel(status));
        expect(
          localizedReviewStatus(sw, status),
          isNot(reviewStatusLabel(status)),
        );
      }
      expect(en.reviewNotApplicable, reviewNotApplicableLabel);
      for (final kind in findingCategories.keys) {
        for (final e in findingCategories[kind]!.entries) {
          expect(localizedFindingCategory(en, kind, e.key), e.value);
          expect(localizedFindingCategory(sw, kind, e.key), isNot(e.value));
        }
      }
      for (final type in [
        'notVerbatim',
        'aiClassification',
        'parentUnresolved',
        'ambiguity',
        'missing',
        'conflict',
      ]) {
        final flag = AiProposalFlag(type: type, note: '', origin: 'model');
        expect(localizedAiFlag(en, flag), flag.label);
        expect(localizedAiFlag(sw, flag), isNot(flag.label));
      }
    });

    test('stored ids and user text pass through unchanged', () {
      expect(localizedPlanItemStatus(en, 'verified'), 'verified');
      expect(localizedPlanIssueType(en, 'gap'), 'gap');
      expect(
        localizedPlanIssueResolution(en, 'clarifiedFromSource'),
        'clarifiedFromSource',
      );
      expect(localizedControlType(en, 'ppe'), 'ppe');
      expect(localizedPlanFieldLabel(sw, 'somethingNew'), 'somethingNew');
      expect(localizedFindingCategory(sw, 'x', 'y'), 'y');
      const citation = AiCitation(
        documentRevisionId: 'r',
        documentTitle: 'SYNTHETIC Plan',
        page: 5,
        section: 'Annex B',
      );
      expect(localizedAiCitation(en, citation), citation.label);
      expect(localizedAiCitation(sw, citation), contains('SYNTHETIC Plan'));
      expect(localizedAiCitation(sw, citation), endsWith(' · Annex B'));
    });
  });

  group('man-hours, alerts and risk assessments', () {
    covers('severity', SafetyAlertSeverity.values, localizedAlertSeverity);
    covers(
      'severity hint',
      SafetyAlertSeverity.values,
      localizedAlertSeverityHint,
    );
    covers('alert status', SafetyAlertStatus.values, localizedAlertStatus);
    covers(
      'alert category',
      SafetyAlertCategory.values,
      localizedAlertCategory,
    );
    covers(
      'risk assessment status',
      RiskAssessmentStatus.values,
      localizedRiskAssessmentStatus,
    );

    test('alert severity, status and category have labels in both '
        'languages; English is the domain label', () {
      for (final s in SafetyAlertSeverity.values) {
        expect(localizedAlertSeverity(en, s), s.label);
      }
      for (final s in SafetyAlertStatus.values) {
        expect(localizedAlertStatus(en, s), s.label);
      }
      for (final c in SafetyAlertCategory.values) {
        expect(localizedAlertCategory(en, c), c.label);
      }
      expect(
        localizedAlertSeverity(sw, SafetyAlertSeverity.critical),
        'Hatari kubwa',
      );
    });

    test('risk assessment status: English is the domain label', () {
      for (final s in RiskAssessmentStatus.values) {
        expect(localizedRiskAssessmentStatus(en, s), s.label);
      }
    });

    test('month and due-day labels: English unchanged, Kiswahili month '
        'names', () async {
      await initializeDateFormatting('sw');
      expect(localizedMonthLabel(en, '2026-09'), monthLabel('2026-09'));
      expect(
        localizedShortDay(en, DateTime(2026, 10, 25)),
        shortDay(DateTime(2026, 10, 25)),
      );
      expect(localizedMonthLabel(sw, '2026-09'), contains('Septemba'));
      expect(localizedMonthLabel(sw, '2026-09'), contains('2026'));
      expect(localizedShortDay(sw, DateTime(2026, 10, 25)), startsWith('25'));
      // A malformed stored month is shown as stored.
      expect(localizedMonthLabel(sw, 'soon'), 'soon');
    });
  });

  group('sign-in, registration and account approval', () {
    covers('account status', AccountStatus.values, localizedAccountStatus);
    covers('worker type', WorkerType.values, localizedWorkerType);

    test('English status and worker-type labels equal the domain labels', () {
      for (final s in AccountStatus.values) {
        expect(localizedAccountStatus(en, s), s.label);
      }
      for (final w in WorkerType.values) {
        expect(localizedWorkerType(en, w), w.label);
      }
    });

    test('every sign-in and registration failure has a Kiswahili message; '
        'English is the service message word for word', () {
      for (final code in [
        'invalid-email',
        'user-disabled',
        'user-not-found',
        'wrong-password',
        'invalid-credential',
        'too-many-requests',
        'operation-not-allowed',
        'email-already-in-use',
        'weak-password',
        'network-request-failed',
        'something-new',
      ]) {
        final error = AuthService.mapAuthError(
          FirebaseAuthException(code: code),
        );
        expect(localizedAccountError(en, error), error.message, reason: code);
        final kiswahili = localizedAccountError(sw, error);
        expect(kiswahili, isNot(error.message), reason: code);
        expect(kiswahili, isNot(sw.errorSignIn), reason: code);
      }
      expect(
        localizedAccountError(
          sw,
          AuthService.mapAuthError(FirebaseAuthException(code: 'x')),
        ),
        sw.authSomethingWrong,
      );
      expect(
        localizedAccountError(
          sw,
          AuthService.mapAuthError(
            FirebaseAuthException(code: 'wrong-password'),
          ),
        ),
        sw.authWrongCredentials,
      );
      expect(
        localizedAccountError(
          sw,
          const AuthException(
            'Sign-in is unavailable right now. Please try again later.',
          ),
        ),
        sw.authServiceUnavailable,
      );
    });

    test('approval failures have Kiswahili messages; a message the server '
        'wrote itself is shown as given', () {
      for (final code in [
        'permission-denied',
        'unauthenticated',
        'unavailable',
        'deadline-exceeded',
        'not-found',
        'already-exists',
        'failed-precondition',
        'internal',
      ]) {
        final error = AccountApprovalService.mapCallableError(
          FirebaseFunctionsException(code: code, message: 'raw'),
        );
        expect(localizedAccountError(en, error), error.message, reason: code);
        expect(
          localizedAccountError(sw, error),
          isNot(error.message),
          reason: code,
        );
      }
      final serverWritten = AccountApprovalService.mapCallableError(
        FirebaseFunctionsException(
          code: 'invalid-argument',
          message: 'organizationId is required.',
        ),
      );
      expect(
        localizedAccountError(sw, serverWritten),
        'organizationId is required.',
      );
    });
  });

  group('daily briefings', () {
    test('English shows the stored status as before; Kiswahili translates '
        'the known ones and keeps an unknown one as stored', () {
      for (final status in ['proposed', 'returned', 'published', 'archived']) {
        expect(localizedBriefingStatus(en, status), status);
      }
      expect(localizedBriefingStatus(sw, 'published'), 'Imechapishwa');
      expect(localizedBriefingStatus(sw, 'archived'), 'archived');
      final labels = {
        for (final s in ['proposed', 'returned', 'published'])
          localizedBriefingStatus(sw, s),
      };
      expect(labels, hasLength(3));
    });

    test('illustration names, with an unknown id as the work area', () {
      const ids = [
        'ppe',
        'fall_protection',
        'edge_protection',
        'tool_safety',
        'manual_handling',
      ];
      expect(localizedBriefingVisual(en, 'fall_protection'), 'Fall protection');
      expect(localizedBriefingVisual(en, 'something'), 'Work area');
      final kiswahili = {
        for (final id in [...ids, 'work_area']) localizedBriefingVisual(sw, id),
      };
      expect(kiswahili, hasLength(6));
    });

    test('a raw load error is never shown in Kiswahili', () {
      const raw = DataException('Could not load daily briefings: boom');
      expect(localizedBriefingError(en, raw), raw.message);
      expect(localizedBriefingError(sw, raw), sw.brLoadFailed);
      expect(
        localizedBriefingError(sw, const NetworkException('offline')),
        sw.errorNetwork,
      );
    });
  });

  group('organizations and video library', () {
    covers(
      'project/site status',
      OrganizationRecordStatus.values,
      localizedOrganizationRecordStatus,
    );
    const videoStatuses = [
      'draft',
      'inReview',
      'approved',
      'rejected',
      'published',
      'superseded',
      'withdrawn',
      null,
    ];
    covers('video status', videoStatuses, localizedVideoStatus);
    covers('video language', videoLanguages, localizedVideoLanguage);
    covers('reviewer capacity', const [
      'ceoOrProjectManager',
      'qualityAnalyst',
    ], localizedReviewerCapacity);

    test('English equals the existing labels; stored ids stay unchanged', () {
      for (final s in OrganizationRecordStatus.values) {
        expect(localizedOrganizationRecordStatus(en, s), s.label);
      }
      for (final s in videoStatuses) {
        expect(localizedVideoStatus(en, s), videoStatusLabel(s));
      }
      for (final l in videoLanguages) {
        expect(localizedVideoLanguage(en, l), videoLanguageNames[l]);
      }
      expect(localizedVideoLanguage(sw, 'en'), 'Kiingereza');
      expect(localizedVideoLanguage(sw, 'fr'), 'fr');
    });

    test('preparation states and timing match the model in English', () {
      for (final state in [
        'noVideo',
        'draft',
        'inReview',
        'approved',
        'rejected',
        'reviewRequired',
        'withdrawn',
        'archived',
        'languageGap',
        'somethingNew',
      ]) {
        for (final days in [0, 1, 4]) {
          final item = PreparationItem.fromMap({
            'siteId': 's',
            'siteName': 'S',
            'activityItemId': 'a',
            'activityName': 'A',
            'firstScheduledDay': '2026-12-14',
            'daysUntil': days,
            'peopleCount': 2,
            'state': state,
            'missingLanguages': ['sw', 'en'],
          });
          expect(localizedPreparationState(en, item), item.stateLabel);
          expect(localizedPreparationWhen(en, item), item.whenLabel);
          expect(localizedPreparationState(sw, item), isNotEmpty);
        }
      }
    });

    test('why an activity cannot have a video prepared matches the model', () {
      for (final verified in [true, false]) {
        for (final gapBlocked in [true, false]) {
          for (final hasHazards in [true, false]) {
            final a = WorkspaceActivity.fromMap({
              'activityItemId': 'a',
              'name': 'A',
              'verified': verified,
              'gapBlocked': gapBlocked,
              'hasHazards': hasHazards,
            });
            expect(localizedCannotPrepare(en, a), a.cannotPrepare);
            expect(
              localizedCannotPrepare(sw, a) == null,
              a.cannotPrepare == null,
            );
          }
        }
      }
    });
  });

  group('Daily Pre-Start Check (PHASE 3c)', () {
    test('answer labels: English is the model label', () {
      for (final a in PreStartAnswer.values) {
        expect(localizedPreStartAnswer(en, a), a.label);
        expect(localizedPreStartAnswer(sw, a), isNot(a.label));
      }
    });

    const known = [
      "This Pre-Start Check was for 2026-10-06 and could not be sent that "
          "day. Please do today's check.",
      "You have already completed today's Pre-Start Check.",
      'Please say what you fixed, or what is wrong, for every "No" answer.',
      "Today's questions have changed. Please reopen the check and try "
          'again.',
      'The Daily Pre-Start Check is completed by workers.',
      "You have no scheduled work today, so there is no Pre-Start Check to "
          "do. Your Site Manager's weekly schedule sets your work.",
      'No signal. Open the app once with signal each morning so the '
          "Pre-Start questions are on your phone, then you can do today's "
          'check without signal.',
      'No signal, and this could not be saved on this phone. Please try '
          'again once you have signal.',
      'Please sign in again, then try once more.',
      'You do not have permission to do that.',
    ];

    test('errors: English is the message; Kiswahili never shows raw text', () {
      for (final m in known) {
        expect(localizedPreStartError(en, DataException(m)), m);
        expect(localizedPreStartMessage(en, m), m);
        final translated = localizedPreStartError(sw, DataException(m));
        expect(translated, isNot(m));
        expect(translated, isNot(sw.preStartErrorGeneric), reason: m);
        expect(localizedPreStartMessage(sw, m), translated);
      }
      expect(
        localizedPreStartError(sw, DataException(known.first)),
        contains('2026-10-06'),
      );
      expect(
        localizedPreStartError(sw, const DataException('answers is required.')),
        sw.preStartErrorGeneric,
      );
      expect(localizedPreStartMessage(sw, 'answers is required.'), isNull);
      expect(
        localizedPreStartError(sw, const NetworkException('x')),
        sw.errorNetwork,
      );
      expect(
        localizedPreStartError(sw, const PermissionDeniedException('x')),
        sw.errorPermissionDenied,
      );
      expect(
        localizedPreStartError(sw, const AuthException('x')),
        sw.errorSignIn,
      );
    });
  });

  group('offline outbox (PHASE 3c)', () {
    const labels = [
      "Start today's meeting",
      'Meeting attendance',
      'Meeting concern',
      'Remove meeting point',
      'Meeting summary',
      'Incident report',
      'Hazard report',
      'Near-miss report',
      'Inspection answer',
      'Inspection submitted',
      'Man-hours',
      'Notification opened',
      'Daily Pre-Start Check',
      'Video watched (declared)',
      'Video playback',
      'Briefing acknowledgement',
      'Video acknowledgement',
    ];

    test('stored labels: English as stored; every app label translated', () {
      for (final l in labels) {
        expect(localizedOutboxLabel(en, l), l);
        expect(localizedOutboxLabel(sw, l), isNot(l), reason: l);
      }
      expect(
        localizedOutboxLabel(sw, 'Supplementary briefing - Roof edge'),
        sw.outboxLabelSupplementaryBriefing('Roof edge'),
      );
      expect(
        localizedOutboxLabel(sw, 'Meeting point - Ladders'),
        sw.outboxLabelMeetingPoint('Ladders'),
      );
      expect(
        localizedOutboxLabel(en, 'Meeting point - Ladders'),
        'Meeting point - Ladders',
      );
      expect(localizedOutboxLabel(sw, 'someCallable'), 'someCallable');
    });

    test('stored reasons: English word for word; Kiswahili never raw', () {
      const refused = 'The safety service refused this entry.';
      const noSpace =
          'No signal, and not enough space on this phone to keep the photo. '
          'Try again without the photo, or once you have signal.';
      for (final m in [refused, noSpace, 'Too late.']) {
        expect(localizedOutboxError(en, m), m);
      }
      expect(localizedOutboxError(sw, refused), sw.outboxRefused);
      expect(localizedOutboxError(sw, noSpace), sw.outboxNoSpacePhoto);
      expect(localizedOutboxError(sw, 'Too late.'), sw.outboxRefused);
      expect(
        localizedOutboxError(sw, 'Please sign in again, then try once more.'),
        sw.errorSignIn,
      );
      expect(
        localizedOutboxError(
          sw,
          "You have already completed today's Pre-Start Check.",
        ),
        sw.preStartErrorAlreadyDone,
      );
    });

    test('counts use the right plural', () {
      expect(en.outboxFailed(1), '1 entry could not be sent - tap to see why');
      expect(
        en.outboxFailed(3),
        '3 entries could not be sent - tap to see why',
      );
      expect(
        en.outboxWaitingOffline(2),
        '2 entries saved on this phone - will send when the signal comes '
        'back',
      );
      expect(
        en.outboxWaitingSending(1),
        '1 entry saved on this phone - sending',
      );
      expect(sw.outboxWaitingSending(1), startsWith('Ingizo 1'));
      expect(sw.outboxWaitingSending(2), startsWith('Maingizo 2'));
    });
  });

  group('final consistency fixes (PHASE 3c)', () {
    const session = [
      'Failed to load your profile.',
      'Sign-out failed. Please try again.',
      'Sign in to choose your language.',
    ];

    test('session messages: English word for word; Kiswahili translated', () {
      for (final m in session) {
        expect(localizedAccountError(en, DataException(m)), m);
        expect(localizedAccountError(en, AuthException(m)), m);
        final translated = localizedAccountError(sw, DataException(m));
        expect(translated, isNot(m), reason: m);
        expect(localizedAccountError(sw, AuthException(m)), translated);
      }
      expect(
        localizedAccountError(
          sw,
          const DataException('Failed to load your profile.'),
        ),
        sw.sessionProfileLoadFailed,
      );
    });

    test('"Due {date}" reads the same in Reports and Corrective Actions', () {
      expect(en.repDue('2026-11-02'), en.caDueChip('2026-11-02'));
      expect(sw.repDue('2026-11-02'), sw.caDueChip('2026-11-02'));
    });

    test('the Risk Assessments search hint is translated', () {
      expect(en.raSearchAhas, 'Search AHAs and drafts');
      expect(sw.raSearchAhas, isNot(en.raSearchAhas));
      expect(sw.raSearchAhas, contains('AHA'));
    });
  });
}
