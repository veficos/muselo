import 'package:flutter/widgets.dart';

/// 自绘的 iOS 风格对勾（圆头线段），用于列表选中态。
class IosCheckmark extends StatelessWidget {
  final Color color;
  final double size;
  final double strokeWidth;
  const IosCheckmark({
    super.key,
    required this.color,
    this.size = 16,
    this.strokeWidth = 2,
  });

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: size,
    child: CustomPaint(
      painter: _CheckmarkPainter(color: color, strokeWidth: strokeWidth),
    ),
  );
}

class _CheckmarkPainter extends CustomPainter {
  final Color color;
  final double strokeWidth;
  const _CheckmarkPainter({required this.color, required this.strokeWidth});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final w = size.width;
    final h = size.height;
    final path = Path()
      ..moveTo(w * 0.14, h * 0.54)
      ..lineTo(w * 0.38, h * 0.78)
      ..lineTo(w * 0.86, h * 0.22);
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(_CheckmarkPainter old) =>
      old.color != color || old.strokeWidth != strokeWidth;
}
