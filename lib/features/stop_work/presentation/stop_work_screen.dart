import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/services/firestore_service.dart';
import '../../../core/services/session_controller.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/widgets/accent_card.dart';
import '../../../core/widgets/feature_header.dart';
import '../../../core/widgets/live_stream_builder.dart';
import '../../../l10n/l10n.dart';
import '../../authentication/domain/app_role.dart';
import '../../authentication/domain/membership.dart';
import '../../corrective_actions/data/corrective_action_repository.dart';
import '../../organizations/data/site_repository.dart';
import '../../work_schedule/data/schedule_service.dart';
import '../data/stop_work_repository.dart';
import '../data/stop_work_service.dart';
import '../domain/stop_work_event.dart';
import 'record_stop_work_screen.dart';
import 'stop_work_detail_screen.dart';
import 'stop_work_style.dart';

/// The "Stop Work" page: work stopped now, then past stops.
///
/// A Foreman and a Worker see their own sites, a Site Manager and a Safety
/// Officer every site. Every one of them may record a stop.
/// The callables and `firestore.rules` enforce all of it.
class StopWorkScreen extends StatefulWidget {
  const StopWorkScreen({
    super.key,
    this.repository,
    this.service,
    this.correctiveActionRepository,
    this.siteRepository,
    this.scheduleService,
  });

  /// Injected in tests.
  final StopWorkRepository? repository;
  final StopWorkService? service;
  final CorrectiveActionRepository? correctiveActionRepository;
  final SiteRepository? siteRepository;
  final ScheduleService? scheduleService;

  @override
  State<StopWorkScreen> createState() => _StopWorkScreenState();
}

class _StopWorkScreenState extends State<StopWorkScreen> {
  late final StopWorkService _service = widget.service ?? StopWorkService();
  StopWorkRepository? _repository;

  StopWorkRepository _repositoryFor(String organizationId) {
    final existing = _repository;
    if (existing != null && existing.organizationId == organizationId) {
      return existing;
    }
    return _repository =
        widget.repository ??
        StopWorkRepository(
          firestoreService: FirestoreService(),
          organizationId: organizationId,
        );
  }

  void _open(Widget page) => Navigator.of(
    context,
    rootNavigator: true,
  ).push(MaterialPageRoute<void>(builder: (_) => page));

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final session = context.watch<SessionController>();
    final membership = session.activeMembership;
    final organizationId = session.activeOrganizationId;
    if (organizationId == null ||
        membership == null ||
        membership.status != MembershipStatus.active) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Text(
            l10n.dashNoOrganization,
            style: AppTextStyles.bodyMedium,
            textAlign: TextAlign.center,
          ),
        ),
      );
    }
    final role = membership.role;
    final siteIds = session.siteScopedReadIds;
    final repository = _repositoryFor(organizationId);

    Widget card(StopWorkEvent event) => Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
      child: StopWorkCard(
        event: event,
        onTap: () => _open(
          StopWorkDetailScreen(
            organizationId: organizationId,
            stopWorkId: event.id,
            role: role,
            uid: session.profile?.uid ?? '',
            repository: repository,
            service: _service,
            correctiveActionRepository: widget.correctiveActionRepository,
            scheduleService: widget.scheduleService,
          ),
        ),
      ),
    );

    return Scaffold(
      body: LiveStreamBuilder<List<StopWorkEvent>>(
        streamKey: (repository, siteIds?.join(',')),
        stream: () => repository.watchForOrganization(siteIds: siteIds),
        builder: (context, snapshot) {
          final all = snapshot.data ?? const <StopWorkEvent>[];
          final active = all.where((e) => e.isStopped).toList();
          final past = all.where((e) => !e.isStopped).toList();
          return ListView(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.md,
              AppSpacing.md,
              AppSpacing.md,
              96,
            ),
            children: [
              FeatureHeader(
                title: l10n.navStopWork,
                subtitle: l10n.stopWorkSubtitle,
                icon: Icons.front_hand,
                color: AppColors.stop,
                chips: [
                  if (snapshot.hasData)
                    FeatureChip(
                      icon: Icons.front_hand,
                      label: l10n.stopWorkActiveChip(active.length),
                    ),
                ],
              ),
              const SizedBox(height: AppSpacing.md),
              if (snapshot.hasError)
                Text(l10n.stopWorkLoadFailed, style: AppTextStyles.bodyMedium)
              else if (!snapshot.hasData)
                const Center(child: CircularProgressIndicator())
              else ...[
                FeatureSectionTitle(
                  title: l10n.stopWorkSectionActive,
                  icon: Icons.front_hand,
                  color: AppColors.stop,
                  count: active.length,
                ),
                const SizedBox(height: AppSpacing.sm),
                if (active.isEmpty)
                  Text(l10n.stopWorkNoneActive, style: AppTextStyles.bodyMedium)
                else
                  for (final event in active) card(event),
                if (past.isNotEmpty) ...[
                  const SizedBox(height: AppSpacing.lg),
                  FeatureSectionTitle(
                    title: l10n.stopWorkSectionPast,
                    icon: Icons.play_circle,
                    color: AppColors.go,
                    count: past.length,
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  for (final event in past) card(event),
                ],
              ],
            ],
          );
        },
      ),
      floatingActionButton: role == AppRole.admin
          ? null
          : FloatingActionButton.extended(
              heroTag: 'record-stop-work',
              backgroundColor: AppColors.stop,
              foregroundColor: AppColors.onColor(AppColors.stop),
              onPressed: () => _open(
                RecordStopWorkScreen(
                  service: _service,
                  siteRepository: widget.siteRepository,
                  scheduleService: widget.scheduleService,
                ),
              ),
              icon: const Icon(Icons.front_hand),
              label: Text(l10n.stopWorkRecord),
            ),
    );
  }
}

/// One stop in the list: where, why, how serious and whether it still holds.
class StopWorkCard extends StatelessWidget {
  const StopWorkCard({super.key, required this.event, this.onTap});

  final StopWorkEvent event;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final color = event.isStopped ? AppColors.stop : AppColors.go;
    final severity = event.severity;
    return AccentCard(
      color: color,
      icon: event.isStopped ? Icons.front_hand : Icons.play_circle,
      title: event.siteName ?? l10n.commonSite,
      onTap: onTap,
      dimmed: !event.isStopped,
      badges: [
        if (event.emergencyKind case final kind?)
          AccentBadge(
            label: '${l10n.sosTitle}: ${kind.label(l10n)}',
            color: kind.color,
          ),
        AccentBadge(
          label: event.isStopped
              ? l10n.stopWorkStatusStopped
              : l10n.stopWorkStatusResumed,
          color: color,
        ),
        if (severity != null)
          AccentBadge(label: severity.label(l10n), color: severity.color),
      ],
      body: event.description,
      details: [
        AccentDetail(
          icon: Icons.construction,
          text: event.baselineActivityItemId == null
              ? l10n.stopWorkWholeSite
              : l10n.stopWorkOneActivity,
        ),
        if (event.recordedAt != null)
          AccentDetail(
            icon: Icons.schedule,
            text: formatStopWorkTime(event.recordedAt!),
          ),
      ],
    );
  }
}
