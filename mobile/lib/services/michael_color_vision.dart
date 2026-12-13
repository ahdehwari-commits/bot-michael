import 'dart:math' as math;
import 'dart:typed_data';

class RgbColor {
  const RgbColor(this.r, this.g, this.b);
  final int r;
  final int g;
  final int b;
}

class RgbFrame {
  const RgbFrame({required this.width, required this.height, required this.pixels})
      : assert(pixels.length == width * height * 3);
  final int width;
  final int height;
  final Uint8List pixels;

  RgbColor pixelAt(int x, int y) {
    final i = (y * width + x) * 3;
    return RgbColor(pixels[i], pixels[i + 1], pixels[i + 2]);
  }
}

class ColorTarget {
  const ColorTarget({
    required this.color,
    this.tolerance = 42,
    this.hueToleranceDegrees = 20,
    this.minimumSaturation = 0.20,
    this.minimumValue = 0.12,
  });
  final RgbColor color;
  final int tolerance;
  final double hueToleranceDegrees;
  final double minimumSaturation;
  final double minimumValue;
}

class ColorTrackObservation {
  const ColorTrackObservation({
    required this.found,
    required this.centerX,
    required this.centerY,
    required this.offsetX,
    required this.pixelCount,
    required this.boundsLeft,
    required this.boundsTop,
    required this.boundsRight,
    required this.boundsBottom,
    required this.quality,
  });

  final bool found;
  final double centerX;
  final double centerY;
  /// Horizontal displacement from image center in [-1, 1].
  final double offsetX;
  final int pixelCount;
  final int boundsLeft;
  final int boundsTop;
  final int boundsRight;
  final int boundsBottom;
  final double quality;

  static const missing = ColorTrackObservation(
    found: false,
    centerX: 0,
    centerY: 0,
    offsetX: 0,
    pixelCount: 0,
    boundsLeft: 0,
    boundsTop: 0,
    boundsRight: 0,
    boundsBottom: 0,
    quality: 0,
  );
}

class MichaelColorVisionAnalyzer {
  const MichaelColorVisionAnalyzer();

  RgbColor sampleCenter(RgbFrame frame, {int radius = 2}) {
    final cx = frame.width ~/ 2;
    final cy = frame.height ~/ 2;
    var r = 0, g = 0, b = 0, count = 0;
    for (var y = math.max(0, cy - radius).toInt(); y <= math.min(frame.height - 1, cy + radius).toInt(); y++) {
      for (var x = math.max(0, cx - radius).toInt(); x <= math.min(frame.width - 1, cx + radius).toInt(); x++) {
        final c = frame.pixelAt(x, y);
        r += c.r; g += c.g; b += c.b; count++;
      }
    }
    if (count == 0) return const RgbColor(0, 0, 0);
    return RgbColor(r ~/ count, g ~/ count, b ~/ count);
  }

  ColorTrackObservation analyzeLine(RgbFrame frame, ColorTarget target) {
    final startY = (frame.height * 0.42).floor();
    var sumX = 0.0, sumY = 0.0, hits = 0, activeRows = 0;
    var minX = frame.width, minY = frame.height, maxX = -1, maxY = -1;
    for (var y = startY; y < frame.height; y++) {
      var rowHits = 0;
      for (var x = 0; x < frame.width; x++) {
        if (!_matches(frame.pixelAt(x, y), target)) continue;
        rowHits++;
        hits++;
        sumX += x;
        sumY += y;
        minX = math.min(minX, x).toInt();
        maxX = math.max(maxX, x).toInt();
        minY = math.min(minY, y).toInt();
        maxY = math.max(maxY, y).toInt();
      }
      if (rowHits >= math.max(2, (frame.width * 0.025).round())) activeRows++;
    }
    final minimumHits = math.max(8, (frame.width * frame.height * 0.004).round());
    if (hits < minimumHits || activeRows < 3) return ColorTrackObservation.missing;
    final centerX = sumX / hits;
    final centerY = sumY / hits;
    final quality = (activeRows / (frame.height - startY)).clamp(0.0, 1.0);
    return ColorTrackObservation(
      found: true,
      centerX: centerX,
      centerY: centerY,
      offsetX: ((centerX / (frame.width - 1)) * 2 - 1).clamp(-1.0, 1.0).toDouble(),
      pixelCount: hits,
      boundsLeft: minX,
      boundsTop: minY,
      boundsRight: maxX,
      boundsBottom: maxY,
      quality: quality.toDouble(),
    );
  }

  ColorTrackObservation analyzeBall(RgbFrame frame, ColorTarget target) {
    final total = frame.width * frame.height;
    final visited = Uint8List(total);
    final queue = List<int>.filled(total, 0);
    var best = <int>[];
    var bestLeft = 0, bestTop = 0, bestRight = 0, bestBottom = 0;

    for (var start = 0; start < total; start++) {
      if (visited[start] != 0) continue;
      visited[start] = 1;
      final sx = start % frame.width, sy = start ~/ frame.width;
      if (!_matches(frame.pixelAt(sx, sy), target)) continue;
      var head = 0, tail = 0;
      queue[tail++] = start;
      var minX = sx, maxX = sx, minY = sy, maxY = sy;
      var sumX = 0, sumY = 0;
      final component = <int>[];
      while (head < tail) {
        final index = queue[head++];
        final x = index % frame.width, y = index ~/ frame.width;
        component.add(index);
        sumX += x; sumY += y;
        minX = math.min(minX, x); maxX = math.max(maxX, x);
        minY = math.min(minY, y); maxY = math.max(maxY, y);
        final neighbors = <int>[
          if (x > 0) index - 1,
          if (x + 1 < frame.width) index + 1,
          if (y > 0) index - frame.width,
          if (y + 1 < frame.height) index + frame.width,
        ];
        for (final next in neighbors) {
          if (visited[next] != 0) continue;
          visited[next] = 1;
          final nx = next % frame.width, ny = next ~/ frame.width;
          if (_matches(frame.pixelAt(nx, ny), target)) queue[tail++] = next;
        }
      }
      final w = maxX - minX + 1, h = maxY - minY + 1;
      final ratio = w / h;
      if (component.length < 5 || ratio < 0.45 || ratio > 2.2) continue;
      if (component.length > best.length) {
        best = component;
        bestLeft = minX; bestTop = minY; bestRight = maxX; bestBottom = maxY;
      }
    }
    if (best.isEmpty) return ColorTrackObservation.missing;
    var sumX = 0, sumY = 0;
    for (final index in best) {
      sumX += index % frame.width;
      sumY += index ~/ frame.width;
    }
    final centerX = sumX / best.length, centerY = sumY / best.length;
    final quality = (best.length / ((bestRight - bestLeft + 1) * (bestBottom - bestTop + 1))).clamp(0.0, 1.0);
    return ColorTrackObservation(
      found: true,
      centerX: centerX,
      centerY: centerY,
      offsetX: ((centerX / (frame.width - 1)) * 2 - 1).clamp(-1.0, 1.0).toDouble(),
      pixelCount: best.length,
      boundsLeft: bestLeft,
      boundsTop: bestTop,
      boundsRight: bestRight,
      boundsBottom: bestBottom,
      quality: quality.toDouble(),
    );
  }

  bool _matches(RgbColor color, ColorTarget target) {
    final targetHsv = _hsv(target.color), pixelHsv = _hsv(color);
    if (targetHsv.$2 >= target.minimumSaturation) {
      if (pixelHsv.$2 < target.minimumSaturation || pixelHsv.$3 < target.minimumValue) return false;
      final rawHue = (targetHsv.$1 - pixelHsv.$1).abs();
      final hueDelta = math.min(rawHue, 360 - rawHue).toDouble();
      return hueDelta <= target.hueToleranceDegrees &&
          (targetHsv.$2 - pixelHsv.$2).abs() <= 0.55 &&
          (targetHsv.$3 - pixelHsv.$3).abs() <= 0.55;
    }
    final dr = color.r - target.color.r, dg = color.g - target.color.g, db = color.b - target.color.b;
    return dr * dr + dg * dg + db * db <= target.tolerance * target.tolerance * 3;
  }

  (double, double, double) _hsv(RgbColor color) {
    final r = color.r / 255, g = color.g / 255, b = color.b / 255;
    final maxV = math.max(r, math.max(g, b)).toDouble(), minV = math.min(r, math.min(g, b)).toDouble();
    final delta = maxV - minV;
    var hue = 0.0;
    if (delta != 0) {
      if (maxV == r) hue = 60 * (((g - b) / delta) % 6);
      else if (maxV == g) hue = 60 * (((b - r) / delta) + 2);
      else hue = 60 * (((r - g) / delta) + 4);
    }
    if (hue < 0) hue += 360;
    final saturation = maxV == 0 ? 0.0 : delta / maxV;
    return (hue, saturation, maxV);
  }
}
