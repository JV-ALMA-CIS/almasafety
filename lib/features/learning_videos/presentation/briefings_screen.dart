import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../../core/errors/app_exception.dart';
import '../../../core/services/firestore_service.dart';
import '../../../core/services/session_controller.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/widgets/accent_card.dart';
import '../../../core/widgets/choice_list.dart';
import '../../../core/widgets/feature_header.dart';
import '../../../routing/app_routes.dart';
import '../../authentication/domain/app_role.dart';
import '../../authentication/domain/membership.dart';
import '../../organizations/data/site_repository.dart';
import '../../organizations/domain/site.dart';
import '../../work_schedule/data/safety_review_service.dart';
import '../data/video_service.dart';
import '../domain/video_models.dart';
import 'learning_compliance_panel.dart';
import 'learning_player_screen.dart';

/// R4 — briefings before work.
///
///  - Worker / Foreman: "My briefings" — each R3 briefing requirement, the
///    approved video to watch (English or Kiswahili) and acknowledge, or an
///    in-person briefing awaiting their own acknowledgement.
///  - Foreman: also "My crew" — who still needs which briefing at their
///    site, Foreman-assisted viewing (the worker confirms with their own
///    sign-in), and an in-person briefing while no video exists yet.
///  - Site Manager / Safety Officer: the crew view of any site (the Safety
///    Officer may also record an in-person briefing).
///  - The system-only Admin has no access (the route refuses it).
///
/// Every status comes from the server; a briefing met in person is never
/// shown as a watched video, and outstanding ones keep the work blocked.
class BriefingsScreen extends StatefulWidget {
  const BriefingsScreen({
    super.key,
    this.service,
    this.siteRepository,
    this.reviewService,
    this.focusRequirementId,
  });

  final VideoService? service;

  /// The briefing a notification was about (`/briefings?requirement=`):
  /// highlighted and scrolled into view. Opening it records nothing — only
  /// watching and the worker's own acknowledgement satisfy a briefing.
  final String? focusRequirementId;
  final SiteRepository? siteRepository;

  /// P1 review client for raising content findings (injected in tests).
  final SafetyReviewService? reviewService;

  @override
  State<BriefingsScreen> createState() => _BriefingsScreenState();
}

class _BriefingsScreenState extends State<BriefingsScreen> {
  late final VideoService _service = widget.service ?? VideoService();
  Future<({List<BriefingItem> briefings, List<LearningConcern> concerns})>?
  _mine;
  String? _siteId;
  Future<CrewBriefings>? _crew;
  final GlobalKey _focusKey = GlobalKey(debugLabel: 'focused-briefing');
  bool _focusScrolled = false;

  void _scrollToFocus() {
    if (_focusScrolled) return;
    _focusScrolled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final target = _focusKey.currentContext;
      if (target != null && target.mounted) {
        Scrollable.ensureVisible(
          target,
          duration: const Duration(milliseconds: 300),
          alignment: 0.1,
        );
      }
    });
  }

  void _reload(String org, {required bool learner}) {
    if (learner) _mine = _service.myBriefings(org);
    final site = _siteId;
    _crew = site == null ? null : _service.crewBriefings(org, site);
  }

  void _toast(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  @override
  Widget build(BuildContext context) {
    final session = context.watch<SessionController>();
    final org = session.activeOrganizationId;
    final membership = session.activeMembership;
    if (session.profile?.isPlatformAdministrator == true ||
        org == null ||
        membership == null ||
        membership.status != MembershipStatus.active) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(AppSpacing.lg),
          child: Text(
            'Briefings are for site crews and their supervisors. They are '
            'not part of the system administration role.',
            style: AppTextStyles.bodyMedium,
            textAlign: TextAlign.center,
          ),
        ),
      );
    }
    final role = membership.role;
    final learner = role == AppRole.foreman || role == AppRole.worker;
    final crewView = role != AppRole.worker;
    if (learner && _mine == null) _reload(org, learner: true);
    final repository =
        widget.siteRepository ??
        SiteRepository(
          firestoreService: FirestoreService(),
          organizationId: org,
        );

    return RefreshIndicator(
      onRefresh: () async => setState(() => _reload(org, learner: learner)),
      child: ListView(
        padding: const EdgeInsets.all(AppSpacing.md),
        children: [
          FeatureHeader(
            title: 'Briefings',
            subtitle: learner
                ? 'Watch and acknowledge before you start work'
                : 'Who still needs which briefing, by site',
            icon: Icons.play_lesson,
            color: AppColors.videos,
          ),
          const SizedBox(height: AppSpacing.sm),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () => context.go(AppRoutes.learningConcerns),
              icon: const Icon(Icons.forum_outlined),
              label: const Text('Questions and concerns'),
            ),
          ),
          if (learner) ..._mySection(org),
          // R4 (Area E): cross-site compliance for oversight roles.
          if (role == AppRole.safetyOfficer || role == AppRole.siteManager) ...[
            const SizedBox(height: AppSpacing.md),
            LearningCompliancePanel(
              key: ValueKey('compliance-$org'),
              organizationId: org,
              service: _service,
              reviewService: widget.reviewService,
            ),
          ],
          if (crewView)
            ..._crewSection(
              org,
              role == AppRole.foreman
                  ? repository.watchByIds(membership.siteIds)
                  : repository.watchAll(),
              learner: learner,
            ),
        ],
      ),
    );
  }

  List<Widget> _mySection(String org) => [
    const SizedBox(height: AppSpacing.sm),
    const Text('My briefings', style: AppTextStyles.titleLarge),
    const SizedBox(height: AppSpacing.sm),
    FutureBuilder(
      future: _mine,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          final e = snapshot.error;
          return Text(
            e is AppException ? e.message : 'Could not load your briefings.',
          );
        }
        final data = snapshot.data;
        if (data == null) return const LinearProgressIndicator();
        final items = data.briefings;
        if (items.isEmpty) {
          return const Text(
            'No briefings needed right now.',
            style: AppTextStyles.bodyMedium,
          );
        }
        // R4: clear states, in this order. Superseded and reassigned
        // learning is kept for the record and never blocks work.
        const groups = [
          ('outstanding', 'To do now'),
          ('completed', 'Done'),
          ('reassigned', 'No longer assigned'),
          ('superseded', 'Replaced by an updated Safety Plan'),
        ];
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (state, title) in groups)
              if (items.any((i) => i.learningState == state)) ...[
                Padding(
                  padding: const EdgeInsets.only(bottom: AppSpacing.xs),
                  child: Text(
                    '$title (${items.where((i) => i.learningState == state).length})',
                    style: AppTextStyles.label,
                  ),
                ),
                for (final item in items.where((i) => i.learningState == state))
                  _myCard(org, item),
              ],
          ],
        );
      },
    ),
  ];

  Widget _myCard(String org, BriefingItem item) {
    final video = item.video;
    final canWatch =
        video != null &&
        (item.outstanding ||
            (item.completed && item.videoFollowUp == 'videoAvailable'));
    final focused = item.requirementId == widget.focusRequirementId;
    if (focused) _scrollToFocus();
    final card = AccentCard(
      color: item.outstanding
          ? AppColors.stop
          : item.completed
          ? AppColors.success
          : AppColors.textSecondary,
      icon: item.outstanding
          ? Icons.block
          : item.completed
          ? Icons.verified
          : Icons.history,
      title: item.activityName,
      dimmed: !item.outstanding && item.videoFollowUp != 'videoAvailable',
      badges: [
        AccentBadge(
          label: item.statusLabel,
          color: item.outstanding
              ? AppColors.stop
              : item.completed
              ? AppColors.success
              : AppColors.textSecondary,
        ),
      ],
      details: [
        AccentDetail(icon: Icons.location_city, text: item.siteName),
        AccentDetail(icon: Icons.info_outline, text: item.reasonLabel),
        if (item.outstanding && video == null && item.pendingBriefings.isEmpty)
          const AccentDetail(
            icon: Icons.hourglass_top,
            text:
                'The video is still being prepared. Your Foreman or the '
                'Safety Officer can brief you in person.',
          ),
      ],
      actions: [
        if (canWatch)
          ElevatedButton.icon(
            onPressed: () => _open(org, item),
            icon: const Icon(Icons.play_arrow),
            label: Text(
              item.outstanding ? 'Watch and acknowledge' : 'Watch the video',
            ),
          ),
        for (final briefing in item.pendingBriefings)
          ElevatedButton.icon(
            onPressed: () => _open(org, item, briefing: briefing),
            icon: const Icon(Icons.record_voice_over),
            label: const Text('Acknowledge in-person briefing'),
          ),
      ],
    );
    return Padding(
      key: focused ? _focusKey : null,
      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
      child: focused
          ? DecoratedBox(
              key: const ValueKey('focused-briefing'),
              decoration: BoxDecoration(
                border: Border.all(color: AppColors.warning, width: 3),
                borderRadius: BorderRadius.circular(14),
              ),
              child: card,
            )
          : card,
    );
  }

  Future<void> _open(
    String org,
    BriefingItem item, {
    PendingAlternativeBriefing? briefing,
    LearnerMode mode = LearnerMode.self,
    String? workerName,
  }) async {
    final done = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => LearningPlayerScreen(
          organizationId: org,
          item: item,
          alternativeBriefing: briefing,
          mode: mode,
          workerUid: mode == LearnerMode.assisted ? item.workerUid : null,
          workerName: workerName,
          service: _service,
        ),
      ),
    );
    if (done == true && mounted) {
      final session = context.read<SessionController>();
      final role = session.activeMembership?.role;
      setState(
        () => _reload(
          org,
          learner: role == AppRole.foreman || role == AppRole.worker,
        ),
      );
    }
  }

  List<Widget> _crewSection(
    String org,
    Stream<List<Site>> sites, {
    required bool learner,
  }) => [
    const SizedBox(height: AppSpacing.lg),
    Text(
      learner ? 'My crew' : 'Crew briefings',
      style: AppTextStyles.titleLarge,
    ),
    const SizedBox(height: AppSpacing.sm),
    StreamBuilder<List<Site>>(
      stream: sites,
      builder: (context, snapshot) {
        final list = snapshot.data ?? const <Site>[];
        if (_siteId == null && list.length == 1) {
          // Selected after this frame: the crew list above was already
          // laid out for "no site".
          final only = list.single.id;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted || _siteId != null) return;
            setState(() {
              _siteId = only;
              _crew = _service.crewBriefings(org, only);
            });
          });
        }
        return ChoiceList<String>(
          label: 'Site',
          items: [for (final s in list) ChoiceItem(value: s.id, title: s.name)],
          selected: _siteId,
          onChanged: (v) => setState(() {
            _siteId = v;
            _crew = v == null ? null : _service.crewBriefings(org, v);
          }),
        );
      },
    ),
    if (_crew != null)
      FutureBuilder<CrewBriefings>(
        future: _crew,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            final e = snapshot.error;
            return Text(
              e is AppException ? e.message : 'Could not load the crew.',
            );
          }
          final crew = snapshot.data;
          if (crew == null) return const LinearProgressIndicator();
          return _crewList(org, crew);
        },
      ),
  ];

  Widget _crewList(String org, CrewBriefings crew) {
    final byActivity = <String, List<BriefingItem>>{};
    for (final b in crew.briefings.where((b) => b.onCurrentBaseline)) {
      byActivity.putIfAbsent(b.activityItemId, () => []).add(b);
    }
    if (byActivity.isEmpty) {
      return const Text(
        'No briefings at this site under the current Safety Plan.',
        style: AppTextStyles.bodyMedium,
      );
    }
    final me = context.read<SessionController>().profile?.uid;
    return Column(
      children: [
        for (final entry in byActivity.entries)
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.sm),
            child: _activityCard(org, crew, entry.value, me),
          ),
      ],
    );
  }

  Widget _activityCard(
    String org,
    CrewBriefings crew,
    List<BriefingItem> items,
    String? me,
  ) {
    final outstanding = items.where((i) => i.outstanding).toList();
    final first = items.first;
    final canBrief =
        crew.canRecordAlternative &&
        first.alternativeBriefingAllowed &&
        outstanding.any((i) => i.workerUid != me);
    return AccentCard(
      color: outstanding.isEmpty ? AppColors.success : AppColors.warning,
      icon: Icons.engineering,
      title: first.activityName,
      badges: [
        AccentBadge(
          label: outstanding.isEmpty
              ? 'Everyone briefed'
              : '${outstanding.length} still to be briefed',
          color: outstanding.isEmpty ? AppColors.success : AppColors.stop,
        ),
        AccentBadge(
          label: first.video == null
              ? 'No approved video yet'
              : 'Approved video v${first.video!.versionNumber}',
          color: first.video == null ? AppColors.warning : AppColors.videos,
        ),
      ],
      details: [
        for (final item in items)
          AccentDetail(
            icon: item.outstanding ? Icons.block : Icons.check_circle,
            text: '${crew.nameOf(item.workerUid)} — ${item.statusLabel}',
          ),
      ],
      actions: [
        if (canBrief)
          ElevatedButton.icon(
            onPressed: () => _recordBriefing(org, crew, outstanding, me),
            icon: const Icon(Icons.record_voice_over),
            label: const Text('Record in-person briefing'),
          ),
        if (crew.canAssist)
          for (final item in outstanding.where((i) => i.workerUid != me)) ...[
            if (item.video != null)
              TextButton.icon(
                onPressed: () => _open(
                  org,
                  item,
                  mode: LearnerMode.assisted,
                  workerName: crew.nameOf(item.workerUid),
                ),
                icon: const Icon(Icons.phone_android),
                label: Text('Assisted viewing: ${crew.nameOf(item.workerUid)}'),
              ),
            for (final briefing in item.pendingBriefings)
              TextButton.icon(
                onPressed: () => _open(
                  org,
                  item,
                  briefing: briefing,
                  mode: LearnerMode.assisted,
                  workerName: crew.nameOf(item.workerUid),
                ),
                icon: const Icon(Icons.how_to_reg),
                label: Text(
                  'Assisted acknowledgement: ${crew.nameOf(item.workerUid)}',
                ),
              ),
          ],
      ],
    );
  }

  Future<void> _recordBriefing(
    String org,
    CrewBriefings crew,
    List<BriefingItem> outstanding,
    String? me,
  ) async {
    final eligible = outstanding.where((i) => i.workerUid != me).toList();
    final chosen = await showDialog<Set<String>>(
      context: context,
      builder: (_) => _BriefingDialog(
        people: {
          for (final i in eligible) i.workerUid: crew.nameOf(i.workerUid),
        },
      ),
    );
    if (chosen == null || chosen.isEmpty) return;
    try {
      await _service.recordAlternativeBriefing(
        organizationId: org,
        siteId: crew.siteId,
        activityItemId: eligible.first.activityItemId,
        workerUids: chosen.toList(),
        deliveredAt: DateTime.now(),
      );
      if (!mounted) return;
      _toast(
        'Briefing recorded. Each person must now acknowledge it themselves.',
      );
      setState(() => _crew = _service.crewBriefings(org, crew.siteId));
    } on AppException catch (e) {
      if (mounted) _toast(e.message);
    }
  }
}

class _BriefingDialog extends StatefulWidget {
  const _BriefingDialog({required this.people});
  final Map<String, String> people;

  @override
  State<_BriefingDialog> createState() => _BriefingDialogState();
}

class _BriefingDialogState extends State<_BriefingDialog> {
  Set<String> _chosen = {};

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Record in-person briefing'),
    content: SizedBox(
      width: 480,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'For people who have not watched the video (or while it is still '
              'being prepared). You briefed them face to face on the '
              "activity's approved hazards and controls. Each must still "
              'acknowledge it themselves; no video is marked as watched and '
              'the video stays due. It does not lift any other block on the '
              'work.',
              style: AppTextStyles.bodyMedium,
            ),
            const SizedBox(height: AppSpacing.md),
            MultiChoiceList<String>(
              label: 'Who was briefed',
              items: [
                for (final e in widget.people.entries)
                  ChoiceItem(value: e.key, title: e.value),
              ],
              selected: _chosen,
              onChanged: (v) => setState(() => _chosen = v),
            ),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('Cancel'),
      ),
      ElevatedButton(
        onPressed: _chosen.isEmpty
            ? null
            : () => Navigator.of(context).pop(_chosen),
        child: const Text('Record'),
      ),
    ],
  );
}
