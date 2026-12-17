import 'package:flutter/material.dart';

import '../../../core/errors/app_exception.dart';
import '../../../core/services/firestore_service.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/widgets/accent_card.dart';
import '../../../core/widgets/choice_list.dart';
import '../../../core/widgets/feature_header.dart';
import '../../../core/widgets/mobile_title.dart';
import '../../../l10n/l10n.dart';
import '../../../l10n/safety_labels.dart';
import '../../authentication/domain/app_role.dart';
import '../../corrective_actions/data/corrective_action_repository.dart';
import '../../corrective_actions/domain/corrective_action.dart';
import '../../work_schedule/data/schedule_service.dart';
import '../data/stop_work_repository.dart';
import '../data/stop_work_service.dart';
import '../domain/stop_work_event.dart';
import 'stop_work_response.dart';
import 'stop_work_style.dart';

/// One stop of work, live: what stopped and why, what happened and whether
/// everyone is accounted for, the corrective actions that must be verified
/// first, and who authorised it to resume.
///
/// The Safety Officer, the Site Manager and the site's Foreman record what
/// happened, count people and link corrective actions; only the Safety Officer unlinks one or authorises
/// work to resume. A Worker reads it.
class StopWorkDetailScreen extends StatefulWidget {
  const StopWorkDetailScreen({
    super.key,
    required this.organizationId,
    required this.stopWorkId,
    required this.role,
    required this.uid,
    required this.repository,
    required this.service,
    this.correctiveActionRepository,
    this.scheduleService,
  });

  final String organizationId;
  final String stopWorkId;
  final AppRole role;

  /// The signed-in person, whose crew is counted.
  final String uid;
  final StopWorkRepository repository;
  final StopWorkService service;

  /// Injected in tests.
  final CorrectiveActionRepository? correctiveActionRepository;
  final ScheduleService? scheduleService;

  @override
  State<StopWorkDetailScreen> createState() => _StopWorkDetailScreenState();
}

class _StopWorkDetailScreenState extends State<StopWorkDetailScreen> {
  late final Stream<StopWorkEvent?> _event = widget.repository.watchById(
    widget.stopWorkId,
  );

  // Both start once the event's site is known.
  Stream<List<CorrectiveAction>>? _actions;
  Future<String?>? _activityName;
  bool _busy = false;
  String? _error;

  bool get _isOfficer => widget.role == AppRole.safetyOfficer;

  /// A Worker cannot read other people's corrective actions.
  bool get _seesActions =>
      _isOfficer ||
      widget.role == AppRole.siteManager ||
      widget.role == AppRole.foreman;

  Stream<List<CorrectiveAction>> _actionsFor(String siteId) => _actions ??=
      (widget.correctiveActionRepository ??
              CorrectiveActionRepository(
                firestoreService: FirestoreService(),
                organizationId: widget.organizationId,
              ))
          .watchForOrganization(siteIds: [siteId]);

  /// The stopped activity's name, or null when it cannot be found.
  Future<String?> _loadActivityName(String siteId, String itemId) async {
    try {
      final catalogue = await (widget.scheduleService ?? ScheduleService())
          .catalogue(widget.organizationId, siteId);
      for (final activity in catalogue.activities) {
        if (activity.activityItemId == itemId) return activity.name;
      }
    } on Object {
      // Shown as "One activity" instead.
    }
    return null;
  }

  Future<void> _run(Future<void> Function() action, {String? done}) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
      if (mounted && done != null) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(done)));
      }
    } on AppException catch (e) {
      if (mounted) setState(() => _error = localizedError(context.l10n, e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _recordResponse(StopWorkEvent event) async {
    final l10n = context.l10n;
    final emergency = await Navigator.of(context).push<StopWorkEmergency>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => StopWorkResponseForm(current: event.emergency),
      ),
    );
    if (emergency == null) return;
    await _run(
      () => widget.service.recordEmergency(
        organizationId: widget.organizationId,
        stopWorkId: widget.stopWorkId,
        emergency: emergency,
      ),
      done: l10n.stopWorkResponseSaved,
    );
  }

  String get _countLabel => widget.role == AppRole.foreman
      ? context.l10n.stopWorkCountMine
      : context.l10n.stopWorkCountWhole;

  Future<void> _count(String siteId) async {
    final l10n = context.l10n;
    final title = _countLabel;
    setState(() => _busy = true);
    final crew = await _crewSize(siteId);
    if (!mounted) return;
    setState(() => _busy = false);
    final count = await showDialog<StopWorkCount>(
      context: context,
      builder: (_) => StopWorkHeadcountDialog(title: title, expected: crew),
    );
    if (count == null) return;
    await _run(
      () => widget.service.recordHeadcount(
        organizationId: widget.organizationId,
        stopWorkId: widget.stopWorkId,
        expected: count.expected,
        accounted: count.accounted,
        note: count.note,
      ),
      done: l10n.stopWorkCountSaved,
    );
  }

  /// A Foreman's usual crew size, offered as a start. A headcount never
  /// waits long for it: the number can always be typed.
  Future<int?> _crewSize(String siteId) async {
    if (widget.role != AppRole.foreman) return null;
    try {
      final crews = await (widget.scheduleService ?? ScheduleService())
          .siteCrews(widget.organizationId, siteId)
          .timeout(const Duration(seconds: 3));
      return crews.crewOf(widget.uid).length;
    } on Object {
      return null;
    }
  }

  /// What still has to be recorded before work may resume, or null. The
  /// server also checks that every Foreman at work that day has counted.
  String? _missingRecord(StopWorkEvent event) {
    final l10n = context.l10n;
    final emergency = event.emergency;
    if (emergency == null) return l10n.stopWorkNeedResponse;
    if (emergency.danger &&
        (event.headcounts.isEmpty ||
            event.headcounts.any((count) => !count.complete))) {
      return l10n.stopWorkNeedCount;
    }
    return null;
  }

  Future<void> _link(List<CorrectiveAction> choices) async {
    final id = await Navigator.of(context).push<String>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => _PickActionScreen(choices: choices),
      ),
    );
    if (id == null) return;
    await _run(
      () => widget.service.linkAction(
        organizationId: widget.organizationId,
        stopWorkId: widget.stopWorkId,
        correctiveActionId: id,
      ),
    );
  }

  Future<void> _unlink(String correctiveActionId) async {
    final l10n = context.l10n;
    final reason = await showDialog<String>(
      context: context,
      builder: (_) => _NoteDialog(
        title: l10n.stopWorkUnlinkTitle,
        label: l10n.stopWorkReason,
        confirm: l10n.stopWorkUnlink,
        maxLength: 1000,
      ),
    );
    if (reason == null) return;
    await _run(
      () => widget.service.unlinkAction(
        organizationId: widget.organizationId,
        stopWorkId: widget.stopWorkId,
        correctiveActionId: correctiveActionId,
        reason: reason,
      ),
    );
  }

  Future<void> _resume() async {
    final l10n = context.l10n;
    final note = await showDialog<String>(
      context: context,
      builder: (_) => _NoteDialog(
        title: l10n.stopWorkResumeTitle,
        body: l10n.stopWorkResumeBody,
        label: l10n.stopWorkResumeNote,
        confirm: l10n.stopWorkResume,
        maxLength: 2000,
      ),
    );
    if (note == null) return;
    await _run(
      () => widget.service.authorizeResumption(
        organizationId: widget.organizationId,
        stopWorkId: widget.stopWorkId,
        note: note,
      ),
      done: l10n.stopWorkResumedDone,
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Scaffold(
      appBar: AppBar(title: MobileTitle(l10n.navStopWork)),
      body: StreamBuilder<StopWorkEvent?>(
        stream: _event,
        builder: (context, snapshot) {
          final event = snapshot.data;
          if (snapshot.hasError ||
              (event == null &&
                  snapshot.connectionState != ConnectionState.waiting)) {
            return Center(child: Text(l10n.stopWorkLoadFailed));
          }
          if (event == null) {
            return const Center(child: CircularProgressIndicator());
          }
          return _buildEvent(event);
        },
      ),
    );
  }

  Widget _buildEvent(StopWorkEvent event) {
    final l10n = context.l10n;
    final color = event.isStopped ? AppColors.stop : AppColors.go;
    final icon = event.isStopped ? Icons.front_hand : Icons.play_circle;
    final activity = event.baselineActivityItemId;
    final severity = event.severity;
    final caller = event.calledBy;
    final canAdd = _seesActions && event.isStopped && !_busy;
    // Not a lazy list: scrolling must never rebuild the streams below.
    return SingleChildScrollView(
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          FeatureHeader(
            title: event.siteName ?? l10n.commonSite,
            subtitle: event.isStopped ? l10n.stopWorkKeepStopped : null,
            icon: icon,
            color: color,
            chips: [
              if (event.emergencyKind case final kind?)
                FeatureChip(
                  icon: kind.icon,
                  label: '${l10n.sosTitle}: ${kind.label(l10n)}',
                ),
              FeatureChip(
                icon: icon,
                label: event.isStopped
                    ? l10n.stopWorkStatusStopped
                    : l10n.stopWorkStatusResumed,
              ),
              if (severity != null)
                FeatureChip(
                  icon: Icons.priority_high,
                  label: severity.label(l10n),
                ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          FutureBuilder<String?>(
            future: activity == null
                ? null
                : _activityName ??= _loadActivityName(event.siteId, activity),
            builder: (context, name) => AccentCard(
              color: AppColors.stop,
              icon: Icons.report,
              title: activity == null
                  ? l10n.stopWorkWholeSite
                  : name.data ?? l10n.stopWorkOneActivity,
              body: event.description,
              details: [
                if (event.location != null)
                  AccentDetail(icon: Icons.place, text: event.location!),
                if (event.recordedAt != null)
                  AccentDetail(
                    icon: Icons.schedule,
                    text: formatStopWorkTime(event.recordedAt!),
                  ),
                if (event.recordedByName != null)
                  AccentDetail(
                    icon: Icons.person,
                    text: l10n.stopWorkRecordedBy(event.recordedByName!),
                  ),
                if (event.calledByName != null && caller != null)
                  AccentDetail(
                    icon: Icons.record_voice_over,
                    text: l10n.stopWorkCalledBy(
                      event.calledByName!,
                      [
                        caller.label(l10n),
                        ?event.calledByOrganization,
                      ].join(', '),
                    ),
                  ),
              ],
            ),
          ),
          for (final other in event.alsoRaisedBy) ...[
            const SizedBox(height: AppSpacing.sm),
            AccentCard(
              color: AppColors.hazards,
              icon: Icons.campaign,
              title: l10n.sosAlsoRaised(other.name ?? ''),
              body: [?other.location, ?other.details].join(' - '),
              details: [
                if (other.at != null)
                  AccentDetail(
                    icon: Icons.schedule,
                    text: formatStopWorkTime(other.at!),
                  ),
              ],
            ),
          ],
          if (event.isFromIncident) ...[
            const SizedBox(height: AppSpacing.sm),
            Text(l10n.stopWorkFromIncident, style: AppTextStyles.bodyMedium),
          ],
          if (!event.isStopped) ...[
            const SizedBox(height: AppSpacing.md),
            AccentCard(
              color: AppColors.go,
              icon: Icons.verified,
              title: event.resumedByName == null
                  ? l10n.stopWorkStatusResumed
                  : l10n.stopWorkResumedBy(event.resumedByName!),
              body: event.resumptionNote,
              details: [
                if (event.resumedAt != null)
                  AccentDetail(
                    icon: Icons.schedule,
                    text: formatStopWorkTime(event.resumedAt!),
                  ),
              ],
            ),
          ],
          const SizedBox(height: AppSpacing.lg),
          FeatureSectionTitle(
            title: l10n.stopWorkWhatHappened,
            icon: Icons.emergency,
            color: AppColors.stop,
          ),
          const SizedBox(height: AppSpacing.sm),
          StopWorkResponseSection(
            event: event,
            onRecord: canAdd ? () => _recordResponse(event) : null,
            onCount: canAdd ? () => _count(event.siteId) : null,
            countLabel: _countLabel,
          ),
          const SizedBox(height: AppSpacing.lg),
          FeatureSectionTitle(
            title: l10n.stopWorkBeforeResuming,
            icon: Icons.build_circle,
            color: AppColors.correctiveActions,
            count: event.blockingActionIds.length,
          ),
          const SizedBox(height: AppSpacing.sm),
          if (_seesActions)
            StreamBuilder<List<CorrectiveAction>>(
              stream: _actionsFor(event.siteId),
              builder: (context, snapshot) => _buildActions(event, snapshot),
            )
          else
            Text(
              event.blockingActionIds.isEmpty
                  ? l10n.stopWorkNoActions
                  : l10n.stopWorkActionCount(event.blockingActionIds.length),
              style: AppTextStyles.bodyMedium,
            ),
          // Beside the buttons, where the person is looking.
          if (_error != null) ...[
            const SizedBox(height: AppSpacing.md),
            Text(
              _error!,
              style: AppTextStyles.bodyMedium.copyWith(color: AppColors.danger),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildActions(
    StopWorkEvent event,
    AsyncSnapshot<List<CorrectiveAction>> snapshot,
  ) {
    final l10n = context.l10n;
    final all = snapshot.data ?? const <CorrectiveAction>[];
    final byId = {for (final action in all) action.id: action};
    final linked = event.blockingActionIds;
    // An action that cannot be read counts as not completed.
    final allDone = linked.every((id) => byId[id]?.isCompleted ?? false);
    final missing = _missingRecord(event);
    final linkable = [
      for (final action in all)
        if (!action.isCompleted && !linked.contains(action.id)) action,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (linked.isEmpty)
          Text(l10n.stopWorkNoActions, style: AppTextStyles.bodyMedium),
        for (final id in linked)
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.sm),
            child: _linkedAction(event, id, byId[id]),
          ),
        if (event.isStopped) ...[
          const SizedBox(height: AppSpacing.sm),
          OutlinedButton.icon(
            onPressed: _busy || !snapshot.hasData
                ? null
                : () => _link(linkable),
            icon: const Icon(Icons.add_link),
            label: Text(l10n.stopWorkLinkAction),
          ),
          if (_isOfficer) ...[
            const SizedBox(height: AppSpacing.lg),
            for (final reason in [
              ?missing,
              if (!allDone) l10n.stopWorkResumeBlocked,
            ]) ...[
              Text(reason, style: AppTextStyles.bodyMedium),
              const SizedBox(height: AppSpacing.sm),
            ],
            FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.go,
                minimumSize: const Size.fromHeight(56),
              ),
              onPressed: _busy || !allDone || missing != null ? null : _resume,
              icon: const Icon(Icons.play_circle),
              label: Text(l10n.stopWorkResume),
            ),
          ],
        ],
      ],
    );
  }

  Widget _linkedAction(
    StopWorkEvent event,
    String id,
    CorrectiveAction? action,
  ) {
    final l10n = context.l10n;
    final done = action?.isCompleted ?? false;
    final color = done ? AppColors.go : AppColors.correctiveActions;
    return AccentCard(
      color: color,
      icon: done ? Icons.check_circle : Icons.build_circle,
      title: action?.title ?? l10n.navCorrectiveActions,
      badges: [
        if (action != null)
          AccentBadge(
            label: localizedCorrectiveActionStatus(l10n, action.status),
            color: color,
          ),
      ],
      body: action?.description,
      details: [
        if (action?.assignedToName case final name?)
          AccentDetail(icon: Icons.person, text: name),
      ],
      actions: [
        if (_isOfficer && event.isStopped)
          AccentButton(
            label: l10n.stopWorkUnlink,
            icon: Icons.link_off,
            color: AppColors.textSecondary,
            outlined: true,
            onPressed: _busy ? null : () => _unlink(id),
          ),
      ],
    );
  }
}

/// Picks one open corrective action at the stop's site.
class _PickActionScreen extends StatefulWidget {
  const _PickActionScreen({required this.choices});

  final List<CorrectiveAction> choices;

  @override
  State<_PickActionScreen> createState() => _PickActionScreenState();
}

class _PickActionScreenState extends State<_PickActionScreen> {
  String? _selected;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Scaffold(
      appBar: AppBar(title: Text(l10n.stopWorkLinkAction)),
      body: ListView(
        padding: const EdgeInsets.all(AppSpacing.md),
        children: [
          Text(
            widget.choices.isEmpty
                ? l10n.stopWorkNothingToLink
                : l10n.stopWorkLinkHint,
            style: AppTextStyles.bodyLarge,
          ),
          const SizedBox(height: AppSpacing.md),
          if (widget.choices.isNotEmpty) ...[
            ChoiceList<String>(
              items: [
                for (final action in widget.choices)
                  ChoiceItem(
                    value: action.id,
                    title: action.title,
                    subtitle: [
                      localizedCorrectiveActionStatus(l10n, action.status),
                      ?action.assignedToName,
                    ].join(' · '),
                  ),
              ],
              selected: _selected,
              onChanged: (id) => setState(() => _selected = id),
            ),
            const SizedBox(height: AppSpacing.md),
            FilledButton.icon(
              onPressed: _selected == null
                  ? null
                  : () => Navigator.of(context).pop(_selected),
              icon: const Icon(Icons.add_link),
              label: Text(l10n.stopWorkLinkAction),
            ),
          ],
        ],
      ),
    );
  }
}

/// Asks for a note that must be written; returns it, or null when cancelled.
class _NoteDialog extends StatefulWidget {
  const _NoteDialog({
    required this.title,
    required this.label,
    required this.confirm,
    required this.maxLength,
    this.body,
  });

  final String title;
  final String? body;
  final String label;
  final String confirm;
  final int maxLength;

  @override
  State<_NoteDialog> createState() => _NoteDialogState();
}

class _NoteDialogState extends State<_NoteDialog> {
  final _note = TextEditingController();

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.title),
    scrollable: true,
    content: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (widget.body != null) ...[
          Text(widget.body!),
          const SizedBox(height: AppSpacing.md),
        ],
        TextField(
          controller: _note,
          minLines: 2,
          maxLines: 5,
          maxLength: widget.maxLength,
          decoration: InputDecoration(labelText: widget.label),
          onChanged: (_) => setState(() {}),
        ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text(context.l10n.commonCancel),
      ),
      FilledButton(
        onPressed: _note.text.trim().isEmpty
            ? null
            : () => Navigator.pop(context, _note.text.trim()),
        child: Text(widget.confirm),
      ),
    ],
  );
}
