import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

/// Captures a Flutter [RepaintBoundary] as a high-DPI PNG image and shares it
/// using the native platform share sheet (Messenger, WhatsApp, Viber, etc.).
class ShareCardService {
  const ShareCardService._();

  static Future<void> shareRepaintBoundary({
    required GlobalKey boundaryKey,
    required String fileName,
    String? subject,
    String? text,
    double pixelRatio = 3.0,
  }) async {
    final renderObject = boundaryKey.currentContext?.findRenderObject();
    if (renderObject is! RenderRepaintBoundary) {
      throw StateError('Share card boundary is not ready to capture.');
    }

    final ui.Image image = await renderObject.toImage(pixelRatio: pixelRatio);
    final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
    if (byteData == null) {
      throw StateError('Failed to encode recap image as PNG.');
    }

    final dir = await getTemporaryDirectory();
    final safeName = fileName.endsWith('.png') ? fileName : '$fileName.png';
    final file = File('${dir.path}/$safeName');
    await file.writeAsBytes(byteData.buffer.asUint8List());

    await SharePlus.instance.share(
      ShareParams(
        files: [XFile(file.path)],
        subject: subject,
        text: text,
      ),
    );
  }
}
