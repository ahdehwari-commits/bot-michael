import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:michael_mobile/services/michael_color_vision.dart';

RgbFrame frame(int width, int height, RgbColor background, void Function(Uint8List p) paint) {
  final bytes = Uint8List(width * height * 3);
  for (var i = 0; i < width * height; i++) {
    bytes[i * 3] = background.r;
    bytes[i * 3 + 1] = background.g;
    bytes[i * 3 + 2] = background.b;
  }
  paint(bytes);
  return RgbFrame(width: width, height: height, pixels: bytes);
}

void rect(Uint8List p, int width, int left, int top, int right, int bottom, RgbColor c) {
  for (var y = top; y <= bottom; y++) {
    for (var x = left; x <= right; x++) {
      final i = (y * width + x) * 3;
      p[i] = c.r; p[i + 1] = c.g; p[i + 2] = c.b;
    }
  }
}

void main() {
  const analyzer = MichaelColorVisionAnalyzer();
  const red = RgbColor(230, 25, 25);

  test('samples the center patch', () {
    final f = frame(8, 8, const RgbColor(0, 0, 0), (p) => rect(p, 8, 3, 3, 4, 4, red));
    final sampled = analyzer.sampleCenter(f, radius: 0);
    expect(sampled.r, 230);
    expect(sampled.g, 25);
  });

  test('detects a colored line and reports left/right offset', () {
    final f = frame(64, 48, const RgbColor(20, 20, 20), (p) => rect(p, 64, 43, 20, 46, 47, red));
    final result = analyzer.analyzeLine(f, const ColorTarget(color: red));
    expect(result.found, isTrue);
    expect(result.offsetX, greaterThan(0.25));
    expect(result.pixelCount, greaterThan(20));
  });

  test('stops reporting when line is absent', () {
    final f = frame(64, 48, const RgbColor(20, 20, 20), (_) {});
    expect(analyzer.analyzeLine(f, const ColorTarget(color: red)).found, isFalse);
  });

  test('detects a compact ball-like colored blob', () {
    final f = frame(64, 48, const RgbColor(20, 20, 20), (p) => rect(p, 64, 28, 18, 35, 25, red));
    final result = analyzer.analyzeBall(f, const ColorTarget(color: red));
    expect(result.found, isTrue);
    expect(result.centerX, closeTo(31.5, 1));
    expect(result.quality, greaterThan(0.8));
  });

  test('does not classify a long stripe as a ball', () {
    final f = frame(64, 48, const RgbColor(20, 20, 20), (p) => rect(p, 64, 5, 25, 58, 27, red));
    expect(analyzer.analyzeBall(f, const ColorTarget(color: red)).found, isFalse);
  });
}
