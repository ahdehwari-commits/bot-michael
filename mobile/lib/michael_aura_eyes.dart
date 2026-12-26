import 'dart:math' as math;

import 'package:flutter/material.dart';

enum MichaelAuraEyeMood { idle, listening, thinking, speaking }

/// Michael's face: only luminous eyes, eyebrows and mouth.
/// Everything is drawn locally; no image assets or network calls are needed.
class MichaelAuraEyes extends StatefulWidget {
  const MichaelAuraEyes({
    super.key,
    required this.enabled,
    required this.mood,
    this.mouthShape = 'rest',
  });

  final bool enabled;
  final MichaelAuraEyeMood mood;
  final String mouthShape;

  @override
  State<MichaelAuraEyes> createState() => _MichaelAuraEyesState();
}

class _MichaelAuraEyesState extends State<MichaelAuraEyes>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 3600),
    );
    if (widget.enabled) _controller.repeat();
  }

  @override
  void didUpdateWidget(covariant MichaelAuraEyes oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.enabled && !_controller.isAnimating) {
      _controller.repeat();
    } else if (!widget.enabled && _controller.isAnimating) {
      _controller.stop();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, child) => CustomPaint(
          painter: _MichaelFacePainter(
            phase: widget.enabled ? _controller.value : 0.12,
            mood: widget.mood,
            mouthShape: widget.mouthShape,
            enabled: widget.enabled,
          ),
          child: const SizedBox.expand(),
        ),
      ),
    );
  }
}

class _MichaelFacePainter extends CustomPainter {
  const _MichaelFacePainter({
    required this.phase,
    required this.mood,
    required this.mouthShape,
    required this.enabled,
  });

  final double phase;
  final MichaelAuraEyeMood mood;
  final String mouthShape;
  final bool enabled;

  static const Color _cyan = Color(0xFF00EFFF);
  static const Color _blue = Color(0xFF168BFF);
  static const Color _deep = Color(0xFF00111F);

  double get _energy => switch (mood) {
        MichaelAuraEyeMood.idle => 0.82,
        MichaelAuraEyeMood.listening => 1.08,
        MichaelAuraEyeMood.thinking => 0.88,
        MichaelAuraEyeMood.speaking => 1.22,
      };

  double _blink(double t, double center, double width) {
    final d = (t - center).abs();
    return (1 - d / width).clamp(0.0, 1.0);
  }

  void _glowPath(Canvas canvas, Path path, Color color, double width,
      double blur, double opacity) {
    canvas.drawPath(
      path,
      Paint()
        ..color = color.withOpacity(opacity)
        ..style = PaintingStyle.stroke
        ..strokeWidth = width
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, blur),
    );
    canvas.drawPath(
      path,
      Paint()
        ..color = color.withOpacity((opacity + 0.25).clamp(0.0, 1.0))
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(1.0, width * 0.42)
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final w = size.width;
    final h = size.height;
    final t = phase;
    final energy = enabled ? _energy * (0.82 + 0.18 * math.sin(t * math.pi * 2)) : 0.16;
    final blink = enabled
        ? math.max(_blink(t, 0.16, 0.022), _blink(t, 0.69, 0.022))
        : 0.0;

    // Mood changes gaze and brow expression without changing the face layout.
    final gazeX = switch (mood) {
      MichaelAuraEyeMood.thinking => math.sin(t * math.pi * 2) * 0.075,
      MichaelAuraEyeMood.listening => 0.0,
      MichaelAuraEyeMood.speaking => math.sin(t * math.pi * 4) * 0.025,
      MichaelAuraEyeMood.idle => math.sin(t * math.pi * 2) * 0.035,
    };
    final gazeY = mood == MichaelAuraEyeMood.thinking ? -0.055 : 0.0;

    _drawEye(canvas, Offset(w * 0.285, h * 0.56), w * 0.31, h * 0.53,
        blink, gazeX, gazeY, energy);
    _drawEye(canvas, Offset(w * 0.715, h * 0.56), w * 0.31, h * 0.53,
        blink, gazeX, gazeY, energy);

    _drawBrow(canvas, Offset(w * 0.285, h * 0.205), w * 0.30, h * 0.12,
        energy, mood, true, t);
    _drawBrow(canvas, Offset(w * 0.715, h * 0.205), w * 0.30, h * 0.12,
        energy, mood, false, t);

    _drawMouth(canvas, Offset(w * 0.5, h * 0.91), w, h, energy, mouthShape);
  }

  void _drawEye(
    Canvas canvas,
    Offset center,
    double eyeWidth,
    double eyeHeight,
    double blink,
    double gazeX,
    double gazeY,
    double energy,
  ) {
    // Match the reference: large, rounded glass eyes rather than neon dots.
    final eyeRect = Rect.fromCenter(
      center: center,
      width: eyeWidth * 1.10,
      height: eyeHeight * 1.08 * (1 - blink * 0.94),
    );
    final eyePath = Path()..addOval(eyeRect);
    canvas.save();
    canvas.clipPath(eyePath);

    canvas.drawOval(
      eyeRect,
      Paint()
        ..shader = const RadialGradient(
          center: Alignment(-0.28, -0.36),
          radius: 1.05,
          colors: [
            Color(0xFFFFFFFF),
            Color(0xFFEAF7FF),
            Color(0xFFB7D9EC),
            Color(0xFF5C91B5),
          ],
          stops: [0.0, 0.48, 0.82, 1.0],
        ).createShader(eyeRect),
    );

    final irisCenter = Offset(
      center.dx + gazeX * eyeWidth * 0.72,
      center.dy + gazeY * eyeHeight * 0.72,
    );
    final irisRadius = eyeWidth * 0.365;
    final irisRect = Rect.fromCircle(center: irisCenter, radius: irisRadius);
    canvas.drawCircle(
      irisCenter,
      irisRadius,
      Paint()
        ..shader = const RadialGradient(
          colors: [
            Color(0xFF061323),
            Color(0xFF063D68),
            Color(0xFF087FC0),
            Color(0xFF24DDF5),
            Color(0xFF07518A),
          ],
          stops: [0.0, 0.28, 0.62, 0.88, 1.0],
        ).createShader(irisRect),
    );

    // Fine radial iris fibres create the detailed blue iris from the reference.
    for (var i = 0; i < 112; i++) {
      final angle = i * math.pi * 2 / 112;
      final variation = (math.sin(i * 17.31) + 1) * 0.5;
      final direction = Offset(math.cos(angle), math.sin(angle));
      final inner = irisCenter + direction * (irisRadius * (0.39 + 0.09 * variation));
      final outer = irisCenter + direction * (irisRadius * (0.78 + 0.16 * variation));
      canvas.drawLine(
        inner,
        outer,
        Paint()
          ..color = (i.isEven
                  ? const Color(0xFF9CFBFF)
                  : const Color(0xFF1689D8))
              .withOpacity(0.30 + variation * 0.42)
          ..strokeWidth = math.max(0.55, irisRadius * 0.022)
          ..strokeCap = StrokeCap.round,
      );
    }

    canvas.drawCircle(
      irisCenter,
      irisRadius * 0.94,
      Paint()
        ..color = const Color(0xFF6CEBFF).withOpacity(0.9)
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(0.8, irisRadius * 0.025),
    );
    canvas.drawCircle(
      irisCenter,
      irisRadius * 0.39,
      Paint()..color = const Color(0xFF01040A),
    );

    // Corneal glass sheen and crisp catchlights.
    canvas.drawCircle(
      irisCenter,
      irisRadius,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(-0.58, -0.66),
          radius: 1.15,
          colors: [
            Colors.white.withOpacity(0.38),
            Colors.white.withOpacity(0.08),
            Colors.transparent,
          ],
          stops: const [0.0, 0.35, 1.0],
        ).createShader(irisRect),
    );
    canvas.drawOval(
      Rect.fromCenter(
        center: irisCenter.translate(-irisRadius * 0.31, -irisRadius * 0.39),
        width: irisRadius * 0.34,
        height: irisRadius * 0.22,
      ),
      Paint()..color = Colors.white.withOpacity(0.96),
    );
    canvas.drawCircle(
      irisCenter.translate(irisRadius * 0.30, irisRadius * 0.20),
      irisRadius * 0.075,
      Paint()..color = Colors.white.withOpacity(0.88),
    );
    canvas.restore();

    // Thin cyan rim and delicate upper eyelid, not a glowing filled dot.
    canvas.drawOval(
      eyeRect,
      Paint()
        ..color = _blue.withOpacity(0.82)
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(1.0, eyeWidth * 0.018),
    );
    final upperLid = Path()
      ..moveTo(eyeRect.left + eyeRect.width * 0.035, center.dy)
      ..quadraticBezierTo(
        center.dx,
        eyeRect.top - eyeRect.height * 0.035,
        eyeRect.right - eyeRect.width * 0.035,
        center.dy,
      );
    _glowPath(canvas, upperLid, _cyan, math.max(0.8, eyeWidth * 0.012), 3.2,
        0.42 * energy);
  }

  void _drawBrow(
    Canvas canvas,
    Offset center,
    double width,
    double height,
    double energy,
    MichaelAuraEyeMood mood,
    bool left,
    double phase,
  ) {
    final speechLift = mood == MichaelAuraEyeMood.speaking
        ? height * (0.025 + 0.055 * (0.5 + 0.5 * math.sin(phase * math.pi * 8)))
        : 0.0;
    final raise = mood == MichaelAuraEyeMood.listening ? height * 0.12 : speechLift;
    final innerTilt = mood == MichaelAuraEyeMood.thinking ? height * 0.20 : 0.0;
    final path = Path();
    if (left) {
      path.moveTo(center.dx - width * 0.48, center.dy + raise);
      path.cubicTo(
        center.dx - width * 0.18, center.dy - height * 0.88 - raise,
        center.dx + width * 0.18, center.dy - height * 0.92 + innerTilt,
        center.dx + width * 0.48, center.dy - height * 0.12 + innerTilt,
      );
    } else {
      path.moveTo(center.dx - width * 0.48, center.dy - height * 0.12 + innerTilt);
      path.cubicTo(
        center.dx - width * 0.18, center.dy - height * 0.92 + innerTilt,
        center.dx + width * 0.18, center.dy - height * 0.88 - raise,
        center.dx + width * 0.48, center.dy + raise,
      );
    }
    _glowPath(canvas, path, _cyan, math.max(1.8, width * 0.070), 5.5, 0.82 * energy);
  }

  void _drawMouth(
    Canvas canvas,
    Offset center,
    double width,
    double height,
    double energy,
    String shape,
  ) {
    final speaking = shape != 'rest';
    // These shapes are selected from the Piper phoneme stream during playback.
    final open = switch (shape) {
      'closed' => 0.012,
      'round' => 0.105,
      'wide' => 0.060,
      'teeth' => 0.045,
      'back' => 0.085,
      'open' => 0.175,
      'soft' => 0.075,
      _ => 0.0,
    };
    final mouthWidth = width * (shape == 'round' ? 0.17 : shape == 'wide' ? 0.29 : 0.255);
    final mouthHeight = height * (speaking ? 0.035 + open : 0.035);
    final rect = Rect.fromCenter(
      center: center.translate(0, -height * 0.015),
      width: mouthWidth,
      height: math.max(mouthHeight, 1.0),
    );

    if (speaking && open > 0.065) {
      final opening = Path()
        ..moveTo(rect.left, rect.top)
        ..quadraticBezierTo(center.dx, rect.bottom + height * (shape == 'open' ? 0.13 : 0.075), rect.right, rect.top)
        ..quadraticBezierTo(center.dx, rect.top + height * 0.02, rect.left, rect.top)
        ..close();
      canvas.drawPath(
        opening,
        Paint()
          ..shader = const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xFF07152A), Color(0xFF02040B), Color(0xFF431C43)],
          ).createShader(rect),
      );
      final tongue = Path()
        ..moveTo(rect.left + mouthWidth * 0.20, rect.bottom - height * 0.025)
        ..quadraticBezierTo(center.dx, rect.bottom + height * 0.055,
            rect.right - mouthWidth * 0.20, rect.bottom - height * 0.025)
        ..close();
      canvas.drawPath(tongue, Paint()..color = const Color(0xFFFF719E).withOpacity(0.82));
    }

    final smile = Path()
      ..moveTo(rect.left, rect.top)
      ..quadraticBezierTo(
        center.dx,
        rect.bottom + (speaking ? height * open * 0.72 : height * 0.035),
        rect.right,
        rect.top,
      );
    _glowPath(canvas, smile, _cyan, math.max(1.8, width * 0.022), 5.5,
        0.92 * energy);
    if (!speaking) {
      final lowerSmile = Path()
        ..moveTo(rect.left + mouthWidth * 0.12, rect.top + height * 0.015)
        ..quadraticBezierTo(center.dx, rect.bottom + height * 0.04,
            rect.right - mouthWidth * 0.12, rect.top + height * 0.015);
      canvas.drawPath(lowerSmile, Paint()
        ..color = _blue.withOpacity(0.78)
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(0.8, width * 0.009)
        ..strokeCap = StrokeCap.round);
    }
  }

  @override
  bool shouldRepaint(covariant _MichaelFacePainter oldDelegate) =>
      oldDelegate.phase != phase ||
      oldDelegate.mood != mood ||
      oldDelegate.mouthShape != mouthShape ||
      oldDelegate.enabled != enabled;
}
