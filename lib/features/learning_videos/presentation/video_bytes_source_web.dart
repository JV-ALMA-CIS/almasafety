import 'dart:js_interop';
import 'dart:typed_data';

import 'package:video_player/video_player.dart';
import 'package:web/web.dart' as web;

/// A player for downloaded video [bytes] (web): an in-memory blob URL that
/// [release] revokes. Nothing is cached by the browser.
Future<({VideoPlayerController controller, Future<void> Function() release})>
videoControllerFromBytes(Uint8List bytes, String contentType) async {
  final blob = web.Blob(
    [bytes.toJS].toJS,
    web.BlobPropertyBag(type: contentType),
  );
  final url = web.URL.createObjectURL(blob);
  final controller = VideoPlayerController.networkUrl(Uri.parse(url));
  return (
    controller: controller,
    release: () async {
      await controller.dispose();
      web.URL.revokeObjectURL(url);
    },
  );
}
