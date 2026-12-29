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

// 经典样式的设计尺寸（pt）：轨道高 3.6，上下各留 10 作为触控余量。
const _progressContentPadding = 10.0;
const _progressHeight = 3.6;
const _progressContentHeight = _progressContentPadding * 2 + _progressHeight;

/// 进度条的点按 / 拖动区域高度：视觉上仍是细轨道，但触控高度不低于 44pt（HIG 最小点按区域）。
double get _hitHeight {
  final h = scaleSizeH(_progressContentHeight);
  return h < MuseloSize.touchTarget ? MuseloSize.touchTarget : h;
}

/// 播放详情页的可拖动进度条，按主题 controls.progress 渲染为 iOS 细胶囊样式或带圆点的经典样式。
///
/// [progress] 与 [buffered] 为 0–1 的比例，[duration] 为总时长（秒，可能是旧数据中的字符串或数字）。
/// 拖动 / 点按结束时通过 appEvent.setProgress 跳转；同时提供滑块语义供读屏操作。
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
  // 元素被移出树（deactivate）后不能再 setState；此时同时释放拖动状态，重新插入时恢复。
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

  /// 读屏 / 键盘微调的步长（秒）：与 iOS 系统播放器一致，每次 ±10 秒。
  static const _semanticStep = 10.0;

  @override
  Widget build(BuildContext context) {
    final bar = context.theme.controls.progress == MuseloProgressStyle.ios ? _buildIos(context) : _buildClassic(context);
    return _semantics(context, bar);
  }

  /// 给细轨道补上滑块语义：否则它只是裸 GestureDetector，VoiceOver / TalkBack 完全读不到，
  /// 视障用户也无法快进快退。value 读作「1:23 / 4:05」，上下轻扫各跳 10 秒；时长无效时不提供调节动作。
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
        // 语义统一由外层 Semantics(slider) 提供，避免手势再暴露一组 scroll / tap 动作。
        excludeFromSemantics: true,
        onHorizontalDragStart: (d) => _drag.onDragStart(d.globalPosition.dx, d.localPosition.dx),
        onHorizontalDragUpdate: (d) => _drag.onDrag(d.globalPosition.dx),
        onHorizontalDragEnd: (_) => _drag.onDragEnd(),
        onHorizontalDragCancel: () => _drag.onDragEnd(),
        onTapDown: (d) => _drag.onDragStart(d.globalPosition.dx, d.localPosition.dx),
        onTapUp: (_) => _drag.onDragEnd(),
      );

  /// iOS 播放器样式：细胶囊轨道、没有圆点；按住拖动时轨道加粗，已播放部分跟随手指。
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

  /// 经典样式：底轨、缓冲、已播放三层细条，已播放末端带圆点；拖动时原进度变淡，拖动位置单独显示。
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
