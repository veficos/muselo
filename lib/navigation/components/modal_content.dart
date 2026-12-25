import 'package:flutter/widgets.dart';

import '../../components/glass/glass.dart';
import '../../components/ios/ios_theme.dart';
import '../../theme/theme.dart';
import '../../theme/tokens/tokens.dart';
import '../../utils/pixel_ratio.dart';

/// 全屏覆盖层中的居中卡片（版本更新、同步方式选择），采用 iOS 提醒框样式：主题遮罩、不透明内容底色、
/// 提醒框圆角与浮动投影；宽度在屏宽的 60%～90% 之间，最高为屏高的 78%。
class ModalContent extends StatelessWidget {
  final List<Widget> children;
  const ModalContent({super.key, required this.children});

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final radius = IosMetrics.alertRadius;
    return ColoredBox(
      color: theme.tokens.scrim,
      child: LayoutBuilder(
        builder: (context, parent) {
          final size = parent.biggest;
          return Center(
            child: Container(
              constraints: BoxConstraints(
                maxWidth: size.width * 0.9,
                minWidth: size.width * 0.6,
                maxHeight: size.height * 0.78,
              ),
              decoration: ShapeDecoration(
                color: theme.tokens.background,
                shape: RoundedSuperellipseBorder(borderRadius: BorderRadius.circular(radius)),
                shadows: MuseloGlass.shadows(theme),
              ),
              child: ClipRSuperellipse(
                borderRadius: BorderRadius.circular(radius),
                child: IntrinsicWidth(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [SizedBox(height: scaleSizeH(8)), ...children],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
