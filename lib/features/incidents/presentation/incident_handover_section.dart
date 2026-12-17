import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher_string.dart';

import '../../../core/errors/app_exception.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/widgets/accent_card.dart';
import '../../../core/widgets/feature_header.dart';
import '../../../l10n/l10n.dart';
import '../../../l10n/safety_labels.dart';
import '../../authentication/domain/app_role.dart';
import '../../authentication/presentation/auth_error_banner.dart';
import '../../daily_safety_meetings/presentation/meeting_files.dart';
import '../data/incident_service.dart';
import '../domain/incident.dart';
import '../domain/incident_handover.dart';

/// What happens between the report and the Site Manager: the Foreman's
/// actions taken, the files, and the company Safety Officer's report.
///
/// Each person sees one button for their own step; everyone who can open
/// the incident reads all of it.
class IncidentHandoverSection extends StatefulWidget {
  const IncidentHandoverSection({
    super.key,
    required this.incident,
    required this.role,
    required this.uid,
    required this.service,
    this.ownSafetyOfficerName,
    this.pickFile = pickMeetingFile,
    this.takePhoto = takeMeetingPhoto,
  });

  final Incident incident;

  /// The viewer.
  final AppRole? role;
  final String? uid;
  final IncidentService service;

  /// The Safety Officer who shares this Foreman's account.
  final String? ownSafetyOfficerName;

  /// Injected in tests.
  final Future<MeetingFile?> Function(BuildContext, {required bool audio})
  pickFile;
  final Future<MeetingFile?> Function(BuildContext) takePhoto;

  @override
  State<IncidentHandoverSection> createState() =>
      _IncidentHandoverSectionState();
}

class _IncidentHandoverSectionState extends State<IncidentHandoverSection> {
  bool _busy = false;
  String? _error;

  /// A file that did not go through, to send again.
  MeetingFile? _unsent;

  /// Typed but not accepted by the server: never lost.
  String? _actionDraft;
  String? _reportDraft;

  Incident get _incident => widget.incident;
  bool get _isForeman => widget.role == AppRole.foreman;
  bool get _isOfficer => widget.role == AppRole.safetyOfficer;
  bool get _canAct => !_incident.isClosed && (_isForeman || _isOfficer);

  Future<bool> _run(String done, Future<void> Function() action) async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
      messenger.showSnackBar(SnackBar(content: Text(done)));
      return true;
    } on AppException catch (e) {
      if (mounted) _error = localizedError(context.l10n, e);
      return false;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _recordActions() async {
    final l10n = context.l10n;
    final known = widget.ownSafetyOfficerName ?? '';
    final result = await showDialog<({String text, String officer})>(
      context: context,
      builder: (_) => _ActionsDialog(text: _actionDraft ?? '', officer: known),
    );
    if (result == null || !mounted) return;
    _actionDraft = result.text;
    final saved = await _run(l10n.incActionsSaved, () async {
      if (result.officer != known) {
        await widget.service.setOwnSafetyOfficerName(
          organizationId: _incident.organizationId,
          name: result.officer,
        );
      }
      await widget.service.recordActionsTaken(
        organizationId: _incident.organizationId,
        incidentId: _incident.id,
        text: result.text,
      );
    });
    if (saved) _actionDraft = null;
  }

  Future<void> _review() async {
    final l10n = context.l10n;
    final result = await showDialog<({String text, bool send})>(
      context: context,
      builder: (_) => _ReviewDialog(
        text: _reportDraft ?? _incident.officerReport?.text ?? _startText(),
      ),
    );
    if (result == null || !mounted) return;
    _reportDraft = result.text;
    final saved = await _run(
      result.send ? l10n.incReportSent : l10n.incReportSaved,
      () => widget.service.saveReview(
        organizationId: _incident.organizationId,
        incidentId: _incident.id,
        text: result.text,
        send: result.send,
      ),
    );
    if (saved) _reportDraft = null;
  }

  /// The officer edits what was reported instead of writing it again.
  String _startText() => [
    _incident.description,
    ?_incident.immediateAction,
    for (final action in _incident.actionsTaken) action.text,
  ].join('\n\n');

  Future<void> _add(Future<MeetingFile?> Function() choose) async {
    final file = await choose();
    if (file == null || !mounted) return;
    setState(() => _unsent = file);
    final saved = await _run(
      context.l10n.ovFilesAdded,
      () => widget.service.addAttachment(
        organizationId: _incident.organizationId,
        incidentId: _incident.id,
        fileName: file.name,
        bytes: file.bytes,
        fileType: file.contentType,
      ),
    );
    if (saved && mounted) setState(() => _unsent = null);
  }

  Future<MeetingFile?> _photo() async {
    final photo = await widget.takePhoto(context);
    if (photo == null) return null;
    return (
      name: photo.name.replaceFirst('meeting-notes', 'photo'),
      bytes: photo.bytes,
      contentType: photo.contentType,
    );
  }

  Future<void> _open(IncidentAttachment file) async {
    final messenger = ScaffoldMessenger.of(context);
    final failed = context.l10n.smOpenAttachmentFailed;
    var opened = false;
    try {
      opened = await launchUrlString(file.downloadUrl);
    } on Object {
      // Told below.
    }
    if (!opened) messenger.showSnackBar(SnackBar(content: Text(failed)));
  }

  bool _canRemove(IncidentAttachment file) =>
      _canAct &&
      _incident.sentToSiteManagerAt == null &&
      (_isOfficer || file.uploadedBy == widget.uid);

  @override
  Widget build(BuildContext context) {
    if (!_canAct &&
        _incident.actionsTaken.isEmpty &&
        _incident.attachments.isEmpty &&
        _incident.officerReport == null) {
      return const SizedBox.shrink();
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FeatureSectionTitle(
          title: context.l10n.incHandoverTitle,
          icon: Icons.forward_to_inbox,
          color: AppColors.people,
        ),
        const SizedBox(height: AppSpacing.sm),
        if (_error != null) ...[
          AuthErrorBanner(message: _error!),
          const SizedBox(height: AppSpacing.sm),
        ],
        if (_busy) const LinearProgressIndicator(),
        _actionsCard(),
        const SizedBox(height: AppSpacing.sm),
        _filesCard(),
        const SizedBox(height: AppSpacing.sm),
        _reportCard(),
        const SizedBox(height: AppSpacing.md),
      ],
    );
  }

  Widget _actionsCard() {
    final l10n = context.l10n;
    return AccentCard(
      color: AppColors.hazards,
      icon: Icons.construction,
      title: l10n.incActionsTaken,
      body: _incident.actionsTaken.isEmpty ? l10n.incActionsNone : null,
      details: [
        for (final action in _incident.actionsTaken) ...[
          AccentDetail(icon: Icons.check, text: action.text),
          AccentDetail(
            icon: Icons.person,
            text: [
              action.byName,
              if (action.safetyOfficerName case final name?)
                l10n.ownSafetyOfficerLine(name),
              if (action.at case final at?) _dateTime(at),
            ].join(' · '),
          ),
        ],
      ],
      actions: [
        if (_canAct && _isForeman)
          AccentButton(
            label: l10n.incWriteActions,
            icon: Icons.edit_note,
            color: AppColors.hazards,
            onPressed: _busy ? null : _recordActions,
          ),
      ],
    );
  }

  Widget _filesCard() {
    final l10n = context.l10n;
    final unsent = _unsent;
    Widget add(
      IconData icon,
      String label,
      Future<MeetingFile?> Function() choose,
    ) => OutlinedButton.icon(
      onPressed: _busy ? null : () => _add(choose),
      icon: Icon(icon),
      label: Text(label),
    );
    return AccentCard(
      color: AppColors.reports,
      icon: Icons.attach_file,
      title: l10n.smAttachmentsTitle,
      body: _incident.attachments.isEmpty ? l10n.ovFilesNone : null,
      actions: [
        for (final file in _incident.attachments) ...[
          TextButton.icon(
            onPressed: () => _open(file),
            icon: Icon(
              file.fileType.startsWith('image/')
                  ? Icons.image_outlined
                  : file.fileType.startsWith('audio/')
                  ? Icons.graphic_eq
                  : Icons.picture_as_pdf_outlined,
            ),
            label: Text(file.name),
          ),
          if (_canRemove(file))
            IconButton(
              tooltip: '${l10n.smRemove} ${file.name}',
              icon: const Icon(Icons.delete_outline),
              onPressed: _busy
                  ? null
                  : () => _run(
                      l10n.ovFilesRemoved,
                      () => widget.service.removeAttachment(
                        organizationId: _incident.organizationId,
                        incidentId: _incident.id,
                        attachmentId: file.id,
                      ),
                    ),
            ),
        ],
        if (_canAct) ...[
          if (unsent != null && !_busy)
            FilledButton.icon(
              onPressed: () => _add(() async => unsent),
              icon: const Icon(Icons.refresh),
              label: Text(l10n.mrSendAgain(unsent.name)),
            ),
          add(Icons.photo_camera, l10n.mrTakePhoto, _photo),
          add(
            Icons.attach_file,
            l10n.smAddAttachment,
            () => widget.pickFile(context, audio: false),
          ),
          add(
            Icons.audio_file_outlined,
            l10n.mrAudioFile,
            () => widget.pickFile(context, audio: true),
          ),
        ],
      ],
    );
  }

  Widget _reportCard() {
    final l10n = context.l10n;
    final report = _incident.officerReport;
    final sentAt = _incident.sentToSiteManagerAt;
    final color = sentAt == null ? AppColors.people : AppColors.success;
    return AccentCard(
      color: color,
      icon: sentAt == null ? Icons.rate_review : Icons.mark_email_read,
      title: l10n.incOfficerReport,
      badges: [
        AccentBadge(
          label: sentAt == null
              ? l10n.incNotSentYet
              : l10n.incSentOn(_dateTime(sentAt)),
          color: sentAt == null ? AppColors.warning : AppColors.success,
        ),
      ],
      body: report?.text ?? l10n.incOfficerReportNone,
      details: [
        if (report != null)
          AccentDetail(
            icon: Icons.person,
            text: [
              report.byName,
              localizedRole(l10n, AppRole.safetyOfficer, report.title),
              if (report.at case final at?) _dateTime(at),
            ].join(' · '),
          ),
      ],
      actions: [
        if (_canAct && _isOfficer)
          AccentButton(
            label: sentAt == null ? l10n.incReviewAndSend : l10n.incReviewAgain,
            icon: Icons.send,
            color: AppColors.people,
            onPressed: _busy ? null : _review,
          ),
      ],
    );
  }
}

String _dateTime(DateTime date) {
  String two(int v) => v.toString().padLeft(2, '0');
  return '${date.year}-${two(date.month)}-${two(date.day)} '
      '${two(date.hour)}:${two(date.minute)}';
}

/// The Foreman: what was done, and the name of their own Safety Officer
/// (remembered, so it is typed once).
class _ActionsDialog extends StatefulWidget {
  const _ActionsDialog({required this.text, required this.officer});

  final String text;
  final String officer;

  @override
  State<_ActionsDialog> createState() => _ActionsDialogState();
}

class _ActionsDialogState extends State<_ActionsDialog> {
  late final _text = TextEditingController(text: widget.text);
  late final _officer = TextEditingController(text: widget.officer);

  @override
  void dispose() {
    _text.dispose();
    _officer.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final text = _text.text.trim();
    return AlertDialog(
      title: Text(l10n.incActionsTaken),
      scrollable: true,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            key: const ValueKey('actions-taken'),
            controller: _text,
            autofocus: true,
            minLines: 4,
            maxLines: 10,
            maxLength: 4000,
            decoration: InputDecoration(
              hintText: l10n.incActionsHint,
              hintMaxLines: 3,
            ),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: AppSpacing.sm),
          TextField(
            key: const ValueKey('own-safety-officer'),
            controller: _officer,
            maxLength: 120,
            decoration: InputDecoration(
              labelText: l10n.ownSafetyOfficerTitle,
              helperText: l10n.ownSafetyOfficerHint,
              helperMaxLines: 4,
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.commonCancel),
        ),
        FilledButton(
          onPressed: text.isEmpty
              ? null
              : () => Navigator.of(
                  context,
                ).pop((text: text, officer: _officer.text.trim())),
          child: Text(l10n.actionSave),
        ),
      ],
    );
  }
}

/// The company Safety Officer: one box, then save or send.
class _ReviewDialog extends StatefulWidget {
  const _ReviewDialog({required this.text});

  final String text;

  @override
  State<_ReviewDialog> createState() => _ReviewDialogState();
}

class _ReviewDialogState extends State<_ReviewDialog> {
  late final _text = TextEditingController(text: widget.text);

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final text = _text.text.trim();
    void pop({required bool send}) =>
        Navigator.of(context).pop((text: text, send: send));
    return AlertDialog(
      title: Text(l10n.incOfficerReport),
      scrollable: true,
      content: SizedBox(
        width: 560,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(l10n.incReviewBody, style: AppTextStyles.bodyMedium),
            const SizedBox(height: AppSpacing.sm),
            TextField(
              key: const ValueKey('officer-report'),
              controller: _text,
              minLines: 6,
              maxLines: 16,
              maxLength: 4000,
              onChanged: (_) => setState(() {}),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.commonCancel),
        ),
        OutlinedButton(
          onPressed: text.isEmpty ? null : () => pop(send: false),
          child: Text(l10n.incSaveForLater),
        ),
        FilledButton.icon(
          onPressed: text.isEmpty ? null : () => pop(send: true),
          icon: const Icon(Icons.send),
          label: Text(l10n.incSendToSiteManager),
        ),
      ],
    );
  }
}
