import 'package:flutter/widgets.dart';

import '../../utils/pixel_ratio.dart';

/// Muselo 品牌 logo，唯一来源 assets/images/muselo-logo.png
class MuseloLogo extends StatelessWidget {
  /// 设计尺寸（会经过 scaleSizeW 缩放）
  final double size;
  const MuseloLogo({super.key, this.size = 15});

  @override
  Widget build(BuildContext context) {
    final s = scaleSizeW(size);
    return Image.asset('assets/images/muselo-logo.png', width: s, height: s, filterQuality: FilterQuality.medium);
  }
}
