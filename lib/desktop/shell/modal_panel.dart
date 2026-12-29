import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../../theme/theme.dart';
import '../../theme/tokens/tokens.dart';
import 'controls.dart';

/// PC 上对话框 / 弹出面板的外框：居中浮在窗口上，形态与设置窗口一致（实底、12pt 圆角、细边框、投影），
/// 顶部是 [DesktopPanelHeader]（标题居中，关闭按钮与窗口关闭按钮同侧），出现时淡入并轻微放大。
///
/// 手机上从底部升起的 sheet（MuseloDialog、MuseloPopup）和顶部面板在 PC 上都改用它：
/// 没有抓手条和下拉关闭，也不会铺满窗口宽度盖住窗口按钮。Esc 与点击面板外关闭由外层 MuseloModal 负责。
class DesktopModalPanel extends StatelessWidget {
  final String title;
  final VoidCallback? onClose;
  final Widget child;

  /// 面板最大宽度；窗口较窄时再收窄（两侧至少各留 32）。
  final double width;

  /// 固定高度；为 null 时按内容自适应。两种情况下都不超过窗口高度的 82%。
  final double? height;
  const DesktopModalPanel({super.key, required this.title, required this.child, this.onClose, this.width = 520, this.height});

  /// 面板外框的装饰，设置窗口与对话框共用。
  static BoxDecoration decoration(BuildContext context) {
    final tokens = context.theme.tokens;
    return BoxDecoration(
      color: Color.alphaBlend(tokens.surface, tokens.background.withValues(alpha: 1)),
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: tokens.separator, width: 0.5),
      boxShadow: [BoxShadow(color: tokens.shadow, blurRadius: 40, offset: const Offset(0, 16))],
    );
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final w = math.min(width, size.width - 64);
    final maxH = size.height * 0.82;
    final showHeader = title.isNotEmpty || onClose != null;
    return Center(
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: 1),
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOutCubic,
        builder: (context, t, child) => Opacity(
          opacity: t,
          child: Transform.scale(scale: 0.96 + 0.04 * t, child: child),
        ),
        child: Container(
          width: w,
          height: height == null ? null : math.min(height!, maxH),
          constraints: BoxConstraints(maxHeight: maxH),
          clipBehavior: Clip.antiAlias,
          decoration: decoration(context),
          child: Column(
            mainAxisSize: height == null ? MainAxisSize.min : MainAxisSize.max,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (showHeader) DesktopPanelHeader(title: title, onClose: onClose),
              Flexible(fit: height == null ? FlexFit.loose : FlexFit.tight, child: child),
              const SizedBox(height: 8),
            ],
          ),
        ),
      ),
    );
  }
}
