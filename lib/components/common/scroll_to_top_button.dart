import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/widgets.dart';

import '../../lang/i18n.dart';
import '../../theme/tokens/tokens.dart';
import '../glass/chrome_inset.dart';
import '../glass/glass.dart';
import '../ios/ios_theme.dart';

/// 长列表右下角的「回到顶部」按钮：向下滚过约一屏半后淡入，回到顶部附近淡出。
///
/// 放在列表所在 Stack 里，自动避开底部浮动区（迷你播放器 / 导航胶囊，见 [ChromeInset]）。
/// [hidden] 为 true（如多选模式，底部有操作条）时不显示。
class ScrollToTopButton extends StatefulWidget {
  final ScrollController controller;
  final bool hidden;
  const ScrollToTopButton({super.key, required this.controller, this.hidden = false});

  @override
  State<ScrollToTopButton> createState() => _ScrollToTopButtonState();
}

class _ScrollToTopButtonState extends State<ScrollToTopButton> {
  bool _visible = false;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_update);
  }

  @override
  void didUpdateWidget(ScrollToTopButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.controller, widget.controller)) {
      oldWidget.controller.removeListener(_update);
      widget.controller.addListener(_update);
      _update();
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_update);
    super.dispose();
  }

  void _update() {
    final c = widget.controller;
    if (!c.hasClients || c.positions.length != 1) return;
    final p = c.position;
    if (!p.hasContentDimensions) return;
    // 出现与消失用不同阈值，停在边界附近时不会反复闪烁。
    final show = _visible ? p.pixels > p.viewportDimension * 0.6 : p.pixels > p.viewportDimension * 1.5;
    if (show != _visible) setState(() => _visible = show);
  }

  void _scrollToTop() {
    final c = widget.controller;
    if (!c.hasClients) return;
    IosHaptics.light();
    final p = c.position;
    if (MuseloMotion.reduceMotion(context)) {
      c.jumpTo(p.minScrollExtent);
      return;
    }
    // 很长的列表先跳到两屏以内再动画，避免一路构建成百上千行、动画拖得很长。
    final near = p.viewportDimension * 2;
    if (p.pixels > near) c.jumpTo(near);
    c.animateTo(p.minScrollExtent, duration: MuseloMotion.standard, curve: MuseloMotion.standardCurve);
  }

  @override
  Widget build(BuildContext context) {
    final show = _visible && !widget.hidden;
    return Positioned(
      right: MuseloSpace.gutter,
      bottom: ChromeInset.bottomOf(context) + MuseloSpace.sm,
      child: IgnorePointer(
        ignoring: !show,
        child: AnimatedOpacity(
          opacity: show ? 1 : 0,
          duration: MuseloMotion.of(context, MuseloMotion.standard),
          curve: MuseloMotion.standardCurve,
          child: AnimatedScale(
            scale: show ? 1 : 0.8,
            duration: MuseloMotion.of(context, MuseloMotion.standard),
            curve: MuseloMotion.standardCurve,
            child: GlassIconButton(
              'arrow_up',
              iconData: CupertinoIcons.arrow_up,
              size: 44,
              iconSize: 20,
              semanticLabel: context.t('list_scroll_to_top'),
              onPress: _scrollToTop,
            ),
          ),
        ),
      ),
    );
  }
}
