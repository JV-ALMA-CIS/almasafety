import '../../../l10n/l10n.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../../core/services/firestore_service.dart';
import '../../../core/services/session_controller.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/widgets/feature_header.dart';
import '../../../core/widgets/project_site_picker.dart';
import '../../../routing/app_routes.dart';
import '../../authentication/domain/app_role.dart';
import '../../authentication/domain/membership.dart';
import '../../organizations/data/project_repository.dart';
import '../../organizations/data/site_repository.dart';
import '../../organizations/domain/site.dart';
import '../../work_schedule/data/safety_review_service.dart';
import '../data/daily_briefing_service.dart';
import '../data/video_service.dart';
import 'daily_briefings_panel.dart';

/// Briefings page for AHA based daily text instructions.
///
/// Video lessons remain available from the learning library. This route
/// shows only the published activity briefings, the Safety Officer's review
/// queue, and the crew acknowledgement state for the assigned work.
class BriefingsScreen extends StatefulWidget {
  const BriefingsScreen({
    super.key,
    this.service,
    this.dailyBriefingService,
    this.siteRepository,
    this.projectRepository,
    this.reviewService,
    this.focusRequirementId,
    this.focusDailyBriefingId,
  });

  final VideoService? service;
  final DailyBriefingService? dailyBriefingService;
  final String? focusRequirementId;
  final String? focusDailyBriefingId;
  final SiteRepository? siteRepository;
  final ProjectRepository? projectRepository;
  final SafetyReviewService? reviewService;

  @override
  State<BriefingsScreen> createState() => _BriefingsScreenState();
}

class _BriefingsScreenState extends State<BriefingsScreen> {
  String? _siteId;
  int _refreshGeneration = 0;

  @override
  Widget build(BuildContext context) {
    final session = context.watch<SessionController>();
    final organizationId = session.activeOrganizationId;
    final membership = session.activeMembership;
    if (session.profile?.isPlatformAdministrator == true ||
        organizationId == null ||
        membership == null ||
        membership.status != MembershipStatus.active) {
      return Center(
        child: Padding(
          padding: EdgeInsets.all(AppSpacing.lg),
          child: Text(
            context.l10n.brAdminOnly,
            style: AppTextStyles.bodyMedium,
            textAlign: TextAlign.center,
          ),
        ),
      );
    }

    final role = membership.role;
    final isWorker = role == AppRole.worker;
    final isForeman = role == AppRole.foreman;
    final isCrew = isWorker || isForeman;
    final isSupervisor =
        role == AppRole.siteManager || role == AppRole.safetyOfficer;
    final repository =
        widget.siteRepository ??
        SiteRepository(
          firestoreService: FirestoreService(),
          organizationId: organizationId,
        );

    return RefreshIndicator(
      onRefresh: () async => setState(() => _refreshGeneration++),
      child: ListView(
        padding: const EdgeInsets.all(AppSpacing.md),
        children: [
          FeatureHeader(
            title: context.l10n.navBriefings,
            subtitle: isWorker
                ? context.l10n.brSubtitleWorker
                : isForeman
                ? context.l10n.brSubtitleForeman
                : context.l10n.brSubtitleSupervisor,
            icon: Icons.menu_book_outlined,
            color: AppColors.primary,
          ),
          if (isSupervisor) ...[
            const SizedBox(height: AppSpacing.sm),
            Text(
              context.l10n.brSupervisorNote,
              style: AppTextStyles.bodyMedium,
            ),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () => context.go(AppRoutes.dailySafetyMeetings),
                icon: const Icon(Icons.groups_outlined),
                label: Text(context.l10n.brOpenMeetings),
              ),
            ),
          ],
          const SizedBox(height: AppSpacing.sm),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () => context.go(AppRoutes.learningConcerns),
              icon: const Icon(Icons.forum_outlined),
              label: Text(context.l10n.brConcerns),
            ),
          ),
          if (isCrew)
            ..._assignedSiteBriefings(
              organizationId,
              membership.siteIds,
              role.name,
            ),
          if (isSupervisor)
            ..._supervisorBriefings(
              organizationId,
              repository.watchAll(),
              role.name,
              session.profile?.uid ?? '',
            ),
        ],
      ),
    );
  }

  List<Widget> _assignedSiteBriefings(
    String organizationId,
    List<String> siteIds,
    String role,
  ) => [
    const SizedBox(height: AppSpacing.sm),
    Text(
      role == 'foreman' ? context.l10n.brMyCrew : context.l10n.brMine,
      style: AppTextStyles.titleLarge,
    ),
    const SizedBox(height: AppSpacing.sm),
    if (siteIds.isEmpty) Text(context.l10n.brNoSites),
    for (final siteId in siteIds) ...[
      Text(context.l10n.brSiteId(siteId), style: AppTextStyles.titleLarge),
      DailyBriefingsPanel(
        key: ValueKey(
          'crew-daily-briefings-$organizationId-$siteId-'
          '$_refreshGeneration',
        ),
        organizationId: organizationId,
        siteId: siteId,
        role: role,
        initialBriefingId: widget.focusDailyBriefingId,
        service: widget.dailyBriefingService,
      ),
    ],
  ];

  List<Widget> _supervisorBriefings(
    String organizationId,
    Stream<List<Site>> sites,
    String role,
    String uid,
  ) => [
    const SizedBox(height: AppSpacing.lg),
    Text(
      role == 'safetyOfficer'
          ? context.l10n.brForReview
          : context.l10n.brCrewDaily,
      style: AppTextStyles.titleLarge,
    ),
    const SizedBox(height: AppSpacing.sm),
    StreamBuilder<List<Site>>(
      stream: sites,
      builder: (context, snapshot) {
        if (snapshot.hasError) return Text(context.l10n.brSitesFailed);
        final list = snapshot.data ?? const <Site>[];
        // Project-first: a Site Manager/Safety Officer serving several
        // projects picks the project once; a single-site project
        // selects its site automatically (the picker reports it).
        return ProjectSitePicker(
          organizationId: organizationId,
          uid: uid,
          sites: list,
          selectedSiteId: _siteId,
          siteLabel: context.l10n.commonSite,
          projectRepository:
              widget.projectRepository ??
              (Firebase.apps.isEmpty
                  ? null
                  : ProjectRepository(
                      firestoreService: FirestoreService(),
                      organizationId: organizationId,
                    )),
          onSiteChanged: (value) => setState(() => _siteId = value),
        );
      },
    ),
    if (_siteId != null)
      DailyBriefingsPanel(
        key: ValueKey(
          'supervisor-daily-briefings-$organizationId-$_siteId-'
          '$_refreshGeneration',
        ),
        organizationId: organizationId,
        siteId: _siteId!,
        role: role,
        initialBriefingId: widget.focusDailyBriefingId,
        service: widget.dailyBriefingService,
      ),
  ];
}
