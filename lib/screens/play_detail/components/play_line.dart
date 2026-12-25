import 'package:flutter/widgets.dart';

import '../../../components/common/dashed_border.dart';
import '../../../components/common/icon.dart';
import '../../../components/common/text.dart';
import '../../../plugins/lyric.dart';
import '../../../theme/theme.dart';
import '../../../utils/common.dart';
import '../../../utils/pixel_ratio.dart';
import '../../../utils/frame.dart';
import '../../../theme/tokens/tokens.dart';

/// 歌词列表的滚动快照：当前滚动偏移与视口高度。
class LyricScrollInfo {
  final double contentOffsetY;
  final double layoutHeight;
  const LyricScrollInfo(this.contentOffsetY, this.layoutHeight);
}

/// 歌词列表布局信息：首尾留白高度 [spaceHeight] 与各行实测行高（未测量为 null）。
/// 由 LyricList 持有并原地更新，[PlayLine] 共享同一实例读取。
class LyricListLayoutInfo {
  double spaceHeight = 0;
  List<double?> lineHeights = [];
}

/// 用户拖动歌词时显示的定位线：视口 40% 高度处的虚线、该位置歌词行的时间和播放按钮，
/// 点按播放按钮跳转到该行。由 LyricList 通过 [PlayLineState] 的方法推送滚动与布局数据并控制显隐。
class PlayLine extends StatefulWidget {
  /// 点按播放按钮时回调，参数为目标行时间（秒）。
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

  /// 以 300ms 缓入缓出淡入或淡出（每次都从当前值走满 300ms）。
  void _setShow(bool visible) {
    if (!mounted) return;
    _opsAnim
        .animateTo(
          visible ? 1 : 0,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeInOut,
        )
        .then((_) {
          // 只在淡出完整结束时才移除；若中途被再次显示打断，TickerFuture 不会完成，不会误隐藏。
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

  /// 显示或隐藏定位线。显示时先挂载再在下一帧淡入，隐藏则淡出结束后卸载。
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

    // 找出底边越过视口 40% 位置的第一行，作为定位线所指的行。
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

/// 定位线上的播放按钮：按下立即降到 0.2 不透明度，松开或取消时以 250ms easeInOutQuad 恢复，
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

/// 沿绘制区域底边画一条 1 像素粗的虚线。
class _DashedLinePainter extends CustomPainter {
  final Color color;
  const _DashedLinePainter(this.color);
  @override
  void paint(Canvas canvas, Size size) {
    final y = size.height - 0.5;
    paintDashedPath(canvas, Path()..moveTo(0, y)..lineTo(size.width, y), color, 1);
  }

  @override
  bool shouldRepaint(covariant _DashedLinePainter oldDelegate) =>
      oldDelegate.color != color;
}
