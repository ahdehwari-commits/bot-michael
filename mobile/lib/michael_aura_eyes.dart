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
  });

  final bool enabled;
  final MichaelAuraEyeMood mood;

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
    required this.enabled,
  });

  final double phase;
  final MichaelAuraEyeMood mood;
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
        energy, mood, true);
    _drawBrow(canvas, Offset(w * 0.715, h * 0.205), w * 0.30, h * 0.12,
        energy, mood, false);

    _drawMouth(canvas, Offset(w * 0.5, h * 0.91), w, h, energy, t);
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
    // Round, locally rendered optical eyes. Blink by closing the lids.
    final radius = math.min(eyeWidth, eyeHeight) * 0.48;
    final lid = math.max(0.035, 1.0 - blink * 0.965);
    final eyeRect = Rect.fromCenter(center: center,
        width: radius * 2, height: radius * 2 * lid);
    final eye = Path()..addOval(eyeRect);
    canvas.save();
    canvas.clipPath(eye);
    canvas.drawOval(eyeRect, Paint()
      ..shader = const RadialGradient(
        center: Alignment(-0.25, -0.35),
        colors: [Color(0xFFE9F8FA), Color(0xFFB6D1DA), Color(0xFF426576)],
        stops: [0.0, 0.68, 1.0],
      ).createShader(eyeRect));
    final iris = Offset(center.dx + gazeX * radius * 1.8,
        center.dy + gazeY * radius * 1.8);
    final ir = radius * 0.73;
    final irRect = Rect.fromCircle(center: iris, radius: ir);
    canvas.drawCircle(iris, ir, Paint()
      ..shader = const RadialGradient(
        colors: [Color(0xFFB5D9C6), Color(0xFF3F9BA8),
          Color(0xFF23758E), Color(0xFF102E46)],
        stops: [0.0, 0.48, 0.83, 1.0],
      ).createShader(irRect));
    // Deterministic radial fibres, crypts and concentric limbal rings.
    for (int i = 0; i < 144; i++) {
      final a = i * math.pi * 2 / 144;
      final v = (math.sin(i * 19.73) + 1) * 0.5;
      final dir = Offset(math.cos(a), math.sin(a));
      final p = iris + dir * (ir * (0.40 + 0.15 * v));
      final q = iris + dir * (ir * (0.80 + 0.17 * v));
      canvas.drawLine(p, q, Paint()
        ..color = (i.isEven ? const Color(0xFF9EE4D8) : const Color(0xFF16445B))
            .withOpacity(0.28 + 0.32 * v)
        ..strokeWidth = math.max(0.45, ir * 0.009)
        ..strokeCap = StrokeCap.round);
    }
    canvas.drawCircle(iris, ir * 0.96, Paint()
      ..color = const Color(0xFF163A50)
      ..style = PaintingStyle.stroke..strokeWidth = ir * 0.045);
    canvas.drawCircle(iris, ir * 0.36, Paint()
      ..color = const Color(0xFF030A12));
    // Transparent corneal sheen and two reflected light sources.
    canvas.drawCircle(iris, ir, Paint()
      ..shader = RadialGradient(
        center: const Alignment(-0.55, -0.65),
        radius: 1.25,
        colors: [Colors.white.withOpacity(0.32), Colors.white.withOpacity(0.0)],
      ).createShader(irRect));
    canvas.drawOval(Rect.fromCenter(
      center: iris.translate(-ir * 0.32, -ir * 0.38),
      width: ir * 0.34, height: ir * 0.21),
      Paint()..color = Colors.white.withOpacity(0.88));
    canvas.drawCircle(iris.translate(ir * 0.28, ir * 0.22),
      ir * 0.075, Paint()..color = Colors.white.withOpacity(0.72));
    canvas.restore();
    canvas.drawOval(eyeRect, Paint()
      ..color = const Color(0xFF43859B)
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(0.8, radius * 0.018));
  }

  void _drawBrow(
    Canvas canvas,
    Offset center,
    double width,
    double height,
    double energy,
    MichaelAuraEyeMood mood,
    bool left,
  ) {
    final raise = mood == MichaelAuraEyeMood.listening ? height * 0.12 : 0.0;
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
    _glowPath(canvas, path, _cyan, math.max(1.4, width * 0.045), 5, 0.78 * energy);
  }

  void _drawMouth(
    Canvas canvas,
    Offset center,
    double width,
    double height,
    double energy,
    double phase,
  ) {
    final speaking = mood == MichaelAuraEyeMood.speaking;
    final open = speaking ? 0.035 + 0.075 * (0.5 + 0.5 * math.sin(phase * math.pi * 8)) : 0.0;
    final smile = mood == MichaelAuraEyeMood.thinking ? -0.012 : 0.018;
    final mouthWidth = width * (speaking ? 0.16 : 0.13);
    final mouthHeight = height * (0.018 + open);
    final rect = Rect.fromCenter(
      center: center.translate(0, -height * 0.008),
      width: mouthWidth,
      height: math.max(mouthHeight, 1.0),
    );
    final path = Path()
      ..moveTo(rect.left, rect.top)
      ..quadraticBezierTo(center.dx, rect.bottom + height * smile,
          rect.right, rect.top);
    if (speaking && open > 0.045) {
      final inside = Path()
        ..moveTo(rect.left, rect.top)
        ..quadraticBezierTo(center.dx, rect.bottom + height * smile,
            rect.right, rect.top)
        ..quadraticBezierTo(center.dx, rect.bottom + height * 0.10,
            rect.left, rect.top)
        ..close();
      canvas.drawPath(
        inside,
        Paint()
          ..shader = const LinearGradient(
            colors: [Color(0xFF42F8FF), Color(0xFF0079B9)],
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
          ).createShader(rect),
      );
    }
    _glowPath(canvas, path, _cyan, math.max(1.2, width * 0.018), 4, 0.88 * energy);
  }

  @override
  bool shouldRepaint(covariant _MichaelFacePainter oldDelegate) =>
      oldDelegate.phase != phase ||
      oldDelegate.mood != mood ||
      oldDelegate.enabled != enabled;
}
