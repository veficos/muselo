import 'package:flutter/gestures.dart' show kPrimaryButton, kSecondaryButton;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../theme/theme.dart';
import '../theme/tokens/tokens.dart';
import 'shell/controls.dart' show primaryModifierPressed;

/// 桌面歌曲列表里被选中的那一行（行数据对象本身，按对象身份比较）。全应用同一时间只选中一行。
final ValueNotifier<Object?> desktopSelectedSong = ValueNotifier(null);

/// 行的交互状态，交给 [DesktopSongRow.builder] 画悬停才出现的播放 / 更多按钮。
typedef DesktopRowBuilder = Widget Function(BuildContext context, bool hover, bool selected);

/// 桌面版歌曲行的指针与键盘交互，按 PC 音乐播放器的习惯：
/// - 悬停：整行浅色底；
/// - 单击：选中该行（强调色淡底），双击：播放；
/// - 选中后回车：播放；↑ / ↓ 在行之间移动选中（方向键焦点移动由 WidgetsApp 默认快捷键完成）；
/// - 右键：在指针处弹出与「⋯」相同的菜单；
/// - ⌘/Ctrl + 单击、Shift + 单击：进入多选并切换 / 连选（[onModifierTap]）；
/// - 多选模式下单击切换勾选，没有双击延迟。
class DesktopSongRow extends StatefulWidget {
  /// 行数据对象，用于判断是否选中。
  final Object item;
  final bool selectMode;
  final VoidCallback onActivate;
  final void Function(Rect anchor) onContextMenu;

  /// 带修饰键的单击：[range] 为 Shift（连选），否则为 ⌘/Ctrl（加选 / 取消）。
  final void Function(bool range)? onModifierTap;
  final Widget? child;
  final DesktopRowBuilder? builder;

  /// 行底色圆角；表格行用较小的圆角。
  final double radius;

  /// 隔行浅底（表格的奇数行）。
  final bool stripe;
  const DesktopSongRow({
    super.key,
    required this.item,
    required this.selectMode,
    required this.onActivate,
    required this.onContextMenu,
    this.onModifierTap,
    this.child,
    this.builder,
    this.radius = 8,
    this.stripe = false,
  }) : assert(child != null || builder != null);

  @override
  State<DesktopSongRow> createState() => _DesktopSongRowState();
}

class _DesktopSongRowState extends State<DesktopSongRow> {
  final _focusNode = FocusNode(debugLabel: 'DesktopSongRow');
  bool _hover = false;

  void _select() {
    desktopSelectedSong.value = widget.item;
    if (!_focusNode.hasFocus) _focusNode.requestFocus();
  }

  bool get _shift => HardwareKeyboard.instance.isShiftPressed;

  @override
  void dispose() {
    _focusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    return ValueListenableBuilder<Object?>(
      valueListenable: desktopSelectedSong,
      builder: (context, selected, _) {
        final isSelected = !widget.selectMode && identical(selected, widget.item);
        final background = isSelected
            ? theme.tokens.glassSelection
            : _hover
                ? theme.tokens.highlight
                : widget.stripe
                    ? theme.tokens.fill.withValues(alpha: theme.tokens.fill.a * 0.3)
                    : const Color(0x00000000);
        final content = widget.builder?.call(context, _hover, isSelected) ?? widget.child!;
        return Focus(
          focusNode: _focusNode,
          onFocusChange: (focused) {
            // 方向键把焦点移到这一行时，选中跟着焦点走。
            if (focused && !widget.selectMode && !identical(desktopSelectedSong.value, widget.item)) {
              desktopSelectedSong.value = widget.item;
            }
          },
          onKeyEvent: (node, event) {
            if (event is KeyDownEvent &&
                (event.logicalKey == LogicalKeyboardKey.enter || event.logicalKey == LogicalKeyboardKey.numpadEnter)) {
              widget.onActivate();
              return KeyEventResult.handled;
            }
            if (event is KeyDownEvent && event.logicalKey == LogicalKeyboardKey.contextMenu) {
              final box = context.findRenderObject() as RenderBox?;
              if (box != null) widget.onContextMenu(box.localToGlobal(Offset.zero) & box.size);
              return KeyEventResult.handled;
            }
            return KeyEventResult.ignored;
          },
          child: MouseRegion(
            onEnter: (_) => setState(() => _hover = true),
            onExit: (_) => setState(() => _hover = false),
            child: Listener(
              onPointerDown: (e) {
                if (widget.selectMode) return;
                if (e.buttons == kPrimaryButton && widget.onModifierTap != null && (primaryModifierPressed || _shift)) return;
                if (e.buttons == kPrimaryButton || e.buttons == kSecondaryButton) _select();
              },
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () {
                  if (widget.onModifierTap != null && (primaryModifierPressed || _shift)) {
                    widget.onModifierTap!(_shift);
                  } else if (widget.selectMode) {
                    widget.onActivate();
                  }
                },
                onDoubleTap: widget.selectMode ? null : widget.onActivate,
                onSecondaryTapUp: widget.selectMode
                    ? null
                    : (d) => widget.onContextMenu(Rect.fromLTWH(d.globalPosition.dx, d.globalPosition.dy, 1, 1)),
                child: AnimatedContainer(
                  duration: MuseloMotion.of(context, MuseloMotion.fast),
                  decoration: BoxDecoration(color: background, borderRadius: BorderRadius.circular(widget.radius)),
                  child: content,
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
