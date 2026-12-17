import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:url_launcher/url_launcher_string.dart';

import '../../../core/errors/app_exception.dart';
import '../../../core/services/firestore_service.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/widgets/photo_capture.dart';
import '../../../l10n/l10n.dart';
import '../../../l10n/safety_labels.dart';
import '../data/daily_safety_meeting_service.dart';
import '../data/meeting_evidence_repository.dart';
import '../domain/meeting_evidence.dart';
import '../domain/meeting_evidence_type.dart';

/// A file chosen on this device for a meeting.
typedef MeetingFile = ({String name, Uint8List bytes, String contentType});

const _documentTypes = {
  'pdf': 'application/pdf',
  'jpg': 'image/jpeg',
  'jpeg': 'image/jpeg',
  'png': 'image/png',
};

/// What phone recorders and WhatsApp save as.
const _audioTypes = {
  'mp3': 'audio/mpeg',
  'm4a': 'audio/mp4',
  'mp4': 'audio/mp4',
  'aac': 'audio/aac',
  'wav': 'audio/wav',
  'ogg': 'audio/ogg',
  'opus': 'audio/ogg',
  'webm': 'audio/webm',
  '3gp': 'audio/3gpp',
  'amr': 'audio/amr',
};

/// The content type to store for [fileName], or null when a meeting does
/// not take that kind of file.
String? meetingFileType(String fileName, {required bool audio}) => (audio
    ? _audioTypes
    : _documentTypes)[fileName.split('.').last.toLowerCase()];

/// Lets the person choose a document/photo or a sound recording. Null when
/// nothing usable was chosen; the reason has then been shown.
Future<MeetingFile?> pickMeetingFile(
  BuildContext context, {
  required bool audio,
}) async {
  final l10n = context.l10n;
  final messenger = ScaffoldMessenger.of(context);
  final result = await FilePicker.platform.pickFiles(
    type: audio ? FileType.audio : FileType.custom,
    allowedExtensions: audio ? null : _documentTypes.keys.toList(),
    withData: true,
  );
  final file = result?.files.singleOrNull;
  final bytes = file?.bytes;
  if (file == null || bytes == null) return null;
  final contentType = meetingFileType(file.name, audio: audio);
  final problem = contentType == null
      ? l10n.ovFilesWrongType
      : bytes.length > (audio ? 20 : 10) * 1024 * 1024
      ? (audio ? l10n.ovFilesAudioTooLarge : l10n.smAttachmentTooLarge)
      : null;
  if (contentType == null || problem != null) {
    messenger.showSnackBar(SnackBar(content: Text(problem!)));
    return null;
  }
  return (name: file.name, bytes: bytes, contentType: contentType);
}

/// A photo taken now, e.g. of meeting points written on paper. Null when
/// cancelled, or when the camera failed (then said so).
Future<MeetingFile?> takeMeetingPhoto(BuildContext context) async {
  final messenger = ScaffoldMessenger.of(context);
  final failed = context.l10n.hzPhotoFailed;
  try {
    final photo = await takePhoto(context, picker: ImagePicker());
    if (photo == null) return null;
    final bytes = await photo.readAsBytes();
    final png = bytes.isNotEmpty && bytes.first == 0x89;
    final name =
        'meeting-notes-${DateTime.now().millisecondsSinceEpoch}'
        '.${png ? 'png' : 'jpg'}';
    return (
      name: name,
      bytes: bytes,
      contentType: meetingFileType(name, audio: false)!,
    );
  } on Object {
    messenger.showSnackBar(SnackBar(content: Text(failed)));
    return null;
  }
}

IconData meetingFileIcon(MeetingEvidence file) => file.isImage
    ? Icons.image_outlined
    : file.isAudio
    ? Icons.graphic_eq
    : Icons.picture_as_pdf_outlined;

/// Opens a meeting file in the device's own viewer or player.
Future<void> openMeetingFile(BuildContext context, MeetingEvidence file) async {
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

/// The files of a sent daily meeting: the Safety Officer adds documents,
/// photos and audio before publishing; the Site Manager opens them.
class MeetingFilesDialog extends StatefulWidget {
  const MeetingFilesDialog({
    super.key,
    required this.organizationId,
    required this.meetingId,
    required this.title,
    this.canAdd = false,
    this.canRemove = false,
    this.service,
    this.files,
    this.pick = pickMeetingFile,
  });

  final String organizationId;
  final String meetingId;
  final String title;
  final bool canAdd;
  final bool canRemove;

  /// Injected in tests.
  final DailySafetyMeetingService? service;
  final Stream<List<MeetingEvidence>>? files;
  final Future<MeetingFile?> Function(
    BuildContext context, {
    required bool audio,
  })
  pick;

  @override
  State<MeetingFilesDialog> createState() => _MeetingFilesDialogState();
}

class _MeetingFilesDialogState extends State<MeetingFilesDialog> {
  late final DailySafetyMeetingService _service =
      widget.service ?? DailySafetyMeetingService();
  late final Stream<List<MeetingEvidence>> _files =
      widget.files ??
      MeetingEvidenceRepository(
        firestoreService: FirestoreService(),
        organizationId: widget.organizationId,
        meetingId: widget.meetingId,
      ).watchAll();
  bool _busy = false;
  String? _message;
  bool _failed = false;

  Future<void> _run(String done, Future<void> Function() action) async {
    setState(() {
      _busy = true;
      _message = null;
    });
    String message = done;
    var failed = false;
    try {
      await action();
    } on AppException catch (e) {
      failed = true;
      if (mounted) message = localizedError(context.l10n, e);
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _message = message;
      _failed = failed;
    });
  }

  Future<void> _add({required bool audio}) async {
    final file = await widget.pick(context, audio: audio);
    if (file == null || !mounted) return;
    await _run(
      context.l10n.ovFilesAdded,
      () => _service.uploadMeetingEvidence(
        organizationId: widget.organizationId,
        meetingId: widget.meetingId,
        evidenceType: MeetingEvidenceType.document,
        fileName: file.name,
        bytes: file.bytes,
        fileType: file.contentType,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final message = _message;
    return AlertDialog(
      title: Text(widget.title),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              StreamBuilder<List<MeetingEvidence>>(
                stream: _files,
                builder: (context, snapshot) {
                  if (snapshot.hasError) return Text(l10n.ovFilesLoadFailed);
                  final files = snapshot.data;
                  if (files == null) return const LinearProgressIndicator();
                  if (files.isEmpty) {
                    return Text(
                      l10n.ovFilesNone,
                      style: AppTextStyles.bodyMedium,
                    );
                  }
                  return Column(
                    children: [for (final file in files) _file(file)],
                  );
                },
              ),
              if (_busy) ...[
                const SizedBox(height: AppSpacing.sm),
                Text(l10n.ovFilesUploading, style: AppTextStyles.bodyMedium),
                const LinearProgressIndicator(),
              ],
              if (message != null) ...[
                const SizedBox(height: AppSpacing.sm),
                Text(
                  message,
                  style: AppTextStyles.bodyMedium.copyWith(
                    color: _failed ? AppColors.danger : AppColors.success,
                  ),
                ),
              ],
              if (widget.canAdd) ...[
                const SizedBox(height: AppSpacing.md),
                FilledButton.icon(
                  onPressed: _busy ? null : () => _add(audio: false),
                  icon: const Icon(Icons.attach_file),
                  label: Text(l10n.ovFilesAdd),
                ),
                const SizedBox(height: AppSpacing.sm),
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.people,
                    foregroundColor: AppColors.onColor(AppColors.people),
                  ),
                  onPressed: _busy ? null : () => _add(audio: true),
                  icon: const Icon(Icons.mic),
                  label: Text(l10n.ovFilesAddAudio),
                ),
                const SizedBox(height: AppSpacing.xs),
                Text(l10n.ovFilesAudioHint, style: AppTextStyles.bodyMedium),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.actionClose),
        ),
      ],
    );
  }

  Widget _file(MeetingEvidence file) {
    final l10n = context.l10n;
    final name = file.storagePath.split('/').last;
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Icon(meetingFileIcon(file), color: AppColors.reports),
      title: Text(name),
      onTap: () => openMeetingFile(context, file),
      trailing: widget.canRemove
          ? IconButton(
              tooltip: '${l10n.smRemove} $name',
              icon: const Icon(Icons.delete_outline),
              onPressed: _busy
                  ? null
                  : () => _run(
                      l10n.ovFilesRemoved,
                      () => _service.removeMeetingEvidence(
                        organizationId: widget.organizationId,
                        meetingId: widget.meetingId,
                        evidenceId: file.id,
                      ),
                    ),
            )
          : null,
    );
  }
}
