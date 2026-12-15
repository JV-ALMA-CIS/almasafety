import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:video_player/video_player.dart';

import '../../../core/errors/app_exception.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/widgets/accent_card.dart';
import '../../../core/widgets/choice_list.dart';
import '../../../core/widgets/feature_header.dart';
import '../../../core/widgets/safety_visual_cards.dart';
import '../../../l10n/l10n.dart';
import '../data/video_service.dart';
import '../domain/video_models.dart';
import 'video_bytes_source.dart';

/// Records which parts of a video were actually PLAYED: a position that
/// moves forward smoothly while playing extends the current segment; a
/// jump (seek) starts a new one. Skipped parts are never counted. The
/// server merges and re-checks the segments.
class PlaybackTracker {
  final List<List<double>> _segments = [];
  double? _last;

  void onPosition(double seconds, {required bool playing}) {
    final last = _last;
    _last = seconds;
    if (!playing || last == null) return;
    final step = seconds - last;
    if (step <= 0 || step > 2) return;
    if (_segments.isNotEmpty && (_segments.last[1] - last).abs() < 0.01) {
      _segments.last[1] = seconds;
    } else {
      _segments.add([last, seconds]);
    }
  }

  List<List<double>> get segments => [
    for (final s in _segments) [s[0], s[1]],
  ];

  /// UPGRADE PHASE 3 (G5, P3-8): at most this many seconds of a video may
  /// be left unplayed. The same rule as `MAX_UNPLAYED_SECONDS` in
  /// `functions/src/video_model.ts`.
  static const double maxUnplayedSeconds = 2;

  /// The played segments merged exactly as the server merges them
  /// (`mergeSegments`): ends capped at [duration], and segments that
  /// overlap or are at most 1 second apart joined into one.
  List<List<double>> merged(double duration) {
    final sorted = [
      for (final s in segments)
        if (s[1] > s[0] && s[0] >= 0) [s[0], s[1] < duration ? s[1] : duration],
    ]..sort((a, b) => a[0].compareTo(b[0]));
    final out = <List<double>>[];
    for (final s in sorted) {
      if (out.isNotEmpty && s[0] <= out.last[1] + 1) {
        if (s[1] > out.last[1]) out.last[1] = s[1];
      } else {
        out.add([s[0], s[1]]);
      }
    }
    return out;
  }

  /// Seconds of a [duration]-second video not yet played (`unplayedSeconds`
  /// on the server).
  double unplayedSeconds(double duration) {
    if (duration <= 0) return 0;
    var covered = 0.0;
    for (final s in merged(duration)) {
      final start = s[0] < 0 ? 0.0 : s[0];
      final end = s[1] > duration ? duration : s[1];
      if (end > start) covered += end - start;
    }
    final left = duration - covered;
    return left > 0 ? left : 0;
  }

  /// Whether the whole video was played but at most [maxUnplayedSeconds]
  /// (`isFullyWatched` on the server). Seeking to the end plays nothing.
  bool isFullyWatched(double duration) =>
      duration > 0 && unplayedSeconds(duration) <= maxUnplayedSeconds + 1e-9;

  /// The played share (0–1) of a [duration]-second video.
  double coverage(double duration) {
    if (duration <= 0) return 0;
    return ((duration - unplayedSeconds(duration)) / duration)
        .clamp(0, 1)
        .toDouble();
  }
}

/// Whether a coverage the server already recorded (0–1) for a
/// [duration]-second video meets the same 2-second rule.
bool coverageMeetsWatchRule(double coverage, double duration) =>
    duration > 0 &&
    duration * (1 - coverage) <= PlaybackTracker.maxUnplayedSeconds + 1e-9;

/// Builds a player for downloaded video bytes, with its clean-up.
typedef VideoBytesPlayerBuilder =
    Future<
      ({VideoPlayerController controller, Future<void> Function() release})
    >
    Function(Uint8List bytes, String contentType);

/// Who is acknowledging, and how.
enum LearnerMode { self, assisted }

/// Watch an approved video (or read an alternative briefing) and then
/// ACKNOWLEDGE it — always the learner's own acknowledgement:
///  - [LearnerMode.self]: the signed-in Foreman/Worker, on their own phone
///    or a shared site device they signed in to;
///  - [LearnerMode.assisted]: on a Foreman's phone for [workerUid], who
///    confirms by signing in with their OWN email and password here.
/// Watching and acknowledging are separate from meeting attendance.
class LearningPlayerScreen extends StatefulWidget {
  const LearningPlayerScreen({
    super.key,
    required this.organizationId,
    required this.item,
    this.alternativeBriefing,
    this.mode = LearnerMode.self,
    this.workerUid,
    this.workerName,
    this.service,
    this.confirmer = const WorkerCredentialConfirmer(),
    this.playerBuilder = videoControllerFromBytes,
  });

  final String organizationId;
  final BriefingItem item;

  /// Set to acknowledge an alternative briefing instead of a video.
  final PendingAlternativeBriefing? alternativeBriefing;
  final LearnerMode mode;
  final String? workerUid;
  final String? workerName;
  final VideoService? service;
  final WorkerCredentialConfirmer confirmer;

  /// Builds a player for downloaded bytes (injected in tests).
  final VideoBytesPlayerBuilder playerBuilder;

  @override
  State<LearningPlayerScreen> createState() => _LearningPlayerScreenState();
}

class _LearningPlayerScreenState extends State<LearningPlayerScreen> {
  late final VideoService _service = widget.service ?? VideoService();
  final _tracker = PlaybackTracker();
  late String? _language = widget.item.video?.languages.firstOrNull;
  VideoPlayerController? _controller;
  Future<void> Function()? _release;
  double? _downloadProgress;
  String? _error;
  final Set<String> _confirmed = {};
  bool? _sharedDevice;
  final _question = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false;

  /// The worker's own declaration that they watched all of a YouTube video.
  bool _declaredExternal = false;

  bool get _isBriefing => widget.alternativeBriefing != null;

  /// The chosen language is a YouTube link (watched outside the app).
  String? get _link => _video?.links[_language];
  BriefingVideo? get _video => widget.item.video;

  double get _duration => (_video?.durations[_language] ?? 0).toDouble();

  double get _coverage {
    final local = _tracker.coverage(_duration);
    final earlier = _video?.coverage[_language] ?? 0;
    return local > earlier ? local : earlier;
  }

  /// G5: no more than 2 seconds of ACTUAL playback may be missing — the
  /// server's rule exactly. Elapsed time or seeking to the end counts for
  /// nothing.
  bool get _watched =>
      _isBriefing ||
      _tracker.isFullyWatched(_duration) ||
      coverageMeetsWatchRule(_video?.coverage[_language] ?? 0, _duration) ||
      (_link != null && _declaredExternal);

  @override
  void dispose() {
    _question.dispose();
    _email.dispose();
    _password.dispose();
    final release = _release;
    if (release != null) unawaited(release());
    super.dispose();
  }

  Future<void> _load() async {
    final video = _video;
    final language = _language;
    if (video == null || language == null) return;
    setState(() {
      _downloadProgress = 0;
      _error = null;
    });
    try {
      final file = await _service.download(
        organizationId: widget.organizationId,
        videoId: video.videoId,
        versionId: video.versionId,
        language: language,
        onProgress: (p) {
          if (mounted) setState(() => _downloadProgress = p);
        },
      );
      final player = await widget.playerBuilder(file.bytes, file.contentType);
      await player.controller.initialize();
      player.controller.addListener(() {
        final value = player.controller.value;
        _tracker.onPosition(
          value.position.inMilliseconds / 1000,
          playing: value.isPlaying,
        );
        if (mounted) setState(() {});
      });
      if (!mounted) {
        await player.release();
        return;
      }
      setState(() {
        _controller = player.controller;
        _release = player.release;
        _downloadProgress = null;
      });
    } on AppException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) {
        setState(
          () => _error = 'The video could not be played on this device.',
        );
      }
    }
  }

  Map<String, Object?> get _subject => _isBriefing
      ? {
          'kind': 'alternativeBriefing',
          'briefingId': widget.alternativeBriefing!.briefingId,
        }
      : {
          'kind': 'video',
          'videoId': _video!.videoId,
          'versionId': _video!.versionId,
          'language': _language,
        };

  void _toast(String message) => ScaffoldMessenger.of(
    context,
  ).showSnackBar(SnackBar(content: Text(message)));

  Future<void> _acknowledge() async {
    setState(() => _busy = true);
    final question = _question.text.trim().isEmpty
        ? null
        : _question.text.trim();
    try {
      if (widget.mode == LearnerMode.assisted) {
        final confirmed = await widget.confirmer.confirm(
          _email.text,
          _password.text,
        );
        if (confirmed.uid != widget.workerUid) {
          throw const DataException(
            'That is a different account. The worker must sign in with '
            'their own account.',
          );
        }
        await _service.recordAssisted(
          organizationId: widget.organizationId,
          workerUid: widget.workerUid!,
          workerIdToken: confirmed.idToken,
          subject: _subject,
          segments: _isBriefing ? null : _tracker.segments,
          question: question,
        );
      } else {
        var savedOffline = false;
        if (!_isBriefing && _link != null && _declaredExternal) {
          try {
            await _service.declareExternalWatch(
              organizationId: widget.organizationId,
              videoId: _video!.videoId,
              versionId: _video!.versionId,
              language: _language!,
            );
          } on SavedOfflineException {
            savedOffline = true;
          }
        } else if (!_isBriefing && _tracker.segments.isNotEmpty) {
          try {
            await _service.recordPlayback(
              organizationId: widget.organizationId,
              videoId: _video!.videoId,
              versionId: _video!.versionId,
              language: _language!,
              segments: _tracker.segments,
            );
          } on SavedOfflineException {
            savedOffline = true;
          }
        }
        try {
          await _service.acknowledge(
            organizationId: widget.organizationId,
            subject: _subject,
            sharedDevice: _sharedDevice ?? false,
            question: question,
          );
        } on SavedOfflineException {
          savedOffline = true;
        }
        if (savedOffline) {
          if (mounted) {
            _toast(
              'Saved on this phone. It is sent when the signal returns; '
              'the work stays blocked until it arrives.',
            );
          }
          if (mounted) Navigator.of(context).pop(true);
          return;
        }
      }
      if (mounted) {
        _toast('Acknowledged.');
        Navigator.of(context).pop(true);
      }
    } on AppException catch (e) {
      if (mounted) _toast(e.message);
    } finally {
      _password.clear();
      if (mounted) setState(() => _busy = false);
    }
  }

  /// The statements for what is being acknowledged: a video, or — a
  /// separate record — an in-person briefing.
  Map<String, String> get _statements =>
      _isBriefing ? briefingAckStatements : ackStatements;

  /// The English/Kiswahili language this approved video lacks, if any.
  String? get _missingLanguage {
    final video = _video;
    if (_isBriefing || video == null) return null;
    final missing = videoLanguages.where(
      (l) => !video.durations.containsKey(l),
    );
    return missing.isEmpty ? null : missing.first;
  }

  /// Tells the Safety Officer the video is not in a language this person
  /// understands. Their Foreman can brief them in person meanwhile.
  Future<void> _askForLanguage() async {
    try {
      await _service.raiseConcern(
        widget.organizationId,
        _subject,
        null,
        requestedLanguage: _missingLanguage,
      );
      if (mounted) {
        _toast(
          'Sent to the Safety Officer. Ask your Foreman for an in-person '
          'briefing meanwhile.',
        );
      }
    } on AppException catch (e) {
      if (mounted) _toast(e.message);
    }
  }

  Future<void> _raiseConcern() async {
    final controller = TextEditingController();
    final text = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('I cannot confirm this'),
        content: TextField(
          controller: controller,
          maxLines: 4,
          decoration: const InputDecoration(
            labelText: 'What is unclear or wrong?',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(context).pop(controller.text.trim()),
            child: const Text('Send concern'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (text == null || text.isEmpty) return;
    try {
      await _service.raiseConcern(widget.organizationId, _subject, text);
      if (mounted) {
        _toast('Concern sent. The briefing stays outstanding.');
      }
    } on AppException catch (e) {
      if (mounted) _toast(e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final assisted = widget.mode == LearnerMode.assisted;
    final ready =
        _watched &&
        _confirmed.length == _statements.length &&
        (assisted
            ? _email.text.trim().isNotEmpty && _password.text.isNotEmpty
            : _sharedDevice != null);
    return Scaffold(
      appBar: AppBar(title: Text(widget.item.activityName)),
      body: ListView(
        padding: const EdgeInsets.all(AppSpacing.md),
        children: [
          FeatureHeader(
            title: _isBriefing ? 'In-person briefing' : 'Safety video',
            subtitle: assisted
                ? 'For ${widget.workerName ?? 'the worker'} — they confirm '
                      'with their own sign-in'
                : widget.item.siteName,
            icon: _isBriefing ? Icons.record_voice_over : Icons.play_circle,
            color: AppColors.videos,
          ),
          const SizedBox(height: AppSpacing.md),
          if (_isBriefing)
            _BriefingContent(content: widget.alternativeBriefing!.content)
          else ...[
            if ((_video?.languages.length ?? 0) > 1)
              ChoiceList<String>(
                label: 'Language',
                allowDeselect: false,
                items: [
                  for (final l in _video!.languages)
                    ChoiceItem(value: l, title: videoLanguageNames[l] ?? l),
                ],
                selected: _language,
                onChanged: _controller != null
                    ? (_) {}
                    : (v) => setState(() => _language = v),
              ),
            const SizedBox(height: AppSpacing.sm),
            if (_link != null) ...[
              ElevatedButton.icon(
                key: const ValueKey('watch-on-youtube'),
                onPressed: () => launchUrl(
                  Uri.parse(_link!),
                  mode: LaunchMode.externalApplication,
                ),
                icon: const Icon(Icons.open_in_new),
                label: const Text('Watch on YouTube'),
              ),
              const SizedBox(height: AppSpacing.sm),
              if (assisted)
                const Text(
                  'A YouTube video is watched on the worker\'s own device: '
                  'they confirm watching it there themselves.',
                  style: AppTextStyles.bodyMedium,
                )
              else
                MultiChoiceList<String>(
                  label: 'After watching',
                  items: const [
                    ChoiceItem(
                      value: 'watched',
                      title: 'I watched all of this video on YouTube',
                    ),
                  ],
                  selected: {if (_declaredExternal) 'watched'},
                  onChanged: (v) =>
                      setState(() => _declaredExternal = v.contains('watched')),
                ),
            ] else if (_controller == null && _downloadProgress == null)
              ElevatedButton.icon(
                onPressed: _load,
                icon: const Icon(Icons.download),
                label: Text(
                  'Load the ${videoLanguageNames[_language] ?? ''} video',
                ),
              ),
            if (_downloadProgress != null)
              LinearProgressIndicator(value: _downloadProgress),
            if (_error != null)
              Text(
                _error!,
                style: AppTextStyles.bodyMedium.copyWith(
                  color: AppColors.danger,
                ),
              ),
            if (_controller != null) _player(_controller!),
            const SizedBox(height: AppSpacing.sm),
            if (_link == null) LinearProgressIndicator(value: _coverage),
            if (_link == null || _watched)
              Text(
                _watched
                    ? 'Watched — you can now acknowledge it.'
                    : context.l10n.vidWatchToEnd((_coverage * 100).floor()),
                style: AppTextStyles.bodyMedium,
              ),
          ],
          if (_watched) ...[
            const SizedBox(height: AppSpacing.lg),
            MultiChoiceList<String>(
              label: assisted
                  ? 'The worker confirms each statement'
                  : 'Confirm each statement',
              items: [
                for (final e in _statements.entries)
                  ChoiceItem(value: e.key, title: e.value),
              ],
              selected: _confirmed,
              onChanged: (v) => setState(() {
                _confirmed
                  ..clear()
                  ..addAll(v);
              }),
            ),
            TextField(
              controller: _question,
              maxLines: 2,
              decoration: const InputDecoration(
                labelText: 'A question (optional)',
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            if (assisted) ...[
              const Text(
                'The worker signs in with their OWN email and password to '
                'confirm this is their acknowledgement. Nothing is saved on '
                'this phone.',
                style: AppTextStyles.bodyMedium,
              ),
              TextField(
                controller: _email,
                keyboardType: TextInputType.emailAddress,
                decoration: const InputDecoration(labelText: "Worker's email"),
                onChanged: (_) => setState(() {}),
              ),
              TextField(
                controller: _password,
                obscureText: true,
                decoration: const InputDecoration(
                  labelText: "Worker's password",
                ),
                onChanged: (_) => setState(() {}),
              ),
            ] else
              ChoiceList<bool>(
                label: 'Which device is this?',
                allowDeselect: false,
                items: const [
                  ChoiceItem(value: false, title: 'My own phone'),
                  ChoiceItem(
                    value: true,
                    title: 'A shared site device I signed in to',
                  ),
                ],
                selected: _sharedDevice,
                onChanged: (v) => setState(() => _sharedDevice = v),
              ),
            const SizedBox(height: AppSpacing.md),
            ElevatedButton.icon(
              onPressed: ready && !_busy ? _acknowledge : null,
              icon: const Icon(Icons.verified),
              label: const Text('Acknowledge'),
            ),
          ],
          if (!assisted) ...[
            const SizedBox(height: AppSpacing.sm),
            TextButton.icon(
              onPressed: _raiseConcern,
              icon: const Icon(Icons.help_outline),
              label: const Text('I cannot confirm this — raise a concern'),
            ),
            if (_missingLanguage != null)
              TextButton.icon(
                onPressed: _askForLanguage,
                icon: const Icon(Icons.translate),
                label: Text(
                  'I need it in ${videoLanguageNames[_missingLanguage]}',
                ),
              ),
          ],
        ],
      ),
    );
  }

  Widget _player(VideoPlayerController controller) => Column(
    children: [
      AspectRatio(
        aspectRatio: controller.value.aspectRatio == 0
            ? 16 / 9
            : controller.value.aspectRatio,
        child: VideoPlayer(controller),
      ),
      Row(
        children: [
          IconButton(
            tooltip: controller.value.isPlaying ? 'Pause' : 'Play',
            icon: Icon(
              controller.value.isPlaying ? Icons.pause : Icons.play_arrow,
            ),
            onPressed: () => controller.value.isPlaying
                ? controller.pause()
                : controller.play(),
          ),
          Expanded(
            child: VideoProgressIndicator(controller, allowScrubbing: true),
          ),
        ],
      ),
    ],
  );
}

/// The approved hazards and controls an alternative briefing covered.
class _BriefingContent extends StatelessWidget {
  const _BriefingContent({required this.content});
  final Map<Object?, Object?>? content;

  @override
  Widget build(BuildContext context) {
    final c = content ?? const {};
    final ahas = (c['ahas'] as List?) ?? const [];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AccentCard(
          color: AppColors.videos,
          icon: Icons.record_voice_over,
          title: c['name'] as String? ?? '',
          body:
              'You were briefed in person on this activity because its video is '
              'still being prepared. Acknowledging this does NOT mark any video '
              'as watched.',
        ),
        for (final aha in ahas)
          if (aha is Map)
            for (final hazard in (aha['hazards'] as List?) ?? const [])
              if (hazard is Map) ...[
                const SizedBox(height: AppSpacing.sm),
                HazardCard(text: '${hazard['description'] ?? ''}'),
                for (final control in (hazard['controls'] as List?) ?? const [])
                  if (control is Map)
                    Padding(
                      padding: const EdgeInsets.only(top: AppSpacing.sm),
                      child: SafetyControlCard(
                        text: '${control['description'] ?? ''}',
                      ),
                    ),
              ],
      ],
    );
  }
}
