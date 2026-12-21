import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'michael_startup_diagnostics.dart';

/// Local, opt-in visual sample store. It does not train or modify model weights.
class MichaelVisionSampleStore {
  Future<Uint8List> crop({
    required String imagePath,
    required Rect box,
    double paddingFraction = 0.08,
  }) async {
    final bytes = await File(imagePath).readAsBytes();
    final codec = await ui.instantiateImageCodec(bytes);
    final frame = await codec.getNextFrame();
    final image = frame.image;
    try {
      final padX = box.width * paddingFraction;
      final padY = box.height * paddingFraction;
      final left = (box.left - padX).clamp(0.0, image.width.toDouble());
      final top = (box.top - padY).clamp(0.0, image.height.toDouble());
      final right = (box.right + padX).clamp(0.0, image.width.toDouble());
      final bottom = (box.bottom + padY).clamp(0.0, image.height.toDouble());
      final source = Rect.fromLTRB(left, top, right, bottom);
      if (source.width < 2 || source.height < 2) {
        throw Exception('کادر انتخاب‌شده خارج از محدوده عکس یا بسیار کوچک است.');
      }
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);
      final outputWidth = source.width.round();
      final outputHeight = source.height.round();
      canvas.drawImageRect(
        image,
        source,
        Rect.fromLTWH(0, 0, outputWidth.toDouble(), outputHeight.toDouble()),
        Paint()..filterQuality = FilterQuality.high,
      );
      final picture = recorder.endRecording();
      final cropped = await picture.toImage(outputWidth, outputHeight);
      try {
        final data = await cropped.toByteData(format: ui.ImageByteFormat.png);
        if (data == null) throw Exception('ساخت تصویر برش‌خورده ناموفق بود.');
        return data.buffer.asUint8List();
      } finally {
        cropped.dispose();
        picture.dispose();
      }
    } finally {
      image.dispose();
      codec.dispose();
    }
  }

  Future<String> saveSample({
    required Uint8List pngBytes,
    required String label,
    required String sourceLabel,
    required Rect sourceBox,
  }) async {
    await MichaelStartupDiagnostics.mark('VISION-PATH-631', 'Before getApplicationDocumentsDirectory for vision samples');
    final root = await getApplicationDocumentsDirectory();
    await MichaelStartupDiagnostics.mark('VISION-PATH-632', 'Application documents directory ready for vision samples');
    final directory = Directory('${root.path}/michael_vision_samples');
    await directory.create(recursive: true);
    final id = DateTime.now().microsecondsSinceEpoch.toString();
    final imageName = '$id.png';
    await File('${directory.path}/$imageName').writeAsBytes(pngBytes, flush: true);
    final indexFile = File('${directory.path}/samples.json');
    List<dynamic> entries = [];
    if (await indexFile.exists()) {
      try {
        final decoded = jsonDecode(await indexFile.readAsString());
        if (decoded is List) entries = decoded;
      } catch (_) {
        // Preserve the image; start a recoverable index if the old index is malformed.
      }
    }
    entries.add({
      'id': id,
      'label': label.trim(),
      'sourceLabel': sourceLabel,
      'image': imageName,
      'box': {
        'left': sourceBox.left,
        'top': sourceBox.top,
        'width': sourceBox.width,
        'height': sourceBox.height,
      },
      'createdAt': DateTime.now().toUtc().toIso8601String(),
      'status': 'user-approved-example',
      'trainsModelWeights': false,
    });
    await indexFile.writeAsString(jsonEncode(entries), flush: true);
    return '${directory.path}/$imageName';
  }
}
