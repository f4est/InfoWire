import 'package:flutter/material.dart';
import '../utils/wire_colors.dart';

/// Renders a realistic miniature wire capsule (primary color + optional stripe).
class WireColorCapsule extends StatelessWidget {
  final WireColorSpec spec;
  final double width;
  final double height;

  const WireColorCapsule({
    super.key,
    required this.spec,
    this.width = 24,
    this.height = 10,
  });

  @override
  Widget build(BuildContext context) {
    final borderColor =
        Theme.of(context).colorScheme.outline.withValues(alpha: 0.45);

    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: spec.primary,
        borderRadius: BorderRadius.circular(height / 2),
        border: Border.all(color: borderColor, width: 0.8),
      ),
      clipBehavior: Clip.antiAlias,
      child: spec.stripe != null
          ? CustomPaint(
              painter: _StripePainter(stripeColor: spec.stripe!),
            )
          : null,
    );
  }
}

class _StripePainter extends CustomPainter {
  final Color stripeColor;

  const _StripePainter({required this.stripeColor});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = stripeColor
      ..style = PaintingStyle.fill;

    // Clean longitudinal stripe down the center of the wire insulation
    final stripeHeight = size.height * 0.36;
    final top = (size.height - stripeHeight) / 2;
    canvas.drawRect(
      Rect.fromLTWH(0, top, size.width, stripeHeight),
      paint,
    );
  }

  @override
  bool shouldRepaint(covariant _StripePainter oldDelegate) =>
      oldDelegate.stripeColor != stripeColor;
}
