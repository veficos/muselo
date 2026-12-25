import 'package:flutter/cupertino.dart' show CupertinoActivityIndicator;
import 'package:flutter/widgets.dart';

import '../../theme/theme.dart';
import '../../utils/pixel_ratio.dart';
import 'text.dart';
import '../../theme/tokens/tokens.dart';

/// 加载指示：iOS 活动指示器（菊花），可在右侧带一行文字。
class MuseloLoading extends StatelessWidget {
  /// 设计尺寸（经 setSpText 缩放），即指示器直径；文字字号为它的 0.8 倍。
  final double size;
  final String? label;
  final Color? color;
  const MuseloLoading({super.key, this.size = 15, this.label, this.color});

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final c = color ?? theme.tokens.labelSecondary;
    final s = setSpText(size);
    final indicator = SizedBox.square(dimension: s, child: CupertinoActivityIndicator(radius: s / 2, color: c));
    if (label == null) return indicator;
    return Row(mainAxisSize: MainAxisSize.min, children: [
      Padding(padding: EdgeInsetsDirectional.only(end: scaleSizeW(6)), child: indicator),
      MuseloText(label!, color: c, size: size * 0.8),
    ]);
  }
}
