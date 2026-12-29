import 'package:flutter/cupertino.dart' show CupertinoActivityIndicator;
import 'package:flutter/widgets.dart';

import '../../theme/theme.dart';
import '../../theme/tokens/tokens.dart';
import '../../utils/pixel_ratio.dart';
import '../common/button.dart';
import '../common/text.dart';
import 'ios_theme.dart';

/// 整宽主操作按钮（iOS filled / prominent 大按钮）：主色实底、反白文字。
///
/// [loading] 时显示菊花且不可点；[onPress] 为 null 时变灰。形状（胶囊 / 圆角 / 方角）、字重以及主题自定的
/// 底色 / 文字色都取自主题 `buttons`，与 GlassPillButton 共用同一套设置。用于引导页、添加仓库、打开歌单、
/// 使用主题等场景。
class IosProminentButton extends StatelessWidget {
  final String label;
  final VoidCallback? onPress;
  final bool loading;

  /// 按钮高度，单位 pt（未缩放，内部会按屏幕缩放）。
  final double height;

  /// 为 true 时撑满可用宽度；否则按内容收紧。
  final bool expand;
  const IosProminentButton(this.label, {super.key, this.onPress, this.loading = false, this.height = 50, this.expand = true});

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final t = theme.tokens;
    final style = theme.buttons;
    final enabled = onPress != null && !loading;
    final active = enabled || loading;
    final h = scaleSizeH(height);
    final r = style.cornerRadius(h, (v) => MuseloRadius.scaled(scaleSizeW(v)));
    final bg = active ? (style.background ?? t.accentSolid) : t.fill;
    final fg = active ? (style.foreground ?? t.onAccent) : t.labelTertiary;
    return Semantics(
      button: true,
      enabled: enabled,
      label: label,
      excludeSemantics: true,
      child: MuseloTouchableOpacity(
        activeOpacity: 0.7,
        disabled: !enabled,
        onPress: onPress ?? () {},
        // 高度较紧凑（如 36pt）时视觉尺寸不变，但点按区扩到 44pt（桌面 28pt）。
        child: ButtonHitBox(
          expand: expand,
          child: AnimatedContainer(
          duration: MuseloMotion.of(context, MuseloMotion.fast),
          height: h,
          width: expand ? double.infinity : null,
          // 设置了 alignment 的容器会撑满可用宽度，所以只在 expand 时设置；不铺满时由居中的 Row 按内容收紧。
          alignment: expand ? Alignment.center : null,
          padding: EdgeInsets.symmetric(horizontal: MuseloSpace.lg),
          decoration: ShapeDecoration(color: bg, shape: RoundedSuperellipseBorder(borderRadius: BorderRadius.circular(r))),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            if (loading) ...[
              CupertinoActivityIndicator(radius: scaleSizeW(8), color: fg),
              SizedBox(width: MuseloSpace.sm),
            ],
            Flexible(child: MuseloText(label, size: IosType.ptBody, fontWeight: style.weight, color: fg, numberOfLines: 1)),
          ]),
        ),
        ),
      ),
    );
  }
}
