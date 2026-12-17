import 'package:flutter/material.dart';

import '../../../core/errors/app_exception.dart';
import '../../../core/offline/outbox.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/utils/meeting_date.dart';
import '../../../core/widgets/accent_card.dart';
import '../../../core/widgets/feature_header.dart';
import '../../../l10n/l10n.dart';
import '../../../l10n/safety_labels.dart';
import '../../authentication/presentation/auth_error_banner.dart';
import '../../hazards/data/hazard_service.dart';
import '../../hazards/domain/hazard_kind.dart';
import '../../hazards/presentation/report_hazard_screen.dart';
import '../../incidents/data/incident_service.dart';
import '../../incidents/presentation/report_incident_screen.dart';
import '../../learning_videos/data/daily_briefing_service.dart';
import '../../learning_videos/presentation/briefing_cards_screen.dart';
import '../../pre_start_checks/data/pre_start_check_service.dart';
import '../../pre_start_checks/domain/pre_start_check.dart';
import '../../pre_start_checks/presentation/pre_start_check_screen.dart';
import '../../pre_start_checks/presentation/pre_start_outcome_style.dart';
import '../data/crew_device_service.dart';

/// One worker's own page on their Foreman's device, opened with their PIN:
/// today's briefings, the Pre-Start Check and reporting a problem, all
/// recorded as theirs. "Done" gives the device to the next person.
class CrewMemberScreen extends StatefulWidget {
  const CrewMemberScreen({
    super.key,
    required this.organizationId,
    required this.siteId,
    required this.session,
    this.briefingService,
    this.preStartService,
  });

  final String organizationId;
  final String siteId;
  final CrewSession session;

  /// Injected in tests.
  final DailyBriefingService? briefingService;
  final PreStartCheckService? preStartService;

  @override
  State<CrewMemberScreen> createState() => _CrewMemberScreenState();
}

class _CrewMemberScreenState extends State<CrewMemberScreen> {
  late final _outbox = CrewOutbox(widget.session.payload);
  late final DailyBriefingService _briefings =
      widget.briefingService ??
      DailyBriefingService(crew: widget.session.payload);
  late final PreStartCheckService _preStart =
      widget.preStartService ??
      PreStartCheckService(crew: widget.session.payload, outbox: _outbox);

  late Future<List<DailyBriefing>> _today = _loadBriefings();
  late Future<MyPreStartCheck> _check = _loadCheck();
  bool _busy = false;
  AppException? _error;

  Future<List<DailyBriefing>> _loadBriefings() async {
    final all = await _briefings.list(widget.organizationId, widget.siteId);
    final today = meetingDate();
    return [
      for (final b in all)
        if (b.day == today) b,
    ];
  }

  Future<MyPreStartCheck> _loadCheck() =>
      _preStart.getMyPreStartCheck(organizationId: widget.organizationId);

  Future<void> _confirm(DailyBriefing briefing) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await _briefings.acknowledge(
        organizationId: widget.organizationId,
        siteId: widget.siteId,
        briefingId: briefing.id,
      );
      _today = _loadBriefings();
    } on AppException catch (e) {
      _error = e;
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _read(DailyBriefing briefing) async {
    final ready = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => BriefingCardsScreen(
          briefing: briefing,
          kiswahili: context.l10n.localeName.startsWith('sw'),
          canConfirm: !briefing.acknowledged,
        ),
      ),
    );
    if (ready == true && mounted) await _confirm(briefing);
  }

  Future<void> _answer(MyPreStartCheck check) async {
    await Navigator.of(context).push(
      MaterialPageRoute<Object?>(
        builder: (_) => PreStartCheckScreen(
          organizationId: widget.organizationId,
          check: check,
          service: _preStart,
        ),
      ),
    );
    if (mounted) {
      setState(() {
        _check = _loadCheck();
      });
    }
  }

  Widget _hazardForm(HazardKind kind) => ReportHazardScreen(
    initialKind: kind,
    initialSiteId: widget.siteId,
    onlySiteId: widget.siteId,
    hazardService: HazardService(outbox: _outbox),
  );

  void _report(Widget form) =>
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => form));

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final error = _error;
    return Scaffold(
      // No title and no back arrow: the banner says whose page it is, and
      // Done is the way out.
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.all(AppSpacing.md),
                children: [
                  FeatureHeader(
                    title: widget.session.name,
                    subtitle: l10n.crewMemberSubtitle,
                    icon: Icons.person,
                    color: AppColors.forLabel(widget.session.name),
                  ),
                  const SizedBox(height: AppSpacing.md),
                  if (error != null) ...[
                    AuthErrorBanner(message: localizedError(l10n, error)),
                    const SizedBox(height: AppSpacing.md),
                  ],
                  _briefingCards(),
                  const SizedBox(height: AppSpacing.sm),
                  _preStartCard(),
                  const SizedBox(height: AppSpacing.lg),
                  Text(l10n.crewReportHeading, style: AppTextStyles.titleLarge),
                  const SizedBox(height: AppSpacing.sm),
                  AccentCard(
                    color: AppColors.hazards,
                    icon: Icons.warning_amber,
                    title: l10n.issueCouldTitle,
                    body: l10n.issueCouldExamples,
                    onTap: () => _report(_hazardForm(HazardKind.hazard)),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  AccentCard(
                    color: AppColors.learning,
                    icon: Icons.directions_run,
                    title: l10n.issueNearlyTitle,
                    body: l10n.issueNearlyExamples,
                    onTap: () => _report(_hazardForm(HazardKind.nearMiss)),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  AccentCard(
                    color: AppColors.stop,
                    icon: Icons.personal_injury,
                    title: l10n.issueActuallyTitle,
                    body: l10n.issueActuallyExamples,
                    onTap: () => _report(
                      ReportIncidentScreen(
                        onlySiteId: widget.siteId,
                        incidentService: IncidentService(outbox: _outbox),
                        nearMissForm: (_) => _hazardForm(HazardKind.nearMiss),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(AppSpacing.md),
              child: SizedBox(
                width: double.infinity,
                height: 56,
                child: FilledButton.icon(
                  key: const ValueKey('crew-done'),
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.logout),
                  label: Text(l10n.crewDone),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _briefingCards() => FutureBuilder<List<DailyBriefing>>(
    future: _today,
    builder: (context, snapshot) {
      final l10n = context.l10n;
      final error = snapshot.error;
      if (error != null) {
        return Text(
          error is AppException
              ? localizedBriefingError(l10n, error)
              : l10n.brLoadFailed,
        );
      }
      final briefings = snapshot.data;
      if (briefings == null) return const LinearProgressIndicator();
      if (briefings.isEmpty) return Text(l10n.crewNoBriefing);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final briefing in briefings) ...[
            AccentCard(
              key: ValueKey('crew-briefing-${briefing.id}'),
              color: briefing.acknowledged
                  ? AppColors.success
                  : AppColors.forLabel(briefing.activityName),
              icon: briefing.acknowledged ? Icons.check : Icons.menu_book,
              title: briefing.activityName,
              body: briefing.acknowledged
                  ? l10n.brYouAcknowledged
                  : l10n.crewBriefedByForeman,
              actions: [
                if (!briefing.acknowledged)
                  FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: AppColors.go,
                      foregroundColor: Colors.white,
                    ),
                    onPressed: _busy ? null : () => _confirm(briefing),
                    icon: const Icon(Icons.check),
                    label: Text(l10n.crewIAmReady),
                  ),
                OutlinedButton.icon(
                  onPressed: _busy ? null : () => _read(briefing),
                  icon: const Icon(Icons.style_outlined),
                  label: Text(
                    briefing.acknowledged ? l10n.brReadAgain : l10n.crewReadIt,
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.sm),
          ],
        ],
      );
    },
  );

  Widget _preStartCard() => FutureBuilder<MyPreStartCheck>(
    future: _check,
    builder: (context, snapshot) {
      final l10n = context.l10n;
      final error = snapshot.error;
      if (error != null) {
        return AccentCard(
          color: AppColors.textSecondary,
          icon: Icons.checklist,
          title: l10n.preStartTitle,
          body: error is AppException
              ? localizedError(l10n, error)
              : l10n.preStartCouldNotLoad,
        );
      }
      final check = snapshot.data;
      if (check == null || snapshot.connectionState != ConnectionState.done) {
        return const LinearProgressIndicator();
      }
      final outcome = check.submission?.outcome;
      return AccentCard(
        key: const ValueKey('crew-pre-start'),
        color: outcome?.color ?? AppColors.primaryBright,
        icon: outcome?.icon ?? Icons.checklist,
        title: l10n.preStartTitle,
        badges: [
          AccentBadge(
            label: outcome == null
                ? l10n.crewPreStartToDo
                : localizedOutcomeLabel(l10n, outcome),
            color: outcome?.color ?? AppColors.warning,
          ),
        ],
        trailing: outcome == null ? const Icon(Icons.chevron_right) : null,
        onTap: outcome == null ? () => _answer(check) : null,
      );
    },
  );
}
