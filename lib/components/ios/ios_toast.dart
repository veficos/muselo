import 'dart:async';

import 'package:flutter/semantics.dart';
import 'package:flutter/widgets.dart';

import '../../theme/theme.dart';
import '../../theme/tokens/tokens.dart';
import '../../utils/pixel_ratio.dart';
import '../common/modal_host.dart';
import 'ios_theme.dart';

/// 当前显示中的提示与它的自动隐藏计时器；同一时刻只保留一条提示。
OverlayEntry? _entry;
Timer? _timer;

/// 记录已移除的 entry。新提示会立即移除仍在淡出的旧提示，旧提示的淡出回调随后还会再移除一次，
/// 而对同一 OverlayEntry 重复 remove 会崩溃，所以移除前先查这里。
final _removed = Expando<bool>();

void _removeEntry(OverlayEntry entry) {
  if (_removed[entry] == true) return;
  _removed[entry] = true;
  entry.remove();
}

/// 显示 iOS 风格的轻提示（HUD 胶囊）：淡入、短暂停留后淡出，新提示会顶掉旧提示。
///
/// 插在最顶层 Overlay，打开的 sheet / 弹窗之上也可见；没有操作按钮时不拦截点击。
/// 只用于简短确认与后台结果；错误、校验与常驻状态的处理约定见 tools.dart 的 toast。
/// 停留时长：普通 2 秒，[long] 3.5 秒，带按钮 5 秒。[position] 取 'top' / 'center' / 'bottom'。
/// 同时向读屏发送播报。
///
/// 提供 [actionLabel] 与 [onAction] 时胶囊尾部多一个按钮（如「撤销」），点按后提示立即消失并调用 [onAction]。
/// 返回 false 表示当前没有可用的根 Overlay，调用方可改用系统提示。
bool showIosToast(String message, {bool long = false, String position = 'bottom', String? actionLabel, VoidCallback? onAction}) {
  final overlay = MuseloModalHostState.rootOverlay;
  if (overlay == null || !overlay.mounted) return false;
  _timer?.cancel();
  final previous = _entry;
  if (previous != null) _removeEntry(previous);
  final key = GlobalKey<_IosToastState>();
  late final OverlayEntry entry;
  void dismissNow() {
    _timer?.cancel();
    if (identical(_entry, entry)) _entry = null;
    final state = key.currentState;
    if (state == null) {
      _removeEntry(entry);
    } else {
      state.hide().whenComplete(() => _removeEntry(entry));
    }
  }

  entry = OverlayEntry(
    builder: (_) => _IosToast(
      key: key,
      message: message,
      position: position,
      actionLabel: actionLabel,
      onAction: onAction == null
          ? null
          : () {
              dismissNow();
              onAction();
            },
    ),
  );
  _entry = entry;
  overlay.insert(entry);
  SemanticsService.sendAnnouncement(View.of(overlay.context), actionLabel == null ? message : '$message, $actionLabel', TextDirection.ltr);
  _timer = Timer(Duration(milliseconds: actionLabel != null ? 5000 : long ? 3500 : 2000), () {
    final state = key.currentState;
    void remove() {
      if (identical(_entry, entry)) {
        _entry = null;
      }
      _removeEntry(entry);
    }

    if (state == null) {
      remove();
    } else {
      state.hide().whenComplete(remove);
    }
  });
  return true;
}

class _IosToast extends StatefulWidget {
  final String message;
  final String position;
  final String? actionLabel;
  final VoidCallback? onAction;
  const _IosToast({super.key, required this.message, required this.position, this.actionLabel, this.onAction});
  @override
  State<_IosToast> createState() => _IosToastState();
}

class _IosToastState extends State<_IosToast> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: MuseloMotion.fast, reverseDuration: MuseloMotion.exit)..forward();

  Future<void> hide() => _c.reverse();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  Widget _content(MuseloTheme theme) {
    final style = TextStyle(
      color: theme.tokens.onToast,
      fontSize: setSpText(IosType.ptSubhead),
      fontWeight: IosType.medium,
      decoration: TextDecoration.none,
    );
    final text = Text(widget.message, textAlign: TextAlign.center, style: style);
    final label = widget.actionLabel;
    final onAction = widget.onAction;
    if (label == null || onAction == null) return text;
    // 文字最多两行；按钮固定在尾部，点按区上下撑满胶囊、宽至少 44pt。
    return Row(mainAxisSize: MainAxisSize.min, children: [
      Flexible(child: Text(widget.message, style: style, maxLines: 2, overflow: TextOverflow.ellipsis)),
      Semantics(
        button: true,
        label: label,
        excludeSemantics: true,
        onTap: onAction,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onAction,
          child: ConstrainedBox(
            constraints: BoxConstraints(minWidth: IosMetrics.touchTarget),
            child: Padding(
              padding: EdgeInsetsDirectional.only(start: MuseloSpace.md),
              child: Text(label, textAlign: TextAlign.end, style: style.copyWith(fontWeight: IosType.bold)),
            ),
          ),
        ),
      ),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final align = switch (widget.position) {
      'top' => Alignment.topCenter,
      'center' => Alignment.center,
      _ => Alignment.bottomCenter,
    };
    // 底部提示要放在迷你播放器 / 标签栏之上；带按钮的提示再往上抬，
    // 避开迷你播放器（底部两层胶囊时约 140pt 高），以免误点到播放器。
    final offset = widget.position == 'center' ? 0.0 : scaleSizeH(widget.position == 'top' ? 12 : widget.onAction != null ? 150 : 96);
    final curve = CurvedAnimation(parent: _c, curve: IosMotion.standard, reverseCurve: IosMotion.exit);
    final reduce = IosMotion.reduceMotion(context);
    return Positioned.fill(
      child: IgnorePointer(
        ignoring: widget.onAction == null,
        child: SafeArea(
          child: Align(
            alignment: align,
            child: Padding(
              padding: EdgeInsetsDirectional.only(
                top: widget.position == 'top' ? offset : 0,
                bottom: widget.position == 'bottom' ? offset : 0,
                start: MuseloSpace.xxl,
                end: MuseloSpace.xxl,
              ),
              child: FadeTransition(
                opacity: curve,
                child: ScaleTransition(
                  scale: reduce ? const AlwaysStoppedAnimation(1) : Tween(begin: 0.92, end: 1.0).animate(curve),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: scaleSizeW(320)),
                    child: DecoratedBox(
                      decoration: ShapeDecoration(
                        color: theme.tokens.toastBackground,
                        shape: const StadiumBorder(),
                        shadows: [BoxShadow(color: theme.tokens.shadow, blurRadius: 16, offset: const Offset(0, 4))],
                      ),
                      child: Padding(
                        padding: EdgeInsets.symmetric(horizontal: MuseloSpace.lg + MuseloSpace.xs, vertical: MuseloSpace.sm + 2),
                        child: _content(theme),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
