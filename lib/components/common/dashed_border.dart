import 'dart:math' as math;

import 'package:flutter/painting.dart';

/// 虚线边框（Flutter 自带的 Border 只有实线）。四边同色同宽，跟随 BoxDecoration 的圆角或圆形；
/// 划线与间隔长度都是线宽的 3 倍。
class DashedBorder extends BoxBorder {
  final Color color;
  final double width;
  const DashedBorder.all({required this.color, this.width = 1});

  @override
  BorderSide get top => BorderSide(color: color, width: width);
  @override
  BorderSide get bottom => top;
  @override
  bool get isUniform => true;
  @override
  EdgeInsetsGeometry get dimensions => EdgeInsets.all(width);
  @override
  DashedBorder scale(double t) => DashedBorder.all(color: color, width: width * t);

  @override
  void paint(Canvas canvas, Rect rect, {TextDirection? textDirection, BoxShape shape = BoxShape.rectangle, BorderRadius? borderRadius}) {
    final r = rect.deflate(width / 2);
    final path = Path();
    if (shape == BoxShape.circle) {
      path.addOval(r);
    } else if (borderRadius != null) {
      path.addRRect(borderRadius.toRRect(r));
    } else {
      path.addRect(r);
    }
    paintDashedPath(canvas, path, color, width);
  }

  @override
  bool operator ==(Object other) => other is DashedBorder && other.color == color && other.width == width;
  @override
  int get hashCode => Object.hash(color, width);
}

/// 沿 [path] 画虚线，划线与间隔均为 3 倍 [width]。
void paintDashedPath(Canvas canvas, Path path, Color color, double width) {
  final paint = Paint()
    ..color = color
    ..style = PaintingStyle.stroke
    ..strokeWidth = width;
  final dash = width * 3;
  for (final metric in path.computeMetrics()) {
    for (var start = 0.0; start < metric.length; start += dash * 2) {
      canvas.drawPath(metric.extractPath(start, math.min(start + dash, metric.length)), paint);
    }
  }
}
