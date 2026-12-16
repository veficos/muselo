import 'package:flutter/widgets.dart';

import '../../../components/common/button.dart';
import '../../../components/common/dashed_border.dart';
import '../../../components/common/icon.dart';
import '../../../components/common/text.dart';
import '../../../plugins/lyric.dart';
import '../../../theme/theme.dart';
import '../../../utils/common.dart';
import '../../../utils/pixel_ratio.dart';
import '../../../utils/frame.dart';
import '../../../utils/native_modules/play_line_animation.dart';
import '../../../utils/native_modules/play_line_native_view.dart';
import '../../../components/common/text_shadow.dart';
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
  late final PlayLineOpacity _opsAnim;
  int _time = 0;

  void _setShow(bool visible) {
    if (!mounted) return;
    _opsAnim.start(visible, (_) {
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
    _opsAnim = PlayLineOpacity(vsync: this);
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
                child: playLineNativeDisplayEnabled
                    ? ValueListenableBuilder<bool>(
                        valueListenable: textShadowNotifier,
                        builder: (context, shadow, child) => PlayLineNativeView(
                          animation: _opsAnim,
                          onPlay: widget.onPlayLine,
                          props: {
                            'label': timeLabel,
                            'time': _time,
                            'fontSize': setSpText(13),
                            'iconSize': scaleSizeW(18),
                            'textColor': theme.tokens.accent.toARGB32(),
                            'buttonColor': theme.tokens.accent.toARGB32(),
                            'lineColor': theme.tokens.separator.toARGB32(),
                            'lineWidth': 1.0,
                            'lineMargin': scaleSizeW(30),
                            'gap': scaleSizeW(5),
                            'buttonPaddingLeft': scaleSizeW(5),
                            'buttonPaddingRight': scaleSizeW(15),
                            'lineTop': baseline + setSpText(-10),
                            'contentHeight': lineContentHeight,
                            'labelRight': setSpText(45),
                            'labelBottom':
                                boxHeight -
                                baseline -
                                scaleSizeH(2) +
                                setSpText(3),
                            'direction': Directionality.of(context).name,
                            'shadow': shadow,
                            'shadowColor': theme.tokens.shadow.toARGB32(),
                          },
                        ),
                      )
                    : _PlayLineOpacityView(
                        animation: _opsAnim,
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
                                  MuseloTouchableOpacity(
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

/// Native graph ownership follows the actual animated subtree lifecycle.
class _PlayLineOpacityView extends StatefulWidget {
  const _PlayLineOpacityView({required this.animation, required this.child});
  final PlayLineOpacity animation;
  final Widget child;
  @override
  State<_PlayLineOpacityView> createState() => _PlayLineOpacityViewState();
}

class _PlayLineOpacityViewState extends State<_PlayLineOpacityView> {
  @override
  void initState() {
    super.initState();
    widget.animation.attach();
  }

  @override
  void dispose() {
    widget.animation.detach();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      FadeTransition(opacity: widget.animation, child: widget.child);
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
