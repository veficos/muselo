import 'package:flutter/widgets.dart';

import '../../utils/pixel_ratio.dart';

/// Muselo 品牌 logo，由 tool/generate_brand_icons.py 从 tool/brand/muselo-logo.png 生成
class MuseloLogo extends StatelessWidget {
  /// 设计尺寸（会经过 scaleSizeW 缩放）
  final double size;

  /// 为 false 时 size 为最终逻辑像素，不再经 scaleSizeW 缩放
  final bool scaled;
  const MuseloLogo({super.key, this.size = 15, this.scaled = true});

  /// 播放器无歌曲时的封面位：手机迷你播放器与 PC 播放条共用，
  /// 始终显示完整图标（不裁成圆形），保证两端一致
  const MuseloLogo.artwork({super.key, required this.size}) : scaled = false;

  @override
  Widget build(BuildContext context) {
    final s = scaled ? scaleSizeW(size) : size;
    return Image.asset('assets/images/muselo-logo.png', width: s, height: s, filterQuality: FilterQuality.medium);
  }
}
