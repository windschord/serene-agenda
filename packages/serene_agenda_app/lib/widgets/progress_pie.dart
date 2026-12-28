import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

// REQ-0002: プロジェクト進捗の円形プログレス表示
/// Circular project progress pie indicator.
class ProgressPie extends StatelessWidget {
  final double progress;
  final double size;
  final Color color;

  const ProgressPie({
    super.key,
    required this.progress,
    this.size = 15,
    this.color = const Color(0xFF4A90E2),
  });

  @override
  Widget build(BuildContext context) {
    final trackColor = Theme.of(context).brightness == Brightness.dark
        ? Colors.white24
        : const Color(0xFFD0D5DD);
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: _ProgressPiePainter(
          progress: progress.clamp(0.0, 1.0),
          color: color,
          trackColor: trackColor,
        ),
      ),
    );
  }
}

class _ProgressPiePainter extends CustomPainter {
  final double progress;
  final Color color;
  final Color trackColor;

  _ProgressPiePainter({
    required this.progress,
    required this.color,
    required this.trackColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = (math.min(size.width, size.height) / 2) - 1;

    final ringPaint = Paint()
      ..color = progress >= 1.0 ? color : trackColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4;
    canvas.drawCircle(center, radius, ringPaint);

    if (progress > 0) {
      final fillPaint = Paint()
        ..color = color
        ..style = PaintingStyle.fill;
      final innerRect = Rect.fromCircle(center: center, radius: radius - 1.5);
      canvas.drawArc(
        innerRect,
        -math.pi / 2,
        progress * 2 * math.pi,
        true,
        fillPaint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _ProgressPiePainter oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.color != color ||
      oldDelegate.trackColor != trackColor;
}
