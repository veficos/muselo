import 'package:flutter/painting.dart';

import 'view_border.dart';

/// Background and border share RN's draw order and rounded outer clip.
/// Uses BoxDecoration's layout and hit-testing contract for these consumers;
/// images, gradients and shadows have separate native rendering contracts.
class MuseloViewDecoration extends BoxDecoration {
  const MuseloViewDecoration({
    required MuseloViewBorder border,
    super.color,
    super.borderRadius,
  }) : super(border: border);

  @override
  BoxPainter createBoxPainter([VoidCallback? onChanged]) =>
      _ViewPainter(this, onChanged);
}

class _ViewPainter extends BoxPainter {
  final MuseloViewDecoration decoration;

  _ViewPainter(this.decoration, super.onChanged);

  @override
  void paint(Canvas canvas, Offset offset, ImageConfiguration configuration) {
    final border = decoration.border! as MuseloViewBorder;
    border.paint(
      canvas,
      offset & configuration.size!,
      textDirection: configuration.textDirection,
      borderRadius: decoration.borderRadius?.resolve(
        configuration.textDirection,
      ),
      backgroundColor: decoration.color,
    );
  }
}
