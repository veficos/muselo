import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import '../../../theme/tokens/tokens.dart' show MuseloSize;
import '../../../utils/pixel_ratio.dart';
import '../../../utils/platform_features.dart' show isDesktopPlatform;
import 'package:flutter/cupertino.dart' show CupertinoIcons;

/// iOS 风格的勾选圆圈：未选中是空心圆，选中时以 200ms 缩放动画出现 [tintColorTrue] 色的实心勾。
/// 自带勾选框语义节点（checked / enabled / liveRegion）。
class MuseloCheckboxIcon extends StatefulWidget {
  /// 取值 'checked' | 'unchecked' | 'indeterminate'。
  final String status;
  final bool disabled;
  final VoidCallback? onPress;
  /// 尺寸倍率，基准是 24pt 的圆圈。
  final double size;
  final Color tintColorTrue;
  final Color tintColorFalse;
  const MuseloCheckboxIcon({
    super.key,
    required this.status,
    this.disabled = false,
    this.onPress,
    this.size = 1,
    required this.tintColorTrue,
    required this.tintColorFalse,
  });
  @override
  State<MuseloCheckboxIcon> createState() => _MuseloCheckboxIconState();
}

class _MuseloCheckboxIconState extends State<MuseloCheckboxIcon>
    with SingleTickerProviderStateMixin {
  late final AnimationController _anim;

  @override
  void didUpdateWidget(covariant MuseloCheckboxIcon oldWidget) {
    super.didUpdateWidget(oldWidget);
    final checked = widget.status == 'checked';
    if ((oldWidget.status == 'checked') != checked) {
      _anim.animateTo(
        checked ? 1 : 0,
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeInOut,
      );
    }
  }

  @override
  void initState() {
    super.initState();
    _anim = AnimationController(
      vsync: this,
      value: widget.status == 'checked' ? 1 : 0,
    );
  }

  @override
  void dispose() {
    _anim.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final padding = scaleSizeW(4);
    final iconSize = scaleSizeW(24 * widget.size);
    // 外观为 24pt 圆圈 + 4pt 边距（共 32pt）；手机端把点按区补到 HIG 的 44pt：左侧多出的部分用负左边距伸到前面
    // （不占排版宽度，圆圈位置不变），右侧紧挨同样可点的标签所以不补，上下各补一半。桌面用鼠标，保持原样。
    final hit = isDesktopPlatform ? 0.0 : MuseloSize.touchTarget;
    final start = math.max(padding, hit - iconSize - padding);
    final vertical = math.max(padding, (hit - iconSize) / 2);
    final icon = widget.status == 'indeterminate'
        ? CupertinoIcons.minus_circle_fill
        : CupertinoIcons.checkmark_circle_fill;
    return _NegativeLeftMargin(
      margin: start,
      checked: widget.status == 'checked',
      enabled: !widget.disabled,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.disabled ? null : widget.onPress,
        child: Padding(
          padding: EdgeInsets.fromLTRB(start, vertical, padding, vertical),
          child: Stack(
            alignment: Alignment.center,
            children: [
              Icon(
                CupertinoIcons.circle,
                size: iconSize,
                color: widget.tintColorFalse,
              ),
              ScaleTransition(
                scale: _anim,
                child: Icon(
                  icon,
                  size: iconSize,
                  color: widget.tintColorTrue,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 负的前导边距（对应 Yoga 的负 margin）：子组件保持自身尺寸、绘制在 x = -margin 处，在父布局里只占
/// (子宽 - margin)。同时承载勾选框的语义节点，角色与状态对应原 Pressable 的
/// accessibilityRole="checkbox"、accessibilityLiveRegion="polite"。
class _NegativeLeftMargin extends SingleChildRenderObjectWidget {
  final double margin;
  final bool checked;
  final bool enabled;
  const _NegativeLeftMargin({
    required this.margin,
    required this.checked,
    required this.enabled,
    required super.child,
  });
  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderNegativeLeftMargin(margin, checked, enabled);
  @override
  void updateRenderObject(
    BuildContext context,
    _RenderNegativeLeftMargin renderObject,
  ) => renderObject
    ..margin = margin
    ..checked = checked
    ..enabled = enabled;
}

class _RenderNegativeLeftMargin extends RenderShiftedBox {
  _RenderNegativeLeftMargin(this._margin, this._checked, this._enabled)
    : super(null);
  double _margin;
  bool _checked;
  bool _enabled;
  set margin(double v) {
    if (v == _margin) return;
    _margin = v;
    markNeedsLayout();
  }

  set checked(bool v) {
    if (v == _checked) return;
    _checked = v;
    markNeedsSemanticsUpdate();
  }

  set enabled(bool v) {
    if (v == _enabled) return;
    _enabled = v;
    markNeedsSemanticsUpdate();
  }

  @override
  void performLayout() {
    final c = child;
    if (c == null) {
      size = constraints.smallest;
      return;
    }
    c.layout(
      constraints.loosen().copyWith(maxWidth: constraints.maxWidth + _margin),
      parentUsesSize: true,
    );
    (c.parentData! as BoxParentData).offset = Offset(-_margin, 0);
    final w = c.size.width - _margin;
    size = constraints.constrain(Size(w < 0 ? 0 : w, c.size.height));
  }

  @override
  Size computeDryLayout(covariant BoxConstraints constraints) {
    final c = child;
    if (c == null) return constraints.smallest;
    final childSize = c.getDryLayout(
      constraints.loosen().copyWith(maxWidth: constraints.maxWidth + _margin),
    );
    final w = childSize.width - _margin;
    return constraints.constrain(Size(w < 0 ? 0 : w, childSize.height));
  }

  @override
  double computeMinIntrinsicWidth(double height) {
    final w = super.computeMinIntrinsicWidth(height) - _margin;
    return w < 0 ? 0 : w;
  }

  @override
  double computeMaxIntrinsicWidth(double height) {
    final w = super.computeMaxIntrinsicWidth(height) - _margin;
    return w < 0 ? 0 : w;
  }

  @override
  // 伸到左侧边界外的区域也要能点中，所以不做 size 范围检查，直接交给子组件判断。
  bool hitTest(BoxHitTestResult result, {required Offset position}) {
    if (hitTestChildren(result, position: position)) {
      result.add(BoxHitTestEntry(this, position));
      return true;
    }
    return false;
  }

  @override
  Rect get paintBounds =>
      Offset(-_margin, 0) & Size(size.width + _margin, size.height);

  @override
  Rect get semanticBounds => paintBounds;

  @override
  void describeSemanticsConfiguration(SemanticsConfiguration config) {
    super.describeSemanticsConfiguration(config);
    config
      ..isSemanticBoundary = true
      ..isChecked = _checked
      ..isEnabled = _enabled
      ..liveRegion = true;
  }
}
