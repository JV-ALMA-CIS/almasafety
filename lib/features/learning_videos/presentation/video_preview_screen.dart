import 'dart:async';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:video_player/video_player.dart';

import '../../../core/errors/app_exception.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/widgets/feature_header.dart';
import '../data/video_service.dart';
import '../domain/video_models.dart';
import 'learning_player_screen.dart' show VideoBytesPlayerBuilder;
import 'video_bytes_source.dart';

/// Plays one language of one video version IN THE PLATFORM — the library
/// for every account, and the Admin's / Safety Officer's check before and
/// after approval. An uploaded file streams through the server
/// (`readVideoChunk`, which applies who may watch what); a YouTube video
/// opens on YouTube.
///
/// Watching here is VIEWING ONLY: it never records a briefing as watched or
/// acknowledged — that happens in Briefings, with its own record.
class VideoPreviewScreen extends StatefulWidget {
  const VideoPreviewScreen({
    super.key,
    required this.organizationId,
    required this.videoId,
    required this.versionId,
    required this.title,
    required this.language,
    this.youTubeUrl,
    this.service,
    this.playerBuilder = videoControllerFromBytes,
  });

  final String organizationId;
  final String videoId;
  final String versionId;
  final String title;
  final String language;

  /// Set when this language is a YouTube link, not an uploaded file.
  final String? youTubeUrl;
  final VideoService? service;
  final VideoBytesPlayerBuilder playerBuilder;

  @override
  State<VideoPreviewScreen> createState() => _VideoPreviewScreenState();
}

class _VideoPreviewScreenState extends State<VideoPreviewScreen> {
  late final VideoService _service = widget.service ?? VideoService();
  VideoPlayerController? _controller;
  Future<void> Function()? _release;
  double? _progress;
  String? _error;

  @override
  void initState() {
    super.initState();
    if (widget.youTubeUrl == null) unawaited(_load());
  }

  @override
  void dispose() {
    final release = _release;
    if (release != null) unawaited(release());
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _progress = 0;
      _error = null;
    });
    try {
      final file = await _service.download(
        organizationId: widget.organizationId,
        videoId: widget.videoId,
        versionId: widget.versionId,
        language: widget.language,
        onProgress: (p) {
          if (mounted) setState(() => _progress = p);
        },
      );
      final player = await widget.playerBuilder(file.bytes, file.contentType);
      await player.controller.initialize();
      player.controller.addListener(() {
        if (mounted) setState(() {});
      });
      if (!mounted) {
        await player.release();
        return;
      }
      setState(() {
        _controller = player.controller;
        _release = player.release;
        _progress = null;
      });
      await player.controller.play();
    } on AppException catch (e) {
      if (mounted) {
        setState(() {
          _error = e.message;
          _progress = null;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _error = 'The video could not be played on this device.';
          _progress = null;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    final link = widget.youTubeUrl;
    return Scaffold(
      appBar: AppBar(title: Text(widget.title)),
      body: ListView(
        padding: const EdgeInsets.all(AppSpacing.md),
        children: [
          FeatureHeader(
            title: widget.title,
            subtitle: videoLanguageNames[widget.language] ?? widget.language,
            icon: Icons.play_circle,
            color: AppColors.videos,
          ),
          const SizedBox(height: AppSpacing.md),
          if (link != null) ...[
            ElevatedButton.icon(
              key: const ValueKey('preview-youtube'),
              onPressed: () => launchUrl(
                Uri.parse(link),
                mode: LaunchMode.externalApplication,
              ),
              icon: const Icon(Icons.open_in_new),
              label: const Text('Watch on YouTube'),
            ),
          ] else ...[
            if (_progress != null) ...[
              LinearProgressIndicator(
                key: const ValueKey('preview-loading'),
                value: _progress == 0 ? null : _progress,
              ),
              const SizedBox(height: AppSpacing.xs),
              const Text('Loading the video…', style: AppTextStyles.bodyMedium),
            ],
            if (_error != null) ...[
              Text(
                _error!,
                key: const ValueKey('preview-error'),
                style: AppTextStyles.bodyMedium.copyWith(
                  color: AppColors.danger,
                ),
              ),
              TextButton.icon(
                onPressed: _load,
                icon: const Icon(Icons.refresh),
                label: const Text('Retry'),
              ),
            ],
            if (controller != null) ...[
              AspectRatio(
                aspectRatio: controller.value.aspectRatio == 0
                    ? 16 / 9
                    : controller.value.aspectRatio,
                child: VideoPlayer(controller),
              ),
              Row(
                children: [
                  IconButton(
                    key: const ValueKey('preview-play-pause'),
                    tooltip: controller.value.isPlaying ? 'Pause' : 'Play',
                    icon: Icon(
                      controller.value.isPlaying
                          ? Icons.pause
                          : Icons.play_arrow,
                    ),
                    onPressed: () => controller.value.isPlaying
                        ? controller.pause()
                        : controller.play(),
                  ),
                  Expanded(
                    child: VideoProgressIndicator(
                      controller,
                      allowScrubbing: true,
                    ),
                  ),
                ],
              ),
            ],
          ],
          const SizedBox(height: AppSpacing.md),
          const Text(
            'Watching here does not complete a briefing. Assigned briefings '
            'are watched and acknowledged in Briefings.',
            style: AppTextStyles.bodyMedium,
          ),
        ],
      ),
    );
  }
}
