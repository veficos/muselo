import 'package:flutter/widgets.dart';

import '../../desktop/shell/controls.dart' show DesktopSegmented;
import '../../theme/theme.dart';
import '../../utils/platform_features.dart' show isDesktopPlatform;
import '../../utils/pixel_ratio.dart';
import '../common/text.dart';
import '../ios/ios_theme.dart' show IosHaptics;
import 'glass.dart';
import '../../theme/tokens/tokens.dart';

/// 玻璃质感的分段控件：选中段底下有滑动的高亮块，切换时有选择触觉反馈；点已选中的段不触发回调。
/// 桌面端（且有选中项时）改用紧凑的 DesktopSegmented。
class GlassSegmented<T> extends StatelessWidget {
  final List<T> values;
  final T? selected;
  final String Function(T value) labelOf;
  final ValueChanged<T> onChanged;
  final double height;
  final double itemMinWidth;
  final bool shadow;

  /// 撑满父级宽度，各段等分（iOS 搜索范围栏样式）；否则每段宽 [itemMinWidth]。
  final bool expand;
  const GlassSegmented({
    super.key,
    required this.values,
    required this.selected,
    required this.labelOf,
    required this.onChanged,
    this.height = 34,
    this.itemMinWidth = 58,
    this.shadow = false,
    this.expand = false,
  });

  @override
  Widget build(BuildContext context) {
    // PC：统一用紧凑的桌面分段控件（与本地音乐、搜索类型等桌面页面一致），靠左放，不撑满整行。
    if (isDesktopPlatform && selected != null) {
      return Align(
        alignment: AlignmentDirectional.centerStart,
        widthFactor: 1,
        heightFactor: 1,
        child: DesktopSegmented<T>(values: values, selected: selected as T, labelOf: labelOf, onChanged: onChanged),
      );
    }
    if (!expand) return _build(context, scaleSizeW(itemMinWidth));
    return LayoutBuilder(
      builder: (context, c) => _build(context, (c.maxWidth - scaleSizeW(3) * 2) / values.length),
    );
  }

  Widget _build(BuildContext context, double itemW) {
    final theme = context.theme;
    final h = scaleSizeH(height);
    final pad = scaleSizeW(3);
    final index = values.indexOf(selected as T);
    return GlassSurface(
      radius: h / 2,
      shadow: shadow,
      child: SizedBox(
        height: h,
        width: itemW * values.length + pad * 2,
        child: Padding(
          padding: EdgeInsets.all(pad),
          child: Stack(children: [
            if (index >= 0)
              AnimatedPositioned(
                duration: MuseloMotion.of(context, MuseloMotion.indicator),
                curve: MuseloMotion.indicatorCurve,
                left: itemW * index,
                top: 0,
                bottom: 0,
                width: itemW,
                child: DecoratedBox(
                  decoration: BoxDecoration(color: MuseloGlass.accentWash(theme), borderRadius: BorderRadius.circular((h - pad * 2) / 2)),
                ),
              ),
            Row(children: [
              for (final v in values)
                SizedBox(
                  width: itemW,
                  child: Semantics(
                    button: true,
                    selected: v == selected,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: v == selected
                          ? null
                          : () {
                              IosHaptics.selection();
                              onChanged(v);
                            },
                      child: Center(
                        child: MuseloText(
                          labelOf(v),
                          size: MuseloType.ptLabel,
                          numberOfLines: 1,
                          fontWeight: v == selected ? FontWeight.w600 : null,
                          color: v == selected ? MuseloGlass.accent(theme) : MuseloGlass.foreground(theme),
                        ),
                      ),
                    ),
                  ),
                ),
            ]),
          ]),
        ),
      ),
    );
  }
}
