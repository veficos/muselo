import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/painting.dart';

/// The uniform-color View borders used by Muselo (RN 0.73.11).
///
/// Rectangular sides use rounded physical widths and integer half-width offsets.
/// A uniform rounded border uses the original floating width and center radii.
/// Layout padding remains the declared logical width, independent of painting.
class MuseloViewBorder extends Border {
  final double density;
  final bool dashed;

  const MuseloViewBorder({
    required this.density,
    this.dashed = false,
    super.top,
    super.right,
    super.bottom,
    super.left,
  }) : assert(density > 0);

  MuseloViewBorder.all({
    required this.density,
    this.dashed = false,
    required Color color,
    required double width,
  }) : assert(density > 0),
       super.fromBorderSide(BorderSide(color: color, width: width));

  static double _float(double value) => (Float32List(1)..[0] = value)[0];

  @override
  MuseloViewBorder scale(double t) => MuseloViewBorder(
    density: density,
    dashed: dashed,
    top: top.scale(t),
    right: right.scale(t),
    bottom: bottom.scale(t),
    left: left.scale(t),
  );

  @override
  void paint(
    Canvas canvas,
    Rect rect, {
    TextDirection? textDirection,
    BoxShape shape = BoxShape.rectangle,
    BorderRadius? borderRadius,
    Color? backgroundColor,
  }) {
    assert(shape == BoxShape.rectangle);
    final d = _float(density);
    final bounds = Rect.fromLTWH(
      0,
      0,
      (rect.width * d).roundToDouble(),
      (rect.height * d).roundToDouble(),
    );
    Path logical(Path path) => path.transform(
      Float64List.fromList([
        1 / d,
        0,
        0,
        0,
        0,
        1 / d,
        0,
        0,
        0,
        0,
        1,
        0,
        rect.left,
        rect.top,
        0,
        1,
      ]),
    );
    double pixels(double width) => _float(_float(width) * d);
    void stroke(Path path, Color color, double width) {
      final paint = Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = width / d;
      if (!dashed) {
        canvas.drawPath(logical(path), paint);
        return;
      }
      final dash = _float(width * 3);
      for (final metric in path.computeMetrics()) {
        for (double start = 0; start < metric.length; start += 2 * dash) {
          canvas.drawPath(
            logical(
              metric.extractPath(start, math.min(start + dash, metric.length)),
            ),
            paint,
          );
        }
      }
    }

    final radius = borderRadius ?? BorderRadius.zero;
    if (radius != BorderRadius.zero) {
      assert(isUniform, 'Uneven rounded borders require the RN quadrant path.');
      assert(
        radius.topLeft.x == radius.topLeft.y &&
            radius.topRight.x == radius.topRight.y &&
            radius.bottomLeft.x == radius.bottomLeft.y &&
            radius.bottomRight.x == radius.bottomRight.y,
      );
      final width = top.style == BorderStyle.none ? 0.0 : pixels(top.width);
      final corners = [
        radius.topLeft,
        radius.topRight,
        radius.bottomRight,
        radius.bottomLeft,
      ].map((r) => pixels(r.x)).toList();
      RRect rounded(Rect r, List<double> rs) => RRect.fromRectAndCorners(
        r,
        topLeft: Radius.circular(rs[0]),
        topRight: Radius.circular(rs[1]),
        bottomRight: Radius.circular(rs[2]),
        bottomLeft: Radius.circular(rs[3]),
      );
      canvas.save();
      canvas.clipPath(logical(Path()..addRRect(rounded(bounds, corners))));
      if (backgroundColor != null && backgroundColor.a != 0) {
        final inset = top.color.a == 0 ? 0.0 : width;
        final gap = top.color.a == 0 ? 0.0 : _float(0.8);
        final backgroundBounds = Rect.fromLTRB(
          _float(inset - gap),
          _float(inset - gap),
          _float(_float(bounds.right - inset) + gap),
          _float(_float(bounds.bottom - inset) + gap),
        );
        final backgroundRadii = corners
            .map((r) => math.max(_float(r - width), 0.0))
            .toList();
        canvas.drawPath(
          logical(Path()..addRRect(rounded(backgroundBounds, backgroundRadii))),
          Paint()..color = backgroundColor,
        );
      }
      if (width > 0) {
        final half = _float(width * 0.5);
        final center = Rect.fromLTRB(
          half,
          half,
          _float(bounds.right - half),
          _float(bounds.bottom - half),
        );
        final centerRadii = corners
            .map((r) => math.max(_float(r - half), _float(r / width)))
            .toList();
        stroke(
          Path()..addRRect(rounded(center, centerRadii)),
          top.color,
          width,
        );
      }
      canvas.restore();
      return;
    }
    if (backgroundColor != null && backgroundColor.a != 0) {
      canvas.drawRect(
        Rect.fromLTWH(rect.left, rect.top, bounds.width / d, bounds.height / d),
        Paint()..color = backgroundColor,
      );
    }
    final sides = [left, top, right, bottom];
    assert(
      sides
              .where(
                (s) =>
                    s.style != BorderStyle.none && pixels(s.width).round() > 0,
              )
              .map((s) => s.color)
              .toSet()
              .length <=
          1,
      'Mixed-color borders require the RN quadrant path.',
    );
    for (var i = 0; i < sides.length; i++) {
      final side = sides[i];
      if (side.style == BorderStyle.none || side.color.a == 0) continue;
      final width = pixels(side.width).round();
      if (width <= 0) continue;
      final half = (width ~/ 2).toDouble();
      final (a, b) = switch (i) {
        0 => (Offset(half, 0), Offset(half, bounds.bottom)),
        1 => (Offset(0, half), Offset(bounds.right, half)),
        2 => (
          Offset(bounds.right - half, 0),
          Offset(bounds.right - half, bounds.bottom),
        ),
        _ => (
          Offset(0, bounds.bottom - half),
          Offset(bounds.right, bounds.bottom - half),
        ),
      };
      stroke(
        Path()
          ..moveTo(a.dx, a.dy)
          ..lineTo(b.dx, b.dy),
        side.color,
        width.toDouble(),
      );
    }
  }

  @override
  bool operator ==(Object other) =>
      other is MuseloViewBorder &&
      other.density == density &&
      other.dashed == dashed &&
      other.top == top &&
      other.right == right &&
      other.bottom == bottom &&
      other.left == left;
  @override
  int get hashCode => Object.hash(density, dashed, top, right, bottom, left);
}
