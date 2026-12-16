import 'view_border.dart';

/// RN View dashed border; shares its native geometry with solid View borders.
class MuseloDashedBorder extends MuseloViewBorder {
  const MuseloDashedBorder({
    required super.density,
    super.top,
    super.right,
    super.bottom,
    super.left,
  }) : super(dashed: true);
  MuseloDashedBorder.all({
    required super.density,
    required super.color,
    required super.width,
  }) : super.all(dashed: true);

  @override
  MuseloDashedBorder scale(double t) => MuseloDashedBorder(
    density: density,
    top: top.scale(t),
    right: right.scale(t),
    bottom: bottom.scale(t),
    left: left.scale(t),
  );
}
