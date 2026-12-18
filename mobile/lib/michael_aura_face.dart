import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Aura's approved minimal face: two expressive turquoise eyes and one small
/// luminous mouth. No head, body, hands, or extra facial features.
class MichaelAuraFace extends StatefulWidget {
  const MichaelAuraFace({
    super.key,
    this.isActive = false,
    this.isListening = false,
    this.isSpeaking = false,
    this.size = 54,
  });

  final bool isActive;
  final bool isListening;
  final bool isSpeaking;
  final double size;

  @override
  State<MichaelAuraFace> createState() => _MichaelAuraFaceState();
}

class _MichaelAuraFaceState extends State<MichaelAuraFace>
    with SingleTickerProviderStateMixin {
  late final AnimationController _motion;

  @override
  void initState() {
    super.initState();
    // A longer cycle gives the eyes natural pauses between blinks.
    _motion = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 6000),
    )..repeat();
  }

  @override
  void dispose() {
    _motion.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _motion,
      builder: (context, child) {
        final phase = _motion.value;
        return CustomPaint(
          size: Size.square(widget.size),
          painter: _AuraFacePainter(
            blink: _blinkAt(phase),
            gazeX: math.sin(phase * math.pi * 2) * 2.8,
            gazeY: widget.isListening
                ? math.sin(phase * math.pi * 4) * 1.2
                : (widget.isSpeaking ? -0.8 : math.sin(phase * math.pi * 2) * 0.7),
            pulse: (math.sin(phase * math.pi * 2) + 1) / 2,
            isActive: widget.isActive,
            isListening: widget.isListening,
            isSpeaking: widget.isSpeaking,
          ),
        );
      },
    );
  }

  double _blinkAt(double phase) {
    // Two naturally spaced blinks per six-second loop, including a brief
    // double-blink pattern. The eyelids close and reopen smoothly.
    const windows = <(double, double)>[(0.18, 0.215), (0.72, 0.755)];
    for (final window in windows) {
      final start = window.$1;
      final end = window.$2;
      if (phase >= start && phase <= end) {
        final t = (phase - start) / (end - start);
        return t < 0.5 ? 1 - (t * 2 * 0.96) : 0.04 + ((t - 0.5) * 2 * 0.96);
      }
    }
    return 1;
  }
}

/// Full-screen Aura mode. Any touch exits without disabling the animation.
class MichaelAuraFullscreenPage extends StatelessWidget {
  const MichaelAuraFullscreenPage({
    super.key,
    this.isListening = false,
    this.isSpeaking = false,
  });

  final bool isListening;
  final bool isSpeaking;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF020812),
      body: LayoutBuilder(
        builder: (context, constraints) {
          final faceSize =
              math.min(constraints.maxWidth, constraints.maxHeight) * 0.84;
          final routeNavigator = Navigator.of(context);
          void exitFullscreen() {
            if (routeNavigator.mounted) {
              routeNavigator.pop();
            }
          }

          return Stack(
            fit: StackFit.expand,
            children: [
              const DecoratedBox(
                decoration: BoxDecoration(
                  gradient: RadialGradient(
                    center: Alignment.center,
                    radius: 0.82,
                    colors: [Color(0xFF0B2637), Color(0xFF020812)],
                  ),
                ),
              ),
              Center(
                child: IgnorePointer(
                  child: MichaelAuraFace(
                    size: faceSize,
                    isActive: true,
                    isListening: isListening,
                    isSpeaking: isSpeaking,
                  ),
                ),
              ),
              const Positioned(
                left: 0,
                right: 0,
                bottom: 28,
                child: IgnorePointer(
                  child: Text(
                    'برای بازگشت، دکمهٔ مخفی گوشهٔ پایین راست را لمس کن',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Colors.white54, fontSize: 13),
                  ),
                ),
              ),
              Positioned(
                right: 0,
                bottom: 0,
                width: 64,
                height: 64,
                child: Builder(
                  builder: (exitContext) => GestureDetector(
                    key: const ValueKey('aura-hidden-exit'),
                    behavior: HitTestBehavior.opaque,
                    onTap: () {
                      final navigator = Navigator.of(
                        exitContext,
                        rootNavigator: true,
                      );
                      if (navigator.mounted && navigator.canPop()) {
                        navigator.pop();
                      }
                    },
                    child: const ColoredBox(
                      color: Color(0xFF020812),
                      child: SizedBox.expand(),
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _AuraFacePainter extends CustomPainter {
  const _AuraFacePainter({
    required this.blink,
    required this.gazeX,
    required this.gazeY,
    required this.pulse,
    required this.isActive,
    required this.isListening,
    required this.isSpeaking,
  });

  final double blink;
  final double gazeX;
  final double gazeY;
  final double pulse;
  final bool isActive;
  final bool isListening;
  final bool isSpeaking;

  static const _turquoise = Color(0xFF42E8D0);
  static const _ice = Color(0xFFBFFFF5);
  static const _blue = Color(0xFF83BFFF);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 100, size.height / 100);

    final glowColor = isListening ? _blue : _turquoise;
    final ambientGlow = Paint()
      ..color = glowColor.withOpacity(isActive ? 0.12 + pulse * 0.12 : 0.045)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 18);
    canvas.drawCircle(const Offset(50, 49), 43, ambientGlow);

    _drawEye(canvas, center: const Offset(29, 43), gazeX: gazeX,
        gazeY: gazeY, blink: blink, active: isActive, glowColor: glowColor);
    _drawEye(canvas, center: const Offset(71, 43), gazeX: gazeX,
        gazeY: gazeY, blink: blink, active: isActive, glowColor: glowColor);

    // Subtle luminous eyebrows are part of Aura's approved expressive design.
    if (isActive) {
      final brow = Paint()
        ..color = glowColor.withOpacity(0.45 + pulse * 0.35)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.2
        ..strokeCap = StrokeCap.round
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2);
      final leftBrow = Path()
        ..moveTo(12, 21)
        ..quadraticBezierTo(28, 12 + (isListening ? 1 : 0), 43, 21);
      final rightBrow = Path()
        ..moveTo(57, 21)
        ..quadraticBezierTo(72, 12 + (isListening ? 1 : 0), 88, 21);
      canvas.drawPath(leftBrow, brow);
      canvas.drawPath(rightBrow, brow);
    }

    // A small light-shaped mouth; its aperture moves with speech.
    final mouthWidth = isSpeaking ? 13.0 + pulse * 8.0 : (isListening ? 15.0 : 12.0);
    final mouthHeight = isSpeaking ? 3.0 + pulse * 5.0 : 3.0;
    final mouthGlow = Paint()
      ..color = glowColor.withOpacity(isActive ? 0.7 : 0.35)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 7);
    canvas.drawOval(
      Rect.fromCenter(center: const Offset(50, 82), width: mouthWidth + 8, height: mouthHeight + 5),
      mouthGlow,
    );
    final mouth = Paint()
      ..color = isActive ? _ice : const Color(0xFF69BFB5)
      ..style = PaintingStyle.fill;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(center: const Offset(50, 82), width: mouthWidth, height: mouthHeight),
        Radius.circular(mouthHeight),
      ),
      mouth,
    );

    canvas.restore();
  }

  void _drawEye(
    Canvas canvas, {
    required Offset center,
    required double gazeX,
    required double gazeY,
    required double blink,
    required bool active,
    required Color glowColor,
  }) {
    final openness = blink.clamp(0.035, 1.0).toDouble();
    final eyeWidth = 35.0;
    final eyeHeight = 29.0 * openness;
    final eyeRect = Rect.fromCenter(center: center, width: eyeWidth, height: eyeHeight);

    final glow = Paint()
      ..color = glowColor.withOpacity(active ? 0.35 : 0.16)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 11);
    canvas.drawOval(eyeRect.inflate(3), glow);

    final eyePath = Path()
      ..moveTo(eyeRect.left, center.dy)
      ..cubicTo(eyeRect.left + 8, eyeRect.top - 2, eyeRect.right - 8, eyeRect.top - 2, eyeRect.right, center.dy)
      ..cubicTo(eyeRect.right - 8, eyeRect.bottom + 2, eyeRect.left + 8, eyeRect.bottom + 2, eyeRect.left, center.dy)
      ..close();
    final eyeFill = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [_ice, _turquoise, Color(0xFF159FAD)],
      ).createShader(eyeRect);
    canvas.drawPath(eyePath, eyeFill);

    if (openness > 0.24) {
      canvas.save();
      canvas.clipPath(eyePath);
      final irisCenter = Offset(center.dx + gazeX, center.dy + gazeY);
      final irisGlow = Paint()
        ..color = const Color(0xFF006D83).withOpacity(0.35)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5);
      canvas.drawCircle(irisCenter, 11.5, irisGlow);
      canvas.drawCircle(irisCenter, 10.2, Paint()..color = const Color(0xFF087D91));
      canvas.drawCircle(irisCenter, 6.1, Paint()..color = const Color(0xFF031522));
      canvas.drawCircle(
        irisCenter.translate(-3.1, -3.7),
        2.5,
        Paint()..color = Colors.white.withOpacity(0.96),
      );
      canvas.drawCircle(
        irisCenter.translate(3.4, 2.8),
        1.1,
        Paint()..color = const Color(0xFFBFFFF5).withOpacity(0.8),
      );
      canvas.restore();
    }

    final lid = Paint()
      ..color = const Color(0xFFBFFFF5).withOpacity(active ? 0.9 : 0.65)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.3
      ..strokeCap = StrokeCap.round;
    canvas.drawPath(eyePath, lid);
  }

  @override
  bool shouldRepaint(covariant _AuraFacePainter oldDelegate) =>
      oldDelegate.blink != blink ||
      oldDelegate.gazeX != gazeX ||
      oldDelegate.gazeY != gazeY ||
      oldDelegate.pulse != pulse ||
      oldDelegate.isActive != isActive ||
      oldDelegate.isListening != isListening ||
      oldDelegate.isSpeaking != isSpeaking;
}
