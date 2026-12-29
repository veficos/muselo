import 'package:flutter/widgets.dart';

import '../../event/app_event.dart';
import '../../utils/legacy_string.dart' show legacyJsonNumber;
import '../../theme/theme.dart';
import '../../theme/tokens/tokens.dart';
import '../../utils/hooks/use_drag.dart';

/// 一段进度条。宽度比例大于 1 时不截断（保持旧实现行为），否则夹在 0–1 之间。
Widget _bar(double widthFactor, Color? color) => FractionallySizedBox(
  alignment: Alignment.centerLeft,
  widthFactor: widthFactor.isFinite && widthFactor > 1
      ? widthFactor
      : widthFactor.clamp(0.0, 1.0).toDouble(),
  heightFactor: 1,
  child: DecoratedBox(
    decoration: BoxDecoration(
      color: color,
      borderRadius: BorderRadius.circular(3),
    ),
  ),
);

/// 播放栏使用的紧凑进度条：铺满父级大小，底层为缓冲 / 已播放条，上层是透明的拖动与点按手势区。
///
/// [progress] 与 [buffered] 为 0–1 的比例，[duration] 为总时长（秒）；松手时通过 appEvent.setProgress 跳转。
/// [paddingTop] 只下移进度条本身，手势区仍覆盖整个区域。
class MuseloProgress extends StatefulWidget {
  final double progress;
  final dynamic duration;
  final double buffered;
  final double? paddingTop;
  const MuseloProgress({
    super.key,
    required this.progress,
    required this.duration,
    required this.buffered,
    this.paddingTop,
  });
  @override
  State<MuseloProgress> createState() => _MuseloProgressState();
}

class _MuseloProgressState extends State<MuseloProgress> {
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

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    return Stack(
      fit: StackFit.expand,
      children: [
        Padding(
          padding: EdgeInsets.only(top: widget.paddingTop ?? 0),
          child: Stack(
            fit: StackFit.expand,
            children: [
              _bar(1, null),
              _bar(widget.buffered, theme.tokens.controlTrack),
              if (_draging) ...[
                _bar(widget.progress, theme.tokens.accentSolid.withValues(alpha: 0.4)),
                _bar(_dragProgress, theme.tokens.accentSolid),
              ] else
                _bar(widget.progress, theme.tokens.accentSolid),
            ],
          ),
        ),
        LayoutBuilder(
          builder: (context, c) {
            _drag.onLayout(c.maxWidth);
            return GestureDetector(
              behavior: HitTestBehavior.opaque,
              onHorizontalDragStart: (d) =>
                  _drag.onDragStart(d.globalPosition.dx, d.localPosition.dx),
              onHorizontalDragUpdate: (d) => _drag.onDrag(d.globalPosition.dx),
              onHorizontalDragEnd: (_) => _drag.onDragEnd(),
              onHorizontalDragCancel: () => _drag.onDragEnd(),
              onTapDown: (d) =>
                  _drag.onDragStart(d.globalPosition.dx, d.localPosition.dx),
              onTapUp: (_) => _drag.onDragEnd(),
              // 点按被取消（例如手势竞争输给了外层滚动）且尚未进入拖动时，结束这次按下。
              onTapCancel: () {
                if (_drag.isDraging && !_draging) _drag.onDragEnd();
              },
            );
          },
        ),
      ],
    );
  }
}
