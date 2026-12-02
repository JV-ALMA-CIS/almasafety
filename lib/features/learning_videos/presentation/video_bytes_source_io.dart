import 'dart:io';
import 'dart:typed_data';

import 'package:video_player/video_player.dart';

/// A player for downloaded video [bytes] (Android/desktop): written to a
/// private temporary file that [release] deletes. The file never outlives
/// the screen — offline video download is deferred.
Future<({VideoPlayerController controller, Future<void> Function() release})>
videoControllerFromBytes(Uint8List bytes, String contentType) async {
  final extension = contentType == 'video/webm' ? 'webm' : 'mp4';
  final directory = await Directory.systemTemp.createTemp('jva-video-');
  final file = File('${directory.path}/lesson.$extension');
  await file.writeAsBytes(bytes, flush: true);
  final controller = VideoPlayerController.file(file);
  return (
    controller: controller,
    release: () async {
      await controller.dispose();
      try {
        await directory.delete(recursive: true);
      } catch (_) {}
    },
  );
}
