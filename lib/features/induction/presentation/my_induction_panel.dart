import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/widgets/accent_card.dart';
import '../../../core/widgets/choice_list.dart';
import '../../../l10n/l10n.dart';
import '../../learning_videos/data/video_service.dart';
import '../data/induction_service.dart';
import '../domain/induction_models.dart';
import 'induction_content_panel.dart';
import 'induction_labels.dart';
import 'induction_register_panel.dart';

/// UPGRADE PHASE 3b — a Foreman's or Worker's OWN project induction: their
/// status on each project, the current content in both languages, and —
/// when they are invited to an open session — their own acknowledgement,
/// on their own account (P3-2). Nobody acknowledges for anyone else here.
/// A Foreman additionally sees the open sessions recorded with them as
/// the assisting Foreman (the `getForemanAssistedInductionSessions`
/// callable, loaded
/// from the server on entry and after each assisted acknowledgement) and
/// may help each invitee acknowledge on this device — the invitee signs
/// in with their own account; the Foreman cannot acknowledge for them,
/// or manage the session.
class MyInductionPanel extends StatefulWidget {
  const MyInductionPanel({
    super.key,
    required this.organizationId,
    required this.service,
    this.projectNames = const {},
    this.isForeman = false,
    this.currentUid = '',
    this.confirmer = const WorkerCredentialConfirmer(),
  });

  final String organizationId;
  final InductionService service;
  final Map<String, String> projectNames;

  /// Whether to show the assisted-sessions section (Foremen only).
  final bool isForeman;

  /// The signed-in person's uid, so their own invitee entry is not
  /// offered an assisted acknowledgement.
  final String currentUid;
  final WorkerCredentialConfirmer confirmer;

  @override
  State<MyInductionPanel> createState() => _MyInductionPanelState();
}

class _MyInductionPanelState extends State<MyInductionPanel> {
  late Future<List<MyProjectInduction>> _mine = _load();
  late Future<List<InductionSessionSummary>> _assisted = _loadAssisted();

  Future<List<MyProjectInduction>> _load() =>
      widget.service.getMine(organizationId: widget.organizationId);

  Future<List<InductionSessionSummary>> _loadAssisted() => widget.isForeman
      ? widget.service.getAssistedSessions(
          organizationId: widget.organizationId,
        )
      : Future.value(const []);

  void _reload() => setState(() {
    _mine = _load();
    _assisted = _loadAssisted();
  });

  @override
  void didUpdateWidget(MyInductionPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.organizationId != widget.organizationId ||
        oldWidget.isForeman != widget.isForeman) {
      _reload();
    }
  }

  Future<void> _assistedAck(
    InductionSessionSummary session,
    InductionSessionInvitee person,
  ) async {
    final done = await showDialog<bool>(
      context: context,
      builder: (_) => AssistedInductionDialog(
        organizationId: widget.organizationId,
        sessionId: session.sessionId,
        workerUid: person.uid,
        workerName: person.name,
        service: widget.service,
        confirmer: widget.confirmer,
      ),
    );
    if (done == true) _reload();
  }

  Widget _assistedSection() {
    final l10n = context.l10n;
    return FutureBuilder<List<InductionSessionSummary>>(
      future: _assisted,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                localizedInductionError(l10n, snapshot.error!),
                style: AppTextStyles.bodyMedium.copyWith(
                  color: AppColors.danger,
                ),
              ),
              TextButton.icon(
                onPressed: _reload,
                icon: const Icon(Icons.refresh),
                label: Text(l10n.commonRetry),
              ),
            ],
          );
        }
        final sessions = snapshot.data;
        if (sessions == null) {
          return const Padding(
            padding: EdgeInsets.all(AppSpacing.lg),
            child: Center(child: CircularProgressIndicator()),
          );
        }
        if (sessions.isEmpty) {
          return Text(l10n.indAssistingNone, style: AppTextStyles.bodyMedium);
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final s in sessions) ...[
              InductionOpenSessionCard(
                session: s,
                selfUid: widget.currentUid.isEmpty ? null : widget.currentUid,
                onAssisted: (p) => _assistedAck(s, p),
              ),
              const SizedBox(height: AppSpacing.sm),
            ],
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return FutureBuilder<List<MyProjectInduction>>(
      future: _mine,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                localizedInductionError(l10n, snapshot.error!),
                style: AppTextStyles.bodyMedium.copyWith(
                  color: AppColors.danger,
                ),
              ),
              TextButton.icon(
                onPressed: _reload,
                icon: const Icon(Icons.refresh),
                label: Text(l10n.commonRetry),
              ),
            ],
          );
        }
        final projects = snapshot.data;
        if (projects == null) {
          return const Padding(
            padding: EdgeInsets.all(AppSpacing.lg),
            child: Center(child: CircularProgressIndicator()),
          );
        }
        if (projects.isEmpty) {
          return Text(l10n.indNoProjects, style: AppTextStyles.bodyMedium);
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final p in projects) ...[
              _MyProjectCard(
                key: ValueKey('my-induction-${p.projectId}'),
                organizationId: widget.organizationId,
                project: p,
                name: widget.projectNames[p.projectId] ?? p.projectId,
                service: widget.service,
                onRecorded: _reload,
              ),
              const SizedBox(height: AppSpacing.sm),
            ],
            if (widget.isForeman) ...[
              Padding(
                padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                child: Text(
                  l10n.indAssistingTitle,
                  style: AppTextStyles.titleLarge,
                ),
              ),
              _assistedSection(),
              const SizedBox(height: AppSpacing.sm),
            ],
            Text(l10n.indSeparateNote, style: AppTextStyles.bodyMedium),
          ],
        );
      },
    );
  }
}

class _MyProjectCard extends StatefulWidget {
  const _MyProjectCard({
    super.key,
    required this.organizationId,
    required this.project,
    required this.name,
    required this.service,
    required this.onRecorded,
  });

  final String organizationId;
  final MyProjectInduction project;
  final String name;
  final InductionService service;
  final VoidCallback onRecorded;

  @override
  State<_MyProjectCard> createState() => _MyProjectCardState();
}

class _MyProjectCardState extends State<_MyProjectCard> {
  Set<String> _confirmed = {};
  InductionAckMethod? _method;
  bool _busy = false;
  String? _error;

  Future<void> _acknowledge() async {
    final l10n = context.l10n;
    final messenger = ScaffoldMessenger.of(context);
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.service.acknowledge(
        organizationId: widget.organizationId,
        sessionId: widget.project.openSessions.first,
        method: _method!,
      );
      messenger.showSnackBar(SnackBar(content: Text(l10n.indAcknowledged)));
      widget.onRecorded();
    } catch (e) {
      if (mounted) setState(() => _error = localizedInductionError(l10n, e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final p = widget.project;
    final status = p.status;
    final canAcknowledge =
        p.openSessions.isNotEmpty &&
        status != InductionStatus.inducted &&
        status != InductionStatus.notApplicable &&
        p.content != null;
    final ready =
        !_busy &&
        _method != null &&
        _confirmed.length == inductionStatementKeys.length;
    final message = switch (status) {
      InductionStatus.notApplicable => l10n.indRegisterNotStarted,
      InductionStatus.awaitingSignOff => l10n.indMyAwaiting,
      InductionStatus.inducted ||
      InductionStatus.grandfathered => l10n.indMyCleared,
      _ => l10n.indMyNotCleared,
    };
    return AccentCard(
      color: inductionStatusColor(status),
      icon: inductionStatusIcon(status),
      title: widget.name,
      badges: [
        AccentBadge(
          label: inductionStatusLabel(l10n, status),
          color: inductionStatusColor(status),
        ),
        if (p.currentVersionNumber != null)
          AccentBadge(
            label: l10n.indVersionTitle(p.currentVersionNumber!),
            color: AppColors.textSecondary,
          ),
      ],
      body: message,
      details: [
        if (!status.cleared && p.openSessions.isEmpty)
          AccentDetail(icon: Icons.support_agent, text: l10n.indMyNoSession),
      ],
      actions: [
        if (p.content != null)
          SizedBox(
            width: double.infinity,
            child: ExpansionTile(
              tilePadding: EdgeInsets.zero,
              title: Text(l10n.commonDetails),
              initiallyExpanded: canAcknowledge,
              children: [InductionContentView(content: p.content!)],
            ),
          ),
        if (canAcknowledge)
          SizedBox(
            width: double.infinity,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(l10n.indMyReadFirst, style: AppTextStyles.bodyLarge),
                const SizedBox(height: AppSpacing.xs),
                MultiChoiceList<String>(
                  key: const ValueKey('my-induction-statements'),
                  items: [
                    for (final k in inductionStatementKeys)
                      ChoiceItem(
                        value: k,
                        title: inductionStatementLabel(l10n, k),
                      ),
                  ],
                  selected: _confirmed,
                  onChanged: (v) => setState(() => _confirmed = v),
                ),
                const SizedBox(height: AppSpacing.sm),
                ChoiceList<InductionAckMethod>(
                  key: const ValueKey('my-induction-device'),
                  label: l10n.indDeviceQuestion,
                  items: [
                    ChoiceItem(
                      value: InductionAckMethod.ownDevice,
                      title: l10n.indDeviceOwn,
                      icon: Icons.phone_android,
                    ),
                    ChoiceItem(
                      value: InductionAckMethod.sharedDevice,
                      title: l10n.indDeviceShared,
                      icon: Icons.devices_other,
                    ),
                  ],
                  selected: _method,
                  onChanged: (v) => setState(() => _method = v),
                ),
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.only(top: AppSpacing.sm),
                    child: Text(
                      _error!,
                      style: AppTextStyles.bodyMedium.copyWith(
                        color: AppColors.danger,
                      ),
                    ),
                  ),
                const SizedBox(height: AppSpacing.sm),
                FilledButton.icon(
                  key: const ValueKey('my-induction-acknowledge'),
                  onPressed: ready ? _acknowledge : null,
                  icon: const Icon(Icons.verified),
                  label: Text(l10n.indAcknowledge),
                ),
              ],
            ),
          ),
      ],
    );
  }
}
