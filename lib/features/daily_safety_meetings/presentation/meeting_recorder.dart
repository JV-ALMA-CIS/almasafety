import 'dart:async';
import 'dart:io' show Directory, File;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart' show XFile;
import 'package:record/record.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../l10n/l10n.dart';
import 'meeting_files.dart';

/// The microphone, so tests need no device.
abstract class MeetingRecorder {
  /// False when the person did not allow the microphone, or there is none.
  Future<bool> start();

  /// What was recorded; null when nothing was.
  Future<({Uint8List bytes, String extension})?> stop();

  /// Throws away an unfinished recording and lets the microphone go.
  Future<void> dispose();
}

/// Speech quality: an hour is about 15 MB, under the 20 MB limit.
const _bitRate = 32000;

/// Recording stops by itself here, so it can always be added.
const maxRecording = Duration(minutes: 60);

class _DeviceRecorder implements MeetingRecorder {
  final _recorder = AudioRecorder();
  String _extension = 'm4a';

  @override
  Future<bool> start() async {
    if (!await _recorder.hasPermission()) return false;
    // M4A plays on every phone and computer; some browsers record only WebM.
    var encoder = AudioEncoder.aacLc;
    if (!await _recorder.isEncoderSupported(encoder)) {
      encoder = AudioEncoder.opus;
      _extension = kIsWeb ? 'webm' : 'ogg';
    }
    final name =
        'meeting-recording-${DateTime.now().millisecondsSinceEpoch}.$_extension';
    await _recorder.start(
      RecordConfig(encoder: encoder, bitRate: _bitRate, numChannels: 1),
      path: kIsWeb ? name : '${Directory.systemTemp.path}/$name',
    );
    // A phone that goes to sleep stops hearing the meeting.
    try {
      await WakelockPlus.enable();
    } on Object {
      // Recording still works while the person keeps the screen on.
    }
    return true;
  }

  @override
  Future<({Uint8List bytes, String extension})?> stop() async {
    final path = await _recorder.stop();
    if (path == null) return null;
    final bytes = await XFile(path).readAsBytes();
    if (!kIsWeb) await File(path).delete();
    return bytes.isEmpty ? null : (bytes: bytes, extension: _extension);
  }

  @override
  Future<void> dispose() async {
    try {
      await WakelockPlus.disable();
    } on Object {
      // Nothing to turn off.
    }
    await _recorder.cancel();
    await _recorder.dispose();
  }
}

/// Records the meeting in the app. Null when cancelled or nothing was heard.
Future<MeetingFile?> recordMeeting(
  BuildContext context, {
  MeetingRecorder? recorder,
}) => showDialog<MeetingFile>(
  context: context,
  // A tap beside the dialog must not throw a recording away.
  barrierDismissible: false,
  builder: (_) => _RecordDialog(recorder: recorder ?? _DeviceRecorder()),
);

class _RecordDialog extends StatefulWidget {
  const _RecordDialog({required this.recorder});

  final MeetingRecorder recorder;

  @override
  State<_RecordDialog> createState() => _RecordDialogState();
}

class _RecordDialogState extends State<_RecordDialog> {
  final _watch = Stopwatch();
  Timer? _tick;
  bool _busy = false;
  String? _problem;

  bool get _recording => _watch.isRunning;

  @override
  void dispose() {
    _tick?.cancel();
    unawaited(widget.recorder.dispose().catchError((Object _) {}));
    super.dispose();
  }

  Future<void> _start() async {
    setState(() {
      _busy = true;
      _problem = null;
    });
    var started = false;
    try {
      started = await widget.recorder.start();
    } on Object {
      // Told below.
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (started) {
        _watch
          ..reset()
          ..start();
        _tick = Timer.periodic(const Duration(seconds: 1), (_) {
          if (_watch.elapsed >= maxRecording) {
            _finish();
          } else {
            setState(() {});
          }
        });
      } else {
        _problem = context.l10n.mrNoMicrophone;
      }
    });
  }

  Future<void> _finish() async {
    if (!_recording) return;
    _tick?.cancel();
    setState(() {
      _watch.stop();
      _busy = true;
    });
    ({Uint8List bytes, String extension})? result;
    try {
      result = await widget.recorder.stop();
    } on Object {
      // Told below.
    }
    if (!mounted) return;
    if (result == null) {
      setState(() {
        _busy = false;
        _problem = context.l10n.mrFailed;
      });
      return;
    }
    String two(int n) => '$n'.padLeft(2, '0');
    final now = DateTime.now();
    final name =
        'meeting-${now.year}-${two(now.month)}-${two(now.day)}-'
        '${two(now.hour)}${two(now.minute)}.${result.extension}';
    Navigator.of(context).pop((
      name: name,
      bytes: result.bytes,
      contentType: meetingFileType(name, audio: true)!,
    ));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final t = _watch.elapsed;
    String two(int n) => '$n'.padLeft(2, '0');
    return PopScope(
      canPop: !_recording && !_busy,
      child: AlertDialog(
        title: Text(l10n.mrTitle),
        scrollable: true,
        content: SizedBox(
          width: 420,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                _recording ? Icons.graphic_eq : Icons.mic,
                size: 64,
                color: _recording ? AppColors.stop : AppColors.people,
              ),
              const SizedBox(height: AppSpacing.sm),
              Text(
                '${two(t.inMinutes)}:${two(t.inSeconds % 60)}',
                key: const ValueKey('recording-time'),
                style: AppTextStyles.headlineMedium,
              ),
              const SizedBox(height: AppSpacing.sm),
              Text(
                _problem ?? (_recording ? l10n.mrRecording : l10n.mrHint),
                textAlign: TextAlign.center,
                style: AppTextStyles.bodyMedium.copyWith(
                  color: _problem == null ? null : AppColors.danger,
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              FilledButton.icon(
                key: const ValueKey('record-button'),
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(56),
                  backgroundColor: _recording
                      ? AppColors.stop
                      : AppColors.people,
                  foregroundColor: Colors.white,
                ),
                onPressed: _busy
                    ? null
                    : _recording
                    ? _finish
                    : _start,
                icon: Icon(_recording ? Icons.stop : Icons.mic),
                label: Text(_recording ? l10n.mrStop : l10n.mrStart),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: _busy ? null : () => Navigator.of(context).pop(),
            child: Text(l10n.commonCancel),
          ),
        ],
      ),
    );
  }
}
