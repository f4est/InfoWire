import 'dart:math' as math;
import 'package:flutter/material.dart';

/// Renders a subtle diagonal watermark grid with the active user's login and time
/// so any external camera photo of the screen can be traced back to the account.
class SecurityWatermark extends StatelessWidget {
  final String login;
  final Widget child;
  final bool enabled;

  const SecurityWatermark({
    super.key,
    required this.login,
    required this.child,
    this.enabled = true,
  });

  @override
  Widget build(BuildContext context) {
    if (!enabled || login.trim().isEmpty) return child;

    final now = DateTime.now();
    String p(int n) => n.toString().padLeft(2, '0');
    final stamp = '${login.trim()} • ${p(now.day)}.${p(now.month)} ${p(now.hour)}:${p(now.minute)}';
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final markColor = (isDark ? Colors.white : Colors.black).withValues(alpha: 0.055);

    return Stack(
      children: [
        child,
        Positioned.fill(
          child: IgnorePointer(
            child: ClipRect(
              child: CustomPaint(
                painter: _WatermarkPainter(
                  label: stamp,
                  color: markColor,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _WatermarkPainter extends CustomPainter {
  final String label;
  final Color color;

  const _WatermarkPainter({required this.label, required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final textPainter = TextPainter(
      text: TextSpan(
        text: label,
        style: TextStyle(
          color: color,
          fontSize: 13,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.6,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();

    canvas.save();
    canvas.translate(size.width / 2, size.height / 2);
    canvas.rotate(-math.pi / 6);
    canvas.translate(-size.width / 2, -size.height / 2);

    const stepX = 180.0;
    const stepY = 110.0;
    for (double y = -size.height; y < size.height * 2; y += stepY) {
      for (double x = -size.width; x < size.width * 2; x += stepX) {
        textPainter.paint(canvas, Offset(x, y));
      }
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _WatermarkPainter oldDelegate) =>
      oldDelegate.label != label || oldDelegate.color != color;
}
