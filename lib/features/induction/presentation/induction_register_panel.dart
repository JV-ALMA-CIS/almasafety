import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher_string.dart';

import '../../../core/errors/app_exception.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/widgets/accent_card.dart';
import '../../../core/widgets/choice_list.dart';
import '../../../l10n/l10n.dart';
import '../../authentication/domain/app_role.dart';
import '../../learning_videos/data/video_service.dart';
import '../data/induction_service.dart';
import '../domain/induction_models.dart';
import 'induction_labels.dart';

/// UPGRADE PHASE 3b — a project's induction REGISTER for the Site Manager
/// and Safety Officer, pre-filled from the project's people (no typing of
/// names or numbers). Choose people, then:
///  - start an induction session (Site Manager or Safety Officer), with an
///    optional assisting Foreman;
///  - sign off people Awaiting sign-off, by name (Site Manager only, P3-9).
/// The register load also carries the project's OPEN sessions from the
/// server, so they are shown on every entry or revisit and refreshed
/// after starting, closing or an assisted acknowledgement — never from
/// screen-local state. In an open session started here, each invitee
/// acknowledges for themselves — on their own phone, or on this device by
/// signing in with their OWN account (assisted). Nobody acknowledges for
/// anyone else.
class InductionRegisterPanel extends StatefulWidget {
  const InductionRegisterPanel({
    super.key,
    required this.organizationId,
    required this.projectId,
    required this.role,
    required this.service,
    this.confirmer = const WorkerCredentialConfirmer(),
  });

  final String organizationId;
  final String projectId;
  final AppRole role;
  final InductionService service;
  final WorkerCredentialConfirmer confirmer;

  @override
  State<InductionRegisterPanel> createState() => _InductionRegisterPanelState();
}

class _InductionRegisterPanelState extends State<InductionRegisterPanel> {
  late Future<InductionRegister> _register = _load();
  Set<String> _selected = {};
  bool _busy = false;

  bool get _isManager => widget.role == AppRole.siteManager;

  @override
  void didUpdateWidget(InductionRegisterPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.organizationId != widget.organizationId ||
        oldWidget.projectId != widget.projectId) {
      _reload();
    }
  }

  Future<InductionRegister> _load() => widget.service.getRegister(
    organizationId: widget.organizationId,
    projectId: widget.projectId,
  );

  void _reload() => setState(() {
    _register = _load();
    _selected = {};
  });

  void _toast(String message) => ScaffoldMessenger.of(
    context,
  ).showSnackBar(SnackBar(content: Text(message)));

  Future<void> _startSession(InductionRegister register) async {
    final l10n = context.l10n;
    final people = register.people
        .where((p) => _selected.contains(p.uid))
        .toList();
    final foremen = register.people
        .where((p) => p.isForeman && !_selected.contains(p.uid))
        .toList();
    String? assisting;
    if (foremen.isNotEmpty) {
      final picked = await showDialog<({String? uid})>(
        context: context,
        builder: (_) => _AssistantDialog(foremen: foremen),
      );
      if (picked == null) return;
      assisting = picked.uid;
    }
    setState(() => _busy = true);
    try {
      await widget.service.startSession(
        organizationId: widget.organizationId,
        projectId: widget.projectId,
        workerUids: people.map((p) => p.uid).toList(),
        assistingForemanUid: assisting,
      );
      _toast(l10n.indDone);
      // The reload brings the new open session back from the server.
      _reload();
    } catch (e) {
      _toast(localizedInductionError(l10n, e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _signOff(InductionRegister register) async {
    final l10n = context.l10n;
    final uids = _selected.toList();
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.indSignOff),
        content: Text(l10n.indSignOffConfirm(uids.length)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(l10n.actionCancel),
          ),
          FilledButton(
            key: const ValueKey('induction-sign-off-confirm'),
            onPressed: () => Navigator.pop(context, true),
            child: Text(l10n.indSignOff),
          ),
        ],
      ),
    );
    if (ok != true) return;
    setState(() => _busy = true);
    try {
      await widget.service.signOff(
        organizationId: widget.organizationId,
        projectId: widget.projectId,
        workerUids: uids,
      );
      _toast(l10n.indDone);
      _reload();
    } catch (e) {
      _toast(localizedInductionError(l10n, e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _assisted(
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
    // Reload so the acknowledgement state comes from the server.
    if (done == true) _reload();
  }

  Future<void> _close(InductionSessionSummary session) async {
    final l10n = context.l10n;
    try {
      await widget.service.closeSession(
        organizationId: widget.organizationId,
        sessionId: session.sessionId,
      );
      _toast(l10n.indDone);
      // Reload so the closed session disappears from the server list.
      _reload();
    } catch (e) {
      _toast(localizedInductionError(l10n, e));
    }
  }

  /// Opens one attached evidence document (the project's legal record:
  /// Safety Plan, discussion record, signed forms) in the browser.
  Future<void> _openEvidence(InductionEvidence evidence) async {
    final l10n = context.l10n;
    try {
      final url = await widget.service.evidenceDownloadUrl(evidence.path);
      if (!mounted) return;
      if (!await launchUrlString(url)) {
        _toast(l10n.indEvidenceOpenFailed);
      }
    } catch (e) {
      if (mounted) _toast(localizedInductionError(l10n, e));
    }
  }

  /// Attaches evidence files (the project's Safety Plan, the record
  /// of what was discussed, signed acknowledgement/consent forms)
  /// to a session — the project's own record if an injury is
  /// disputed later. Open and closed sessions both accept them.
  Future<void> _addEvidence(InductionSessionSummary session) async {
    final l10n = context.l10n;
    final picked = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['pdf', 'jpg', 'jpeg', 'png'],
      allowMultiple: true,
      withData: true,
    );
    if (picked == null || picked.files.isEmpty || !mounted) return;
    const types = {
      'pdf': 'application/pdf',
      'jpg': 'image/jpeg',
      'jpeg': 'image/jpeg',
      'png': 'image/png',
    };
    final files = [
      for (final f in picked.files)
        if (f.bytes != null && f.name.isNotEmpty)
          (
            name: f.name,
            bytes: f.bytes!,
            contentType: types[f.extension?.toLowerCase()] ?? 'application/pdf',
          ),
    ];
    if (files.isEmpty) return;
    var kind = 'other';
    final chosen = await showDialog<String>(
      context: context,
      builder: (_) => _EvidenceKindDialog(),
    );
    if (chosen == null || !mounted) return;
    kind = chosen;
    setState(() => _busy = true);
    try {
      final uploaded = <InductionEvidence>[];
      for (final f in files) {
        uploaded.add(
          await widget.service.uploadEvidenceFile(
            organizationId: widget.organizationId,
            sessionId: session.sessionId,
            fileName: f.name,
            bytes: f.bytes,
            contentType: f.contentType,
            kind: kind,
          ),
        );
      }
      await widget.service.attachEvidence(
        organizationId: widget.organizationId,
        sessionId: session.sessionId,
        files: uploaded,
      );
      _toast(l10n.indEvidenceAdded(uploaded.length));
      _reload();
    } catch (e) {
      _toast(localizedInductionError(l10n, e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return FutureBuilder<InductionRegister>(
      future: _register,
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
        final register = snapshot.data;
        if (register == null) {
          return const Padding(
            padding: EdgeInsets.all(AppSpacing.lg),
            child: Center(child: CircularProgressIndicator()),
          );
        }
        final chosen = register.people
            .where((p) => _selected.contains(p.uid))
            .toList();
        final allAwaiting =
            chosen.isNotEmpty &&
            chosen.every((p) => p.status == InductionStatus.awaitingSignOff);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final s in register.openSessions) ...[
              InductionOpenSessionCard(
                session: s,
                onAssisted: (p) => _assisted(s, p),
                onClose: () => _close(s),
                onAddEvidence: _busy ? null : () => _addEvidence(s),
                onOpenEvidence: _openEvidence,
              ),
              const SizedBox(height: AppSpacing.sm),
            ],
            if (register.pastSessions.isNotEmpty) ...[
              Text(l10n.indPastSessions, style: AppTextStyles.titleLarge),
              const SizedBox(height: AppSpacing.sm),
              for (final s in register.pastSessions) ...[
                InductionOpenSessionCard(
                  session: s,
                  onAddEvidence: _busy ? null : () => _addEvidence(s),
                  onOpenEvidence: _openEvidence,
                ),
                const SizedBox(height: AppSpacing.sm),
              ],
            ],
            if (!register.applies)
              Text(l10n.indRegisterNotStarted, style: AppTextStyles.bodyMedium),
            if (register.people.isEmpty)
              Text(l10n.indRegisterEmpty, style: AppTextStyles.bodyMedium)
            else ...[
              Wrap(
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.xs,
                children: [
                  for (final s in InductionStatus.values)
                    if (register.count(s) > 0)
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          InductionStatusPill(status: s),
                          const SizedBox(width: 4),
                          Text(
                            '${register.count(s)}',
                            style: AppTextStyles.label,
                          ),
                        ],
                      ),
                ],
              ),
              const SizedBox(height: AppSpacing.sm),
              MultiChoiceList<String>(
                key: const ValueKey('induction-register-people'),
                label: l10n.indChoosePeople,
                items: [
                  for (final p in register.people)
                    ChoiceItem(
                      value: p.uid,
                      title: p.name.isEmpty ? p.uid : p.name,
                      subtitle: [
                        p.isForeman ? l10n.roleForeman : l10n.roleWorker,
                        ?p.phone,
                      ].join(' · '),
                      badge: inductionStatusLabel(l10n, p.status),
                      color: inductionStatusColor(p.status),
                      icon: inductionStatusIcon(p.status),
                    ),
                ],
                selected: _selected,
                onChanged: (v) => setState(() => _selected = v),
              ),
              const SizedBox(height: AppSpacing.sm),
              Wrap(
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.sm,
                children: [
                  AccentButton(
                    key: const ValueKey('induction-start-session'),
                    label: l10n.indStartSession,
                    icon: Icons.groups,
                    color: AppColors.learning,
                    onPressed: _busy || chosen.isEmpty || !register.applies
                        ? null
                        : () => _startSession(register),
                  ),
                  if (_isManager)
                    AccentButton(
                      key: const ValueKey('induction-sign-off'),
                      label: l10n.indSignOff,
                      icon: Icons.how_to_reg,
                      color: AppColors.correctiveActions,
                      outlined: true,
                      onPressed: _busy || !allAwaiting
                          ? null
                          : () => _signOff(register),
                    ),
                ],
              ),
              if (_isManager && chosen.isNotEmpty && !allAwaiting)
                Padding(
                  padding: const EdgeInsets.only(top: AppSpacing.xs),
                  child: Text(
                    l10n.indSignOffOnlyAwaiting,
                    style: AppTextStyles.bodyMedium,
                  ),
                ),
            ],
          ],
        );
      },
    );
  }
}

/// One OPEN induction session from the server, shared by the register
/// (Site Manager / Safety Officer, with a Close action) and a Foreman's
/// assisted-sessions list (no Close). Each invitee acknowledges for
/// themselves: acknowledged invitees show a tick; the rest offer the
/// assisted sign-in (never for [selfUid], whose own acknowledgement lives
/// on their own card).
class InductionOpenSessionCard extends StatelessWidget {
  const InductionOpenSessionCard({
    super.key,
    required this.session,
    this.onAssisted,
    this.onClose,
    this.onAddEvidence,
    this.onOpenEvidence,
    this.selfUid,
  });

  final InductionSessionSummary session;
  final ValueChanged<InductionSessionInvitee>? onAssisted;
  final VoidCallback? onClose;

  /// Attach evidence files to this session (conductors only).
  final VoidCallback? onAddEvidence;

  /// Open one attached evidence document, when the host provides it.
  final ValueChanged<InductionEvidence>? onOpenEvidence;
  final String? selfUid;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return AccentCard(
      color: AppColors.learning,
      icon: Icons.groups,
      title: l10n.indSessionOpen(session.invitees.length),
      body: l10n.indSessionHint,
      details: [
        AccentDetail(icon: Icons.handshake, text: l10n.indForemanNoAck),
        for (final e in session.evidence)
          AccentDetail(
            icon: Icons.attach_file,
            text: '${inductionEvidenceKindLabel(l10n, e.kind)}: ${e.fileName}',
          ),
      ],
      actions: [
        for (final p in session.invitees)
          if (p.acknowledged)
            Chip(
              avatar: const Icon(Icons.verified, color: AppColors.go),
              label: Text(
                '${p.name.isEmpty ? p.uid : p.name} · '
                '${l10n.indAcknowledgedHere}',
              ),
            )
          else if (p.uid != selfUid && onAssisted != null)
            AccentButton(
              key: ValueKey('induction-ack-here-${p.uid}'),
              label: '${p.name.isEmpty ? p.uid : p.name} · ${l10n.indAckHere}',
              icon: Icons.login,
              color: AppColors.meetings,
              outlined: true,
              onPressed: () => onAssisted!(p),
            ),
        if (onAddEvidence != null)
          AccentButton(
            key: ValueKey('induction-evidence-${session.sessionId}'),
            label: l10n.indAddEvidence,
            icon: Icons.upload_file,
            color: AppColors.projects,
            outlined: true,
            onPressed: onAddEvidence,
          ),
        if (onOpenEvidence != null)
          for (final e in session.evidence)
            AccentButton(
              key: ValueKey('induction-evidence-open-${e.path}'),
              label: '${l10n.indEvidenceOpen}: ${e.fileName}',
              icon: Icons.open_in_new,
              color: AppColors.learning,
              outlined: true,
              onPressed: () => onOpenEvidence!(e),
            ),
        if (onClose != null)
          AccentButton(
            key: ValueKey('induction-close-${session.sessionId}'),
            label: l10n.indCloseSession,
            icon: Icons.lock,
            color: AppColors.textSecondary,
            outlined: true,
            onPressed: onClose,
          ),
      ],
    );
  }
}

class _AssistantDialog extends StatefulWidget {
  const _AssistantDialog({required this.foremen});

  final List<RegisterPerson> foremen;

  @override
  State<_AssistantDialog> createState() => _AssistantDialogState();
}

class _AssistantDialogState extends State<_AssistantDialog> {
  String? _uid;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return AlertDialog(
      title: Text(l10n.indStartSession),
      content: SingleChildScrollView(
        child: ChoiceList<String>(
          label: l10n.indAssistingForeman,
          noneLabel: l10n.indNoAssistant,
          items: [
            for (final f in widget.foremen)
              ChoiceItem(value: f.uid, title: f.name.isEmpty ? f.uid : f.name),
          ],
          selected: _uid,
          onChanged: (v) => setState(() => _uid = v),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(l10n.actionCancel),
        ),
        FilledButton(
          key: const ValueKey('induction-session-confirm'),
          onPressed: () => Navigator.pop(context, (uid: _uid)),
          child: Text(l10n.indStartSession),
        ),
      ],
    );
  }
}

/// Human label for an evidence kind stored on a session.
String inductionEvidenceKindLabel(AppLocalizations l10n, String kind) =>
    switch (kind) {
      'safetyPlan' => l10n.indEvidenceSafetyPlan,
      'discussionRecord' => l10n.indEvidenceDiscussion,
      'acknowledgementForm' => l10n.indEvidenceAcknowledgementForm,
      'consentForm' => l10n.indEvidenceConsentForm,
      _ => l10n.indEvidenceOther,
    };

/// The evidence kinds offered when attaching files to a session.
const inductionEvidenceKinds = [
  'safetyPlan',
  'discussionRecord',
  'acknowledgementForm',
  'consentForm',
  'other',
];

class _EvidenceKindDialog extends StatefulWidget {
  @override
  State<_EvidenceKindDialog> createState() => _EvidenceKindDialogState();
}

class _EvidenceKindDialogState extends State<_EvidenceKindDialog> {
  String _kind = 'other';

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return AlertDialog(
      title: Text(l10n.indAddEvidence),
      content: ChoiceList<String>(
        allowDeselect: false,
        items: [
          for (final k in inductionEvidenceKinds)
            ChoiceItem(value: k, title: inductionEvidenceKindLabel(l10n, k)),
        ],
        selected: _kind,
        onChanged: (v) => setState(() => _kind = v ?? 'other'),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(l10n.actionCancel),
        ),
        FilledButton(
          key: const ValueKey('induction-evidence-confirm'),
          onPressed: () => Navigator.pop(context, _kind),
          child: Text(l10n.indAddEvidence),
        ),
      ],
    );
  }
}

/// ASSISTED acknowledgement on the conductor's device: the person reads the
/// statements, confirms each, and signs in HERE with their own email and
/// password. The server checks that fresh sign-in is theirs.
class AssistedInductionDialog extends StatefulWidget {
  const AssistedInductionDialog({
    super.key,
    required this.organizationId,
    required this.sessionId,
    required this.workerUid,
    required this.workerName,
    required this.service,
    required this.confirmer,
  });

  final String organizationId;
  final String sessionId;
  final String workerUid;
  final String workerName;
  final InductionService service;
  final WorkerCredentialConfirmer confirmer;

  @override
  State<AssistedInductionDialog> createState() =>
      _AssistedInductionDialogState();
}

class _AssistedInductionDialogState extends State<AssistedInductionDialog> {
  Set<String> _confirmed = {};
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final l10n = context.l10n;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final confirmed = await widget.confirmer.confirm(
        _email.text,
        _password.text,
      );
      if (confirmed.uid != widget.workerUid) {
        throw const DataException(
          'That is a different account. The person must sign in with their '
          'own account.',
        );
      }
      await widget.service.acknowledgeAssisted(
        organizationId: widget.organizationId,
        sessionId: widget.sessionId,
        workerUid: widget.workerUid,
        workerIdToken: confirmed.idToken,
      );
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) setState(() => _error = localizedInductionError(l10n, e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final name = widget.workerName.isEmpty
        ? widget.workerUid
        : widget.workerName;
    final ready =
        !_busy &&
        _confirmed.length == inductionStatementKeys.length &&
        _email.text.trim().isNotEmpty &&
        _password.text.isNotEmpty;
    return AlertDialog(
      title: Text(l10n.indAssistedTitle(name)),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(l10n.indAssistedIntro(name), style: AppTextStyles.bodyMedium),
            const SizedBox(height: AppSpacing.sm),
            MultiChoiceList<String>(
              items: [
                for (final k in inductionStatementKeys)
                  ChoiceItem(value: k, title: inductionStatementLabel(l10n, k)),
              ],
              selected: _confirmed,
              onChanged: (v) => setState(() => _confirmed = v),
            ),
            TextField(
              key: const ValueKey('assisted-email'),
              controller: _email,
              keyboardType: TextInputType.emailAddress,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(labelText: l10n.authEmail),
            ),
            TextField(
              key: const ValueKey('assisted-password'),
              controller: _password,
              obscureText: true,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(labelText: l10n.authPassword),
            ),
            if (_error != null) ...[
              const SizedBox(height: AppSpacing.sm),
              Text(
                _error!,
                style: AppTextStyles.bodyMedium.copyWith(
                  color: AppColors.danger,
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: Text(l10n.actionCancel),
        ),
        FilledButton(
          key: const ValueKey('assisted-submit'),
          onPressed: ready ? _submit : null,
          child: Text(l10n.indAckHere),
        ),
      ],
    );
  }
}
