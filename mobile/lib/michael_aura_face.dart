import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Minimal animated Aura face: eyes and mouth only, with optional active brows.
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
    _motion = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2800),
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
        final blink = _blinkAt(phase);
        final pulse = (math.sin(phase * math.pi * 2) + 1) / 2;
        return CustomPaint(
          size: Size.square(widget.size),
          painter: _AuraFacePainter(
            blink: blink,
            pulse: pulse,
            isActive: widget.isActive,
            isListening: widget.isListening,
            isSpeaking: widget.isSpeaking,
          ),
        );
      },
    );
  }

  double _blinkAt(double phase) {
    // One short natural blink per loop; eyes remain open for most of the cycle.
    if (phase < 0.82 || phase > 0.94) return 1;
    if (phase < 0.87) return 1 - ((phase - 0.82) / 0.05) * 0.92;
    if (phase < 0.89) return 0.08;
    return 0.08 + ((phase - 0.89) / 0.05) * 0.92;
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
      backgroundColor: const Color(0xFF030812),
      body: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => Navigator.of(context).maybePop(),
        child: SizedBox.expand(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final faceSize =
                  math.min(constraints.maxWidth, constraints.maxHeight) * 0.78;
              return Stack(
                fit: StackFit.expand,
                children: [
                  const DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: RadialGradient(
                        center: Alignment.center,
                        radius: 0.8,
                        colors: [Color(0xFF102B3A), Color(0xFF030812)],
                      ),
                    ),
                  ),
                  Center(
                    child: MichaelAuraFace(
                      size: faceSize,
                      isActive: true,
                      isListening: isListening,
                      isSpeaking: isSpeaking,
                    ),
                  ),
                  const Positioned(
                    left: 0,
                    right: 0,
                    bottom: 28,
                    child: IgnorePointer(
                      child: Text(
                        'برای بازگشت، هر جای صفحه را لمس کن',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: Colors.white54, fontSize: 13),
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

class _AuraFacePainter extends CustomPainter {
  const _AuraFacePainter({
    required this.blink,
    required this.pulse,
    required this.isActive,
    required this.isListening,
    required this.isSpeaking,
  });

  final double blink;
  final double pulse;
  final bool isActive;
  final bool isListening;
  final bool isSpeaking;

  static const _mint = Color(0xFF62D7C4);
  static const _blue = Color(0xFF8EA8FF);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 54, size.height / 54);
    final center = Offset(27, 27);
    final glowColor = isListening ? _blue : _mint;
    final glow = Paint()
      ..color = glowColor.withOpacity(isActive ? 0.15 + pulse * 0.13 : 0.035)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8);
    canvas.drawCircle(center, 22, glow);

    final eyePaint = Paint()
      ..color = isActive ? const Color(0xFFB8FFF2) : const Color(0xFF78BFB8)
      ..style = PaintingStyle.fill;
    final eyeHeight = 13.0 * blink.clamp(0.08, 1.0).toDouble();
    final eyeY = 24.0 - eyeHeight / 2;
    for (final x in <double>[18, 36]) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(x - 3.6, eyeY, 7.2, eyeHeight),
          const Radius.circular(5),
        ),
        eyePaint,
      );
    }

    if (isActive) {
      final browPaint = Paint()
        ..color = glowColor.withOpacity(0.48 + pulse * 0.42)
        ..strokeWidth = 2
        ..strokeCap = StrokeCap.round
        ..style = PaintingStyle.stroke;
      canvas.drawLine(const Offset(12, 13), const Offset(23, 11), browPaint);
      canvas.drawLine(const Offset(31, 11), const Offset(42, 13), browPaint);
    }

    final mouthWidth = isSpeaking ? 9.0 + pulse * 8.0 : (isListening ? 12.0 : 9.0);
    final mouthHeight = isSpeaking ? 2.5 + pulse * 4.5 : 2.6;
    final mouthPaint = Paint()
      ..color = isActive ? glowColor : const Color(0xFF78BFB8)
      ..style = PaintingStyle.fill;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: const Offset(27, 42),
          width: mouthWidth,
          height: mouthHeight,
        ),
        Radius.circular(mouthHeight),
      ),
      mouthPaint,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _AuraFacePainter oldDelegate) =>
      oldDelegate.blink != blink ||
      oldDelegate.pulse != pulse ||
      oldDelegate.isActive != isActive ||
      oldDelegate.isListening != isListening ||
      oldDelegate.isSpeaking != isSpeaking;
}
