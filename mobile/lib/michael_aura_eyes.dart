import 'dart:math' as math;

import 'package:flutter/material.dart';

enum MichaelAuraEyeMood { idle, listening, thinking, speaking }

/// A lightweight, fully local animated face for Michael.
/// The animation has no image/network dependency and is independent of audio.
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
      duration: const Duration(milliseconds: 3200),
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
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) => CustomPaint(
        painter: _AuraEyesPainter(
          progress: widget.enabled ? _controller.value : 0.12,
          mood: widget.mood,
          enabled: widget.enabled,
        ),
        child: const SizedBox.expand(),
      ),
    );
  }
}

class _AuraEyesPainter extends CustomPainter {
  const _AuraEyesPainter({
    required this.progress,
    required this.mood,
    required this.enabled,
  });

  final double progress;
  final MichaelAuraEyeMood mood;
  final bool enabled;

  Color get _accent => switch (mood) {
        MichaelAuraEyeMood.thinking => const Color(0xFF9A8CFF),
        MichaelAuraEyeMood.speaking => const Color(0xFF75FFE2),
        MichaelAuraEyeMood.listening => const Color(0xFF67DFFF),
        MichaelAuraEyeMood.idle => const Color(0xFF62D7C4),
      };

  double _blinkAt(double phase, double center) {
    final distance = (phase - center).abs();
    return math.max(0.0, 1.0 - distance / 0.026).toDouble();
  }

  @override
  void paint(Canvas canvas, Size size) {
    final color = _accent;
    final pulse = 0.68 + 0.32 * math.sin(progress * math.pi * 2);
    final glow = enabled
        ? pulse * (mood == MichaelAuraEyeMood.speaking ? 1.25 : 1.0)
        : 0.18;
    final blink = enabled
        ? math.max(_blinkAt(progress, 0.19), _blinkAt(progress, 0.72)).toDouble()
        : 0.0;
    final gaze = enabled ? math.sin(progress * math.pi * 2) * 0.035 : 0.0;

    final halo = Paint()
      ..color = color.withOpacity(0.16 * glow)
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, size.height * 0.22);
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(size.width / 2, size.height / 2),
        width: size.width * 0.88,
        height: size.height * 0.76,
      ),
      halo,
    );

    _drawEye(
      canvas,
      Offset(size.width * 0.29, size.height * 0.52),
      Size(size.width * 0.39, size.height * 0.72),
      blink,
      gaze,
      color,
      glow,
    );
    _drawEye(
      canvas,
      Offset(size.width * 0.71, size.height * 0.52),
      Size(size.width * 0.39, size.height * 0.72),
      blink,
      gaze,
      color,
      glow,
    );

    final bridge = Paint()
      ..color = color.withOpacity(0.25 * glow)
      ..strokeWidth = 1.1
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(
      Offset(size.width * 0.47, size.height * 0.52),
      Offset(size.width * 0.53, size.height * 0.52),
      bridge,
    );
  }

  void _drawEye(
    Canvas canvas,
    Offset center,
    Size eyeSize,
    double blink,
    double gaze,
    Color color,
    double glow,
  ) {
    final eyeHeight = eyeSize.height * (1 - blink * 0.94);
    final rect = Rect.fromCenter(
      center: center,
      width: eyeSize.width,
      height: math.max(eyeHeight, 1.5).toDouble(),
    );
    final eyePath = Path()
      ..moveTo(rect.left, center.dy)
      ..quadraticBezierTo(center.dx, rect.top - rect.height * 0.10, rect.right, center.dy)
      ..quadraticBezierTo(center.dx, rect.bottom + rect.height * 0.10, rect.left, center.dy)
      ..close();

    final outerGlow = Paint()
      ..color = color.withOpacity(0.34 * glow)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4.2
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5);
    canvas.drawPath(eyePath, outerGlow);

    final fill = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          color.withOpacity(0.23 * glow),
          const Color(0xFF081522).withOpacity(0.96),
        ],
      ).createShader(rect);
    canvas.drawPath(eyePath, fill);

    final outline = Paint()
      ..color = color.withOpacity(0.92 * (enabled ? 1 : 0.35))
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.35;
    canvas.drawPath(eyePath, outline);

    if (blink > 0.88) return;
    canvas.save();
    canvas.clipPath(eyePath);
    final irisCenter = Offset(
      center.dx + gaze * eyeSize.width,
      center.dy + eyeHeight * 0.015,
    );
    final irisRadius = math.max(eyeHeight * 0.34, 1.0).toDouble();
    final iris = Paint()
      ..shader = RadialGradient(
        colors: [
          const Color(0xFFE7FFFF),
          color,
          color.withOpacity(0.12),
        ],
        stops: const [0.0, 0.34, 1.0],
      ).createShader(Rect.fromCircle(center: irisCenter, radius: irisRadius));
    canvas.drawCircle(irisCenter, irisRadius, iris);
    canvas.drawCircle(
      irisCenter,
      irisRadius * 0.43,
      Paint()..color = const Color(0xFF03101A),
    );
    canvas.drawCircle(
      irisCenter.translate(-irisRadius * 0.22, -irisRadius * 0.24),
      math.max(irisRadius * 0.13, 0.7).toDouble(),
      Paint()..color = Colors.white.withOpacity(0.92),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _AuraEyesPainter oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.mood != mood ||
      oldDelegate.enabled != enabled;
}
