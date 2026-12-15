import '../../../l10n/l10n.dart';
import 'package:flutter/material.dart';
import '../../../core/widgets/live_stream_builder.dart';
import 'package:provider/provider.dart';
import '../../../core/services/firestore_service.dart';
import '../../../core/services/session_controller.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../authentication/data/account_approval_service.dart';
import '../../authentication/domain/app_role.dart';
import '../../authentication/domain/worker_type.dart';
import '../../organizations/data/organization_repository.dart';
import '../../organizations/data/project_repository.dart';
import '../../organizations/data/site_repository.dart';
import '../../organizations/domain/organization.dart';
import '../data/daily_safety_meeting_repository.dart';
import 'admin_daily_safety_meetings_screen.dart';
import 'scheduled_field_day.dart';
import '../../../core/widgets/async_error_view.dart';

/// The bottom-nav "Meetings" destination ([AppRoutes.dailySafetyMeetings]) —
/// dispatches to the right screen for the signed-in user's own role, rather
/// than assuming every visitor is a foreman.
///
/// A recorder — a Foreman, the company Safety Officer (recording at any
/// site, plus a Review action into the submitted list), or a
/// subcontractor-type Worker running their own crew's talk — gets
/// [ScheduledFieldDayScreen]. Since 2026-12-02 the meeting comes ONLY
/// from today's schedule (activities adopted from the approved Safety
/// Plan); the retired manual-activity workspace is gone.
///
/// Any other role for which [AppRole.canReviewDailySafetyMeetings] is
/// true — [AppRole.siteManager] — gets
/// [AdminDailySafetyMeetingsScreen] for their own organization instead,
/// so "Meetings" in the nav bar means "the meetings I need to see" for
/// whoever is signed in, not just the recorder's workspace.
///
/// R1: the system-only [AppRole.admin] is shown a plain "not part of this
/// role" message — it neither records nor reviews meetings. A worker holds
/// neither capability and falls through to the existing messaging.
class DailySafetyMeetingsRouterScreen extends StatelessWidget {
  const DailySafetyMeetingsRouterScreen({
    super.key,
    this.organizationRepository,
    this.firestoreService,
    this.meetingRepository,
    this.projectRepository,
    this.siteRepository,
    this.approvalService,
  });

  /// Injected in tests. Production builds pass nothing and the state
  /// constructs the real dependency.
  final OrganizationRepository? organizationRepository;

  /// Injected in tests, and threaded through to
  /// [AdminDailySafetyMeetingsScreen] for a reviewer role so a test's fake
  /// Firestore instance backs the whole drill-down, matching how
  /// [AdminDailySafetyMeetingsScreen] itself threads these through to
  /// [DailySafetyMeetingSummaryScreen]. Production builds pass nothing and
  /// every repository resolves the real Firebase instance lazily.
  final FirestoreService? firestoreService;
  final DailySafetyMeetingRepository? meetingRepository;
  final ProjectRepository? projectRepository;
  final SiteRepository? siteRepository;
  final AccountApprovalService? approvalService;

  @override
  Widget build(BuildContext context) {
    final sessionController = context.watch<SessionController>();
    final profile = sessionController.profile;
    // A reviewer's role now lives on their active Membership for every role
    // except admin (whose platformRole carries it, org-less by
    // construction) — see UserProfile's doc comment on the multi-org model.
    final role =
        profile?.platformRole ?? sessionController.activeMembership?.role;
    final isPlatformAdministrator = profile?.isPlatformAdministrator ?? false;

    // R1: the system-only Admin has no meeting workspace and reviews no
    // meeting — never fall through to the Foreman's recording screen.
    if (isPlatformAdministrator) {
      return Center(
        child: Padding(
          padding: EdgeInsets.all(AppSpacing.lg),
          child: Text(
            context.l10n.mtgAdminNotRole,
            style: AppTextStyles.bodyMedium,
            textAlign: TextAlign.center,
          ),
        ),
      );
    }

    final resolvedFirestoreService = firestoreService ?? FirestoreService();
    final repository =
        organizationRepository ??
        OrganizationRepository(firestoreService: resolvedFirestoreService);

    // Recorders first: Foreman, Safety Officer, and subcontractor-type
    // Worker all record through the schedule-linked field day (the
    // server re-checks the same shapes in `requireActiveRecorder`).
    final workerType = sessionController.activeMembership?.workerType;
    final isRecorder =
        role == AppRole.foreman ||
        role == AppRole.safetyOfficer ||
        (role == AppRole.worker && workerType == WorkerType.subcontractor);
    if (isRecorder) {
      final org = sessionController.activeOrganizationId;
      if (org != null) {
        return ScheduledFieldDayScreen(
          organizationId: org,
          onReviewMeetings: role == AppRole.safetyOfficer
              ? () async {
                  final organization = await repository.watchById(org).first;
                  if (!context.mounted || organization == null) return;
                  await Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => AdminDailySafetyMeetingsScreen(
                        organization: organization,
                        firestoreService: firestoreService,
                        meetingRepository: meetingRepository,
                        projectRepository: projectRepository,
                        siteRepository: siteRepository,
                        approvalService: approvalService,
                      ),
                    ),
                  );
                }
              : null,
        );
      }
    }

    if (role == null ||
        !(role.canReviewDailySafetyMeetings ||
            sessionController.isSafetyOversightReadOnly)) {
      return Center(
        child: Padding(
          padding: EdgeInsets.all(AppSpacing.lg),
          child: Text(
            context.l10n.mtgWorkerInfo,
            style: AppTextStyles.bodyMedium,
            textAlign: TextAlign.center,
          ),
        ),
      );
    }

    final organizationId = sessionController.activeOrganizationId;
    if (organizationId == null) {
      return Center(
        child: Padding(
          padding: EdgeInsets.all(AppSpacing.lg),
          child: Text(
            context.l10n.mtgOrgNotSetUp,
            style: AppTextStyles.bodyMedium,
            textAlign: TextAlign.center,
          ),
        ),
      );
    }

    return LiveStreamBuilder<Organization?>(
      streamKey: (organizationId, organizationId),
      stream: () => repository.watchById(organizationId),
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return AsyncErrorView(error: snapshot.error);
        }
        final organization = snapshot.data;
        final isLoading = snapshot.connectionState == ConnectionState.waiting;

        if (isLoading && organization == null) {
          return const Center(child: CircularProgressIndicator());
        }
        if (organization == null) {
          return Center(
            child: Padding(
              padding: EdgeInsets.all(AppSpacing.lg),
              child: Text(
                context.l10n.mtgOrgLoadFailed,
                style: AppTextStyles.bodyMedium,
                textAlign: TextAlign.center,
              ),
            ),
          );
        }

        return AdminDailySafetyMeetingsScreen(
          organization: organization,
          firestoreService: firestoreService,
          meetingRepository: meetingRepository,
          projectRepository: projectRepository,
          siteRepository: siteRepository,
          approvalService: approvalService,
        );
      },
    );
  }
}
