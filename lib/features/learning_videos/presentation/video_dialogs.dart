import '../../../l10n/safety_labels.dart';
import '../../../l10n/l10n.dart';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/widgets/choice_list.dart';
import '../domain/video_models.dart';

/// Video dialogs. They only COLLECT input; every rule is checked by the R4
/// callables.

/// A picked video file with its declared playing time.
class PickedVideo {
  const PickedVideo({
    required this.fileName,
    required this.contentType,
    required this.bytes,
    required this.durationSeconds,
  });

  final String fileName;
  final String contentType;
  final Uint8List bytes;
  final int durationSeconds;
}

/// Picks an MP4/WebM file and asks for its playing time.
Future<PickedVideo?> pickVideoFile(BuildContext context, String language) =>
    showDialog<PickedVideo>(
      context: context,
      builder: (_) => _PickVideoDialog(language: language),
    );

class _PickVideoDialog extends StatefulWidget {
  const _PickVideoDialog({required this.language});
  final String language;

  @override
  State<_PickVideoDialog> createState() => _PickVideoDialogState();
}

class _PickVideoDialogState extends State<_PickVideoDialog> {
  PlatformFile? _file;
  final _minutes = TextEditingController();
  final _seconds = TextEditingController();

  @override
  void dispose() {
    _minutes.dispose();
    _seconds.dispose();
    super.dispose();
  }

  int get _duration =>
      (int.tryParse(_minutes.text.trim()) ?? 0) * 60 +
      (int.tryParse(_seconds.text.trim()) ?? 0);

  @override
  Widget build(BuildContext context) {
    final file = _file;
    final ready = file != null && _duration >= 10 && _duration <= 1800;
    return AlertDialog(
      title: Text(
        context.l10n.vdUploadLangVideo(
          localizedVideoLanguage(context.l10n, widget.language),
        ),
      ),
      content: SizedBox(
        width: 460,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            OutlinedButton.icon(
              onPressed: () async {
                final result = await FilePicker.platform.pickFiles(
                  type: FileType.custom,
                  allowedExtensions: const ['mp4', 'webm'],
                  withData: true,
                );
                final picked = result?.files.single;
                if (picked != null && picked.bytes != null) {
                  setState(() => _file = picked);
                }
              },
              icon: const Icon(Icons.video_file),
              label: Text(file?.name ?? context.l10n.vdChooseFile),
            ),
            const SizedBox(height: AppSpacing.md),
            Text(
              context.l10n.vdPlayingTimeRange,
              style: AppTextStyles.bodyMedium,
            ),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _minutes,
                    keyboardType: TextInputType.number,
                    decoration: InputDecoration(
                      labelText: context.l10n.vdMinutes,
                    ),
                    onChanged: (_) => setState(() {}),
                  ),
                ),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: TextField(
                    controller: _seconds,
                    keyboardType: TextInputType.number,
                    decoration: InputDecoration(
                      labelText: context.l10n.vdSeconds,
                    ),
                    onChanged: (_) => setState(() {}),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(context.l10n.commonCancel),
        ),
        ElevatedButton(
          onPressed: !ready
              ? null
              : () => Navigator.of(context).pop(
                  PickedVideo(
                    fileName: file.name,
                    contentType: file.name.toLowerCase().endsWith('.webm')
                        ? 'video/webm'
                        : 'video/mp4',
                    bytes: file.bytes!,
                    durationSeconds: _duration,
                  ),
                ),
          child: Text(context.l10n.vdUpload),
        ),
      ],
    );
  }
}

/// What the Admin records after the in-person review.
class DecisionForm {
  const DecisionForm({
    required this.approve,
    required this.reviewerName,
    required this.capacity,
    required this.reviewedAt,
    this.rejectionReason,
    this.note,
  });

  final bool approve;
  final String reviewerName;
  final String capacity;
  final DateTime reviewedAt;
  final String? rejectionReason;
  final String? note;
}

/// The formal decision on the exact [version], after its in-person review
/// by the CEO/Project Manager or the Quality Analyst (either suffices).
Future<DecisionForm?> showDecisionForm(
  BuildContext context,
  VideoVersionView version,
) => showDialog<DecisionForm>(
  context: context,
  builder: (_) => _DecisionDialog(version: version),
);

class _DecisionDialog extends StatefulWidget {
  const _DecisionDialog({required this.version});
  final VideoVersionView version;

  @override
  State<_DecisionDialog> createState() => _DecisionDialogState();
}

class _DecisionDialogState extends State<_DecisionDialog> {
  bool? _approve;
  String? _capacity;
  DateTime? _reviewedAt;
  final _reviewer = TextEditingController();
  final _reason = TextEditingController();
  final _note = TextEditingController();

  @override
  void dispose() {
    _reviewer.dispose();
    _reason.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _pickTime() async {
    final now = DateTime.now();
    final date = await showDatePicker(
      context: context,
      initialDate: now,
      firstDate: now.subtract(const Duration(days: 60)),
      lastDate: now,
    );
    if (date == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(now),
    );
    if (time == null) return;
    setState(
      () => _reviewedAt = DateTime(
        date.year,
        date.month,
        date.day,
        time.hour,
        time.minute,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final v = widget.version;
    final rejecting = _approve == false;
    final ready =
        _approve != null &&
        _capacity != null &&
        _reviewedAt != null &&
        _reviewer.text.trim().isNotEmpty &&
        (!rejecting || _reason.text.trim().isNotEmpty);
    final languages = v.files.keys
        .map((l) => localizedVideoLanguage(context.l10n, l))
        .join(' ${context.l10n.vdAnd} ');
    return AlertDialog(
      title: Text(context.l10n.vdDecisionTitle('${v.versionNumber}')),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                context.l10n.vdDecisionBody(languages),
                style: AppTextStyles.bodyMedium,
              ),
              const SizedBox(height: AppSpacing.md),
              ChoiceList<bool>(
                label: context.l10n.vdDecision,
                items: [
                  ChoiceItem(value: true, title: context.l10n.vdApprove),
                  ChoiceItem(value: false, title: context.l10n.vdReject),
                ],
                selected: _approve,
                onChanged: (x) => setState(() => _approve = x),
              ),
              const SizedBox(height: AppSpacing.md),
              ChoiceList<String>(
                label: context.l10n.vdWhoReviewed,
                items: [
                  ChoiceItem(
                    value: 'ceoOrProjectManager',
                    title: context.l10n.vidCapacityCeo,
                  ),
                  ChoiceItem(
                    value: 'qualityAnalyst',
                    title: context.l10n.vidCapacityQa,
                  ),
                ],
                selected: _capacity,
                onChanged: (x) => setState(() => _capacity = x),
              ),
              TextField(
                controller: _reviewer,
                decoration: InputDecoration(
                  labelText: context.l10n.vdReviewerName,
                ),
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: AppSpacing.sm),
              OutlinedButton.icon(
                onPressed: _pickTime,
                icon: const Icon(Icons.event),
                label: Text(
                  _reviewedAt == null
                      ? context.l10n.vdWhen
                      : context.l10n.vdReviewedAt(
                          _reviewedAt.toString().substring(0, 16),
                        ),
                ),
              ),
              if (rejecting)
                TextField(
                  controller: _reason,
                  maxLines: 3,
                  decoration: InputDecoration(
                    labelText: context.l10n.vdRejectReason,
                  ),
                  onChanged: (_) => setState(() {}),
                ),
              TextField(
                controller: _note,
                maxLines: 2,
                decoration: InputDecoration(labelText: context.l10n.vdNote),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(context.l10n.commonCancel),
        ),
        ElevatedButton(
          onPressed: !ready
              ? null
              : () => Navigator.of(context).pop(
                  DecisionForm(
                    approve: _approve!,
                    reviewerName: _reviewer.text.trim(),
                    capacity: _capacity!,
                    reviewedAt: _reviewedAt!,
                    rejectionReason: rejecting ? _reason.text.trim() : null,
                    note: _note.text.trim().isEmpty ? null : _note.text.trim(),
                  ),
                ),
          child: Text(context.l10n.vidRecordDecision),
        ),
      ],
    );
  }
}

/// Prepares a new video: title and the activities it covers.
Future<({String title, List<String> activityIds})?> showCreateVideoForm(
  BuildContext context,
  List<WorkspaceActivity> candidates,
) => showDialog(
  context: context,
  builder: (_) => _CreateVideoDialog(candidates: candidates),
);

class _CreateVideoDialog extends StatefulWidget {
  const _CreateVideoDialog({required this.candidates});
  final List<WorkspaceActivity> candidates;

  @override
  State<_CreateVideoDialog> createState() => _CreateVideoDialogState();
}

class _CreateVideoDialogState extends State<_CreateVideoDialog> {
  final _title = TextEditingController();
  Set<String> _activities = {};

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(context.l10n.vdPrepareTitle),
    content: SizedBox(
      width: 520,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(context.l10n.vdPrepareBody, style: AppTextStyles.bodyMedium),
            TextField(
              controller: _title,
              decoration: InputDecoration(
                labelText: context.l10n.vidTitleLabel,
              ),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: AppSpacing.md),
            MultiChoiceList<String>(
              label: context.l10n.vdActivitiesCovers,
              items: [
                for (final a in widget.candidates)
                  ChoiceItem(
                    value: a.activityItemId,
                    title: a.name,
                    subtitle: a.workPackageName,
                  ),
              ],
              selected: _activities,
              onChanged: (v) => setState(() => _activities = v),
            ),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: Text(context.l10n.commonCancel),
      ),
      ElevatedButton(
        onPressed: _title.text.trim().length < 3 || _activities.isEmpty
            ? null
            : () => Navigator.of(context).pop((
                title: _title.text.trim(),
                activityIds: _activities.toList(),
              )),
        child: Text(context.l10n.vdPrepare),
      ),
    ],
  );
}

/// A draft version's description and learning objectives (one objective
/// per line; 1–10). The server validates and decides.
Future<({String description, List<String> objectives})?> showVersionDetailsForm(
  BuildContext context,
  VideoVersionView version,
) => showDialog(
  context: context,
  builder: (_) => _VersionDetailsDialog(version: version),
);

class _VersionDetailsDialog extends StatefulWidget {
  const _VersionDetailsDialog({required this.version});
  final VideoVersionView version;

  @override
  State<_VersionDetailsDialog> createState() => _VersionDetailsDialogState();
}

class _VersionDetailsDialogState extends State<_VersionDetailsDialog> {
  late final _description = TextEditingController(
    text: widget.version.description ?? '',
  );
  late final _objectives = TextEditingController(
    text: widget.version.learningObjectives.join('\n'),
  );

  List<String> get _lines => _objectives.text
      .split('\n')
      .map((l) => l.trim())
      .where((l) => l.isNotEmpty)
      .toList();

  @override
  void dispose() {
    _description.dispose();
    _objectives.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final lines = _lines;
    final ok =
        _description.text.trim().isNotEmpty &&
        lines.isNotEmpty &&
        lines.length <= 10;
    return AlertDialog(
      title: Text(
        context.l10n.vdDetailsTitle('${widget.version.versionNumber}'),
      ),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(context.l10n.vdDetailsBody, style: AppTextStyles.bodyMedium),
              TextField(
                controller: _description,
                maxLines: 4,
                maxLength: 2000,
                decoration: InputDecoration(
                  labelText: context.l10n.orgDescription,
                ),
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: AppSpacing.sm),
              TextField(
                controller: _objectives,
                maxLines: 6,
                decoration: InputDecoration(
                  labelText: context.l10n.vdObjectivesLabel,
                  helperText: context.l10n.vdObjectivesCount(lines.length),
                ),
                onChanged: (_) => setState(() {}),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(context.l10n.commonCancel),
        ),
        ElevatedButton(
          onPressed: ok
              ? () => Navigator.of(context).pop((
                  description: _description.text.trim(),
                  objectives: lines,
                ))
              : null,
          child: Text(context.l10n.vdSaveDetails),
        ),
      ],
    );
  }
}

/// A YouTube link with its playing time and the Admin's confirmation that
/// it may be used.
class PickedLink {
  const PickedLink({required this.url, required this.durationSeconds});
  final String url;
  final int durationSeconds;
}

/// Asks for a YouTube Shorts or video link — a LINK, kept distinct from an
/// uploaded file. The server validates it; nothing is downloaded.
Future<PickedLink?> pickYouTubeLink(BuildContext context, String language) =>
    showDialog<PickedLink>(
      context: context,
      builder: (_) => _YouTubeLinkDialog(language: language),
    );

class _YouTubeLinkDialog extends StatefulWidget {
  const _YouTubeLinkDialog({required this.language});
  final String language;

  @override
  State<_YouTubeLinkDialog> createState() => _YouTubeLinkDialogState();
}

class _YouTubeLinkDialogState extends State<_YouTubeLinkDialog> {
  final _url = TextEditingController();
  final _seconds = TextEditingController();
  bool _permitted = false;

  @override
  void dispose() {
    _url.dispose();
    _seconds.dispose();
    super.dispose();
  }

  static final _shape = RegExp(
    r'^https://(www\.|m\.)?(youtube\.com/(shorts/|watch\?v=)|youtu\.be/)'
    r'[A-Za-z0-9_-]{11}',
  );

  @override
  Widget build(BuildContext context) {
    final seconds = int.tryParse(_seconds.text.trim());
    final ready =
        _shape.hasMatch(_url.text.trim()) &&
        seconds != null &&
        seconds >= 10 &&
        seconds <= 1800 &&
        _permitted;
    return AlertDialog(
      title: Text(
        context.l10n.vdLinkTitle(
          localizedVideoLanguage(context.l10n, widget.language),
        ),
      ),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                key: const ValueKey('youtube-url'),
                controller: _url,
                decoration: InputDecoration(
                  labelText: context.l10n.vdLinkLabel,
                  hintText: 'https://www.youtube.com/shorts/…',
                ),
                onChanged: (_) => setState(() {}),
              ),
              TextField(
                key: const ValueKey('youtube-seconds'),
                controller: _seconds,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(
                  labelText: context.l10n.vdPlayingSeconds,
                ),
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: AppSpacing.sm),
              Text(context.l10n.vdLinkBody, style: AppTextStyles.bodyMedium),
              const SizedBox(height: AppSpacing.sm),
              MultiChoiceList<String>(
                items: [
                  ChoiceItem(
                    value: 'permitted',
                    title: context.l10n.vdPermitted,
                  ),
                ],
                selected: {if (_permitted) 'permitted'},
                onChanged: (v) =>
                    setState(() => _permitted = v.contains('permitted')),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(context.l10n.commonCancel),
        ),
        ElevatedButton(
          onPressed: !ready
              ? null
              : () => Navigator.of(context).pop(
                  PickedLink(url: _url.text.trim(), durationSeconds: seconds),
                ),
          child: Text(context.l10n.vdAddLink),
        ),
      ],
    );
  }
}
