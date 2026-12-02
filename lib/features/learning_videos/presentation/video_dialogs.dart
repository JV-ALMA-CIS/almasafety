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
      title: Text('Upload the ${videoLanguageNames[widget.language]} video'),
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
              label: Text(file?.name ?? 'Choose an MP4 or WebM file'),
            ),
            const SizedBox(height: AppSpacing.md),
            const Text(
              'Playing time (10 seconds to 30 minutes)',
              style: AppTextStyles.bodyMedium,
            ),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _minutes,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: 'Minutes'),
                    onChanged: (_) => setState(() {}),
                  ),
                ),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: TextField(
                    controller: _seconds,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: 'Seconds'),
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
          child: const Text('Cancel'),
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
          child: const Text('Upload'),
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
        .map((l) => videoLanguageNames[l])
        .join(' and ');
    return AlertDialog(
      title: Text('Decision on version ${v.versionNumber}'),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Record the in-person review of THIS version ($languages) '
                'by the CEO/Project Manager or the Quality Analyst — either '
                'is enough. You record the formal platform decision; your '
                'name and the time are added by the server.',
                style: AppTextStyles.bodyMedium,
              ),
              const SizedBox(height: AppSpacing.md),
              ChoiceList<bool>(
                label: 'Decision',
                items: const [
                  ChoiceItem(value: true, title: 'Approve'),
                  ChoiceItem(value: false, title: 'Reject'),
                ],
                selected: _approve,
                onChanged: (x) => setState(() => _approve = x),
              ),
              const SizedBox(height: AppSpacing.md),
              ChoiceList<String>(
                label: 'Who reviewed it in person',
                items: const [
                  ChoiceItem(
                    value: 'ceoOrProjectManager',
                    title: 'CEO / Project Manager',
                  ),
                  ChoiceItem(value: 'qualityAnalyst', title: 'Quality Analyst'),
                ],
                selected: _capacity,
                onChanged: (x) => setState(() => _capacity = x),
              ),
              TextField(
                controller: _reviewer,
                decoration: const InputDecoration(labelText: "Reviewer's name"),
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: AppSpacing.sm),
              OutlinedButton.icon(
                onPressed: _pickTime,
                icon: const Icon(Icons.event),
                label: Text(
                  _reviewedAt == null
                      ? 'When was the in-person review?'
                      : 'Reviewed ${_reviewedAt.toString().substring(0, 16)}',
                ),
              ),
              if (rejecting)
                TextField(
                  controller: _reason,
                  maxLines: 3,
                  decoration: const InputDecoration(
                    labelText: 'Reason for rejection',
                  ),
                  onChanged: (_) => setState(() {}),
                ),
              TextField(
                controller: _note,
                maxLines: 2,
                decoration: const InputDecoration(labelText: 'Note (optional)'),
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
          child: const Text('Record decision'),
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
    title: const Text('Prepare a safety video'),
    content: SizedBox(
      width: 520,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'The brief is built from the approved Safety Plan: the '
              "activity's AHAs, hazards, controls and PPE, with their source "
              'citations. Nothing is added that the plan does not contain.',
              style: AppTextStyles.bodyMedium,
            ),
            TextField(
              controller: _title,
              decoration: const InputDecoration(labelText: 'Video title'),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: AppSpacing.md),
            MultiChoiceList<String>(
              label: 'Activities it covers',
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
        child: const Text('Cancel'),
      ),
      ElevatedButton(
        onPressed: _title.text.trim().length < 3 || _activities.isEmpty
            ? null
            : () => Navigator.of(context).pop((
                title: _title.text.trim(),
                activityIds: _activities.toList(),
              )),
        child: const Text('Prepare'),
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
      title: Text('Version ${widget.version.versionNumber} details'),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Say what the video covers and what a worker should be able '
                'to do after watching it. Both are needed before it can be '
                'sent for in-person review.',
                style: AppTextStyles.bodyMedium,
              ),
              TextField(
                controller: _description,
                maxLines: 4,
                maxLength: 2000,
                decoration: const InputDecoration(labelText: 'Description'),
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: AppSpacing.sm),
              TextField(
                controller: _objectives,
                maxLines: 6,
                decoration: InputDecoration(
                  labelText: 'Learning objectives — one per line (1 to 10)',
                  helperText: '${lines.length} of 10',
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
          child: const Text('Cancel'),
        ),
        ElevatedButton(
          onPressed: ok
              ? () => Navigator.of(context).pop((
                  description: _description.text.trim(),
                  objectives: lines,
                ))
              : null,
          child: const Text('Save details'),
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
        'Add a YouTube link (${videoLanguageNames[widget.language]})',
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
                decoration: const InputDecoration(
                  labelText: 'YouTube Shorts or video link',
                  hintText: 'https://www.youtube.com/shorts/…',
                ),
                onChanged: (_) => setState(() {}),
              ),
              TextField(
                key: const ValueKey('youtube-seconds'),
                controller: _seconds,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Playing time (seconds)',
                ),
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: AppSpacing.sm),
              const Text(
                'Workers watch it on YouTube and confirm watching all of '
                'it; that confirmation is recorded as their own declaration.',
                style: AppTextStyles.bodyMedium,
              ),
              const SizedBox(height: AppSpacing.sm),
              MultiChoiceList<String>(
                items: const [
                  ChoiceItem(
                    value: 'permitted',
                    title:
                        'Its licence or terms allow JVA Safety to use it for '
                        'briefings',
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
          child: const Text('Cancel'),
        ),
        ElevatedButton(
          onPressed: !ready
              ? null
              : () => Navigator.of(context).pop(
                  PickedLink(url: _url.text.trim(), durationSeconds: seconds),
                ),
          child: const Text('Add link'),
        ),
      ],
    );
  }
}
