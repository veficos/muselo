import 'package:flutter/widgets.dart';

import '../../../components/common/dashed_border.dart';
import '../../../components/common/icon.dart';
import '../../../components/common/text.dart';
import '../../../plugins/lyric.dart';
import '../../../theme/theme.dart';
import '../../../utils/common.dart';
import '../../../utils/pixel_ratio.dart';
import '../../../utils/frame.dart';
import '../../../utils/animation_curve.dart';
import '../../../theme/tokens/tokens.dart';

/// 对应 NativeScrollEvent 中用到的 contentOffset.y / layoutMeasurement.height
class LyricScrollInfo {
  final double contentOffsetY;
  final double layoutHeight;
  const LyricScrollInfo(this.contentOffsetY, this.layoutHeight);
}

/// 歌词列表布局：首尾留白高度 [spaceHeight] 与各行行高（未测量的行为 null）。
class LyricListLayoutInfo {
  double spaceHeight = 0;
  List<double?> lineHeights = [];
}

class PlayLine extends StatefulWidget {
  /// time：秒
  final void Function(double time) onPlayLine;
  const PlayLine({super.key, required this.onPlayLine});
  @override
  State<PlayLine> createState() => PlayLineState();
}

class PlayLineState extends State<PlayLine>
    with SingleTickerProviderStateMixin {
  LyricScrollInfo? _scrollInfo;
  LyricListLayoutInfo _listLayoutInfo = LyricListLayoutInfo();
  Lines _lyricLines = [];
  bool _visible = false;
  late final AnimationController _opsAnim;
  int _time = 0;

  /// RN Animated.timing 默认：300ms、Easing.inOut(Easing.ease)，总是从当前值走满 300ms。
  void _setShow(bool visible) {
    if (!mounted) return;
    _opsAnim
        .animateTo(
          visible ? 1 : 0,
          duration: const Duration(milliseconds: 300),
          curve: const ReactNativeTimingCurve(),
        )
        .then((_) {
          // 只在淡出真正走完时隐藏；中途又被显示打断时 TickerFuture 不会完成
          if (!visible && mounted) setState(() => _visible = false);
        });
  }

  void updateScrollInfo(LyricScrollInfo? scrollInfo) {
    if (mounted) setState(() => _scrollInfo = scrollInfo);
  }

  void updateLayoutInfo(LyricListLayoutInfo listLayoutInfo) {
    if (mounted) setState(() => _listLayoutInfo = listLayoutInfo);
  }

  void updateLyricLines(Lines lyricLines) {
    if (mounted) setState(() => _lyricLines = lyricLines);
  }

  void setVisible(bool visible) {
    if (!mounted) return;
    if (visible) setState(() => _visible = true);
    requestAnimationFrame(() => _setShow(visible));
  }

  void _handlePlayLine() {
    widget.onPlayLine(_time / 1000);
  }

  @override
  void initState() {
    super.initState();
    _opsAnim = AnimationController(vsync: this);
  }

  @override
  void dispose() {
    _opsAnim.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scrollInfo = _scrollInfo;
    if (scrollInfo == null || !_visible) return const SizedBox.shrink();
    final theme = context.theme;

    final offset = scrollInfo.contentOffsetY + scrollInfo.layoutHeight * 0.4;
    var lineOffset = _listLayoutInfo.spaceHeight;
    var targetLineNum = -1;
    final lineHeights = _listLayoutInfo.lineHeights;
    for (var line = 0; line < lineHeights.length; line++) {
      lineOffset += lineHeights[line] ?? 0;
      if (lineOffset < offset) continue;
      targetLineNum = line;
      break;
    }
    if (targetLineNum == -1) targetLineNum = lineHeights.length - 1;
    _time = targetLineNum >= 0 && targetLineNum < _lyricLines.length
        ? _lyricLines[targetLineNum].time
        : 0;
    final timeLabel = formatPlayTime2(_time / 1000);

    const baseline = 40.0;
    const boxHeight = 80.0;
    final lineContentHeight = scaleSizeH(20);
    return Positioned.fill(
      child: LayoutBuilder(
        builder: (context, c) {
          return Stack(
            children: [
              Positioned(
                top: c.maxHeight * 0.4 - baseline,
                left: 0,
                right: 0,
                height: boxHeight,
                child: FadeTransition(
                  opacity: _opsAnim,
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      Positioned(
                        right: setSpText(45),
                        bottom:
                            boxHeight -
                            baseline -
                            scaleSizeH(2) +
                            setSpText(3),
                        child: IgnorePointer(
                          child: MuseloText(
                            timeLabel,
                            color: theme.tokens.accent,
                            size: MuseloType.ptLabel,
                          ),
                        ),
                      ),
                      Positioned(
                        left: 0,
                        right: 0,
                        top: baseline + setSpText(-10),
                        height: lineContentHeight,
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            Expanded(
                              child: IgnorePointer(
                                child: Padding(
                                  padding: EdgeInsetsDirectional.only(
                                    start: scaleSizeW(30),
                                  ),
                                  child: CustomPaint(
                                    size: const Size(double.infinity, 1),
                                    painter: _DashedLinePainter(
                                      theme.tokens.separator,
                                      View.of(context).devicePixelRatio,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            SizedBox(width: scaleSizeW(5)),
                            _PlayButton(
                              onPress: _handlePlayLine,
                              padding: EdgeInsetsDirectional.only(
                                start: scaleSizeW(5),
                                end: scaleSizeW(15),
                              ),
                              child: MuseloIcon(
                                'play',
                                color: theme.tokens.accent,
                                size: 18,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// 播放按钮：按下立即降到 0.2 不透明度，松开/取消时 250ms easeInOutQuad 回到 1，
/// 点击时播放系统点击音（对应 RN TouchableOpacity 的按压反馈）。
class _PlayButton extends StatefulWidget {
  const _PlayButton({
    required this.onPress,
    required this.padding,
    required this.child,
  });
  final VoidCallback onPress;
  final EdgeInsetsGeometry padding;
  final Widget child;
  @override
  State<_PlayButton> createState() => _PlayButtonState();
}

class _PlayButtonState extends State<_PlayButton>
    with SingleTickerProviderStateMixin {
  late final _opacity = AnimationController(vsync: this, value: 1);

  void _release() => _opacity.animateTo(
    1,
    duration: const Duration(milliseconds: 250),
    curve: Curves.easeInOutQuad,
  );

  @override
  void dispose() {
    _opacity.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
    behavior: HitTestBehavior.opaque,
    onTapDown: (_) {
      _opacity.stop();
      _opacity.value = 0.2;
    },
    onTapUp: (_) => _release(),
    onTapCancel: _release,
    onTap: () {
      Feedback.forTap(context);
      widget.onPress();
    },
    child: Padding(
      padding: widget.padding,
      child: FadeTransition(opacity: _opacity, child: widget.child),
    ),
  );
}

/// 底部 1 像素宽的虚线（由 [MuseloDashedBorder] 绘制，按 [density] 对齐像素）。
class _DashedLinePainter extends CustomPainter {
  final Color color;
  final double density;
  const _DashedLinePainter(this.color, this.density);
  @override
  void paint(Canvas canvas, Size size) {
    MuseloDashedBorder(
      density: density,
      bottom: BorderSide(color: color, width: 1),
    ).paint(canvas, Offset.zero & size);
  }

  @override
  bool shouldRepaint(covariant _DashedLinePainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.density != density;
}
