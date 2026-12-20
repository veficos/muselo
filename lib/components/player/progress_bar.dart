import 'package:flutter/widgets.dart';

import '../../components/common/icon.dart';
import '../../event/app_event.dart';
import '../../lang/i18n.dart';
import '../../utils/common.dart' show formatPlayTime2;
import '../../utils/legacy_string.dart' show legacyJsonNumber;
import '../../theme/theme.dart';
import '../../utils/hooks/use_drag.dart';
import '../../utils/pixel_ratio.dart';
import '../../theme/tokens/tokens.dart';

const _progressContentPadding = 10.0;
const _progressHeight = 3.6;
const _progressContentHeight = _progressContentPadding * 2 + _progressHeight;

/// 进度条的点按 / 拖动区域：视觉上仍是细轨道，但触控高度不低于 44pt（HIG 最小点按区域）。
double get _hitHeight {
  final h = scaleSizeH(_progressContentHeight);
  return h < MuseloSize.touchTarget ? MuseloSize.touchTarget : h;
}

class MuseloProgressBar extends StatefulWidget {
  final double progress;
  final dynamic duration;
  final double buffered;
  const MuseloProgressBar({
    super.key,
    required this.progress,
    required this.duration,
    required this.buffered,
  });
  @override
  State<MuseloProgressBar> createState() => _MuseloProgressBarState();
}

class _MuseloProgressBarState extends State<MuseloProgressBar> {
  bool _attached = true;
  bool _draging = false;
  double _dragProgress = 0;
  late final DragHelper _drag = DragHelper(
    (p) => appEvent.setProgress(p * legacyJsonNumber(widget.duration)),
    (d) {
      if (_attached) setState(() => _draging = d);
    },
    (p) {
      if (_attached) setState(() => _dragProgress = p);
    },
  );

  @override
  void deactivate() {
    _attached = false;
    _drag.dispose();
    super.deactivate();
  }

  @override
  void activate() {
    super.activate();
    _attached = true;
  }

  @override
  void dispose() {
    _drag.dispose();
    super.dispose();
  }

  /// 读屏 / 键盘微调的步长：与 iOS 系统播放器一致，每次 ±10 秒。
  static const _semanticStep = 10.0;

  @override
  Widget build(BuildContext context) {
    final bar = context.theme.controls.progress == MuseloProgressStyle.ios ? _buildIos(context) : _buildClassic(context);
    return _semantics(context, bar);
  }

  /// 给细轨道补上滑块语义：否则它只是个裸 GestureDetector，VoiceOver / TalkBack 完全读不到，
  /// 视障用户也没法快进快退。value 读作「1:23 / 4:05」，上下轻扫各跳 10 秒。
  Widget _semantics(BuildContext context, Widget child) {
    final duration = legacyJsonNumber(widget.duration).toDouble();
    final valid = duration.isFinite && duration > 0;
    final p = widget.progress.isFinite ? widget.progress.clamp(0.0, 1.0) : 0.0;
    final now = valid ? p * duration : 0.0;
    String text(double sec) => '${formatPlayTime2(sec)} / ${formatPlayTime2(valid ? duration : 0)}';
    final up = valid ? (now + _semanticStep).clamp(0.0, duration) : 0.0;
    final down = valid ? (now - _semanticStep).clamp(0.0, duration) : 0.0;
    return Semantics(
      container: true,
      slider: true,
      label: context.t('player_progress'),
      value: text(now),
      increasedValue: valid ? text(up) : null,
      decreasedValue: valid ? text(down) : null,
      onIncrease: valid ? () => appEvent.setProgress(up) : null,
      onDecrease: valid ? () => appEvent.setProgress(down) : null,
      child: child,
    );
  }

  Widget _gesture() => GestureDetector(
        behavior: HitTestBehavior.opaque,
        // 语义由外层 Semantics(slider) 统一提供，避免手势再暴露一组 scroll / tap 动作
        excludeFromSemantics: true,
        onHorizontalDragStart: (d) => _drag.onDragStart(d.globalPosition.dx, d.localPosition.dx),
        onHorizontalDragUpdate: (d) => _drag.onDrag(d.globalPosition.dx),
        onHorizontalDragEnd: (_) => _drag.onDragEnd(),
        onHorizontalDragCancel: () => _drag.onDragEnd(),
        onTapDown: (d) => _drag.onDragStart(d.globalPosition.dx, d.localPosition.dx),
        onTapUp: (_) => _drag.onDragEnd(),
      );

  /// iOS 播放器进度条：细胶囊轨道、无圆点；按住拖动时轨道加粗，已播放部分随手指走。
  Widget _buildIos(BuildContext context) {
    final t = context.theme.tokens;
    final contentH = _hitHeight;
    final h = scaleSizeH(_draging ? 10 : 5);
    final p = (_draging ? _dragProgress : widget.progress);
    double frac(double v) => v.isFinite ? v.clamp(0.0, 1.0) : 0;
    return SizedBox(
      height: contentH,
      width: double.infinity,
      child: LayoutBuilder(builder: (context, c) {
        _drag.onLayout(c.maxWidth);
        Widget fill(double f, Color color) => FractionallySizedBox(
              alignment: Alignment.centerLeft,
              widthFactor: frac(f),
              heightFactor: 1,
              child: ColoredBox(color: color),
            );
        return Stack(children: [
          Center(
            child: AnimatedContainer(
              duration: MuseloMotion.of(context, MuseloMotion.fast),
              curve: MuseloMotion.standardCurve,
              height: h,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(h / 2),
                child: Stack(fit: StackFit.expand, children: [
                  ColoredBox(color: t.controlTrack),
                  fill(widget.buffered, t.controlTrack),
                  fill(p, _draging ? t.accentSolid : t.accentSolid.withValues(alpha: t.accentSolid.a * 0.9)),
                ]),
              ),
            ),
          ),
          Positioned.fill(key: const ValueKey('progress-gesture'), child: _gesture()),
        ]);
      }),
    );
  }

  Widget _buildClassic(BuildContext context) {
    final theme = context.theme;
    final barH = scaleSizeH(_progressHeight);
    final contentH = _hitHeight;
    final pad = (contentH - barH) / 2;
    final dotSize = scaleSizeW(_progressContentHeight * 0.8);
    return SizedBox(
      height: contentH,
      width: double.infinity,
      child: LayoutBuilder(
        builder: (context, c) {
          final w = c.maxWidth;
          _drag.onLayout(w);
          Widget bar(double p, Color color, {bool dot = false}) {
            final bw = w * (p.isFinite && p > 1 ? p : p.clamp(0.0, 1.0));
            return Positioned(
              left: 0,
              top: pad,
              width: bw,
              height: barH,
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  Positioned.fill(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: color,
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                  ),
                  if (dot)
                    Positioned(
                      right: -dotSize / 2,
                      top: -(dotSize - barH) / 2,
                      width: dotSize,
                      height: dotSize,
                      child: Center(
                        child: MuseloIcon(
                          'full_stop',
                          color: theme.tokens.accentSolid,
                          rawSize: dotSize,
                        ),
                      ),
                    ),
                ],
              ),
            );
          }

          return Stack(
            clipBehavior: Clip.none,
            children: [
              bar(1, theme.tokens.accentSolid.withValues(alpha: 0.16)),
              bar(widget.buffered, theme.tokens.accentSolid.withValues(alpha: 0.24)),
              if (_draging) ...[
                bar(widget.progress, theme.tokens.accentSolid.withValues(alpha: 0.4)),
                bar(_dragProgress, theme.tokens.accentSolid.withValues(alpha: 0.7), dot: true),
              ] else
                bar(widget.progress, theme.tokens.accentSolid.withValues(alpha: 0.7), dot: true),
              Positioned.fill(key: const ValueKey('progress-gesture'), child: _gesture()),
            ],
          );
        },
      ),
    );
  }
}
