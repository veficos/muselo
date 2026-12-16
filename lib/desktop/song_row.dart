import 'package:flutter/gestures.dart' show kPrimaryButton, kSecondaryButton;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../theme/theme.dart';
import '../theme/tokens/tokens.dart';

/// 桌面歌曲列表里被选中的那一行（行数据对象本身，按对象身份比较）。全应用同一时间只选中一行。
final ValueNotifier<Object?> desktopSelectedSong = ValueNotifier(null);

/// 桌面版歌曲行的指针与键盘交互，按 PC 音乐播放器的习惯：
/// - 悬停：整行浅色底；
/// - 单击：选中该行（强调色淡底），双击：播放（等同手机上的点按）；
/// - 选中后回车：播放；
/// - 右键：在指针处弹出与「⋯」相同的菜单；
/// - 多选模式下单击切换勾选，与手机一致，没有双击延迟。
class DesktopSongRow extends StatefulWidget {
  /// 行数据对象，用于判断是否选中。
  final Object item;
  final bool selectMode;
  final VoidCallback onActivate;
  final void Function(Rect anchor) onContextMenu;
  final Widget child;
  const DesktopSongRow({
    super.key,
    required this.item,
    required this.selectMode,
    required this.onActivate,
    required this.onContextMenu,
    required this.child,
  });

  @override
  State<DesktopSongRow> createState() => _DesktopSongRowState();
}

class _DesktopSongRowState extends State<DesktopSongRow> {
  final _focusNode = FocusNode(debugLabel: 'DesktopSongRow');
  bool _hover = false;

  void _select() {
    desktopSelectedSong.value = widget.item;
    _focusNode.requestFocus();
  }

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
      builder: (context, selected, child) {
        final isSelected = !widget.selectMode && identical(selected, widget.item);
        final background = isSelected
            ? theme.tokens.glassSelection
            : _hover
                ? theme.tokens.highlight
                : const Color(0x00000000);
        return Focus(
          focusNode: _focusNode,
          onKeyEvent: (node, event) {
            if (event is KeyDownEvent &&
                (event.logicalKey == LogicalKeyboardKey.enter || event.logicalKey == LogicalKeyboardKey.numpadEnter)) {
              widget.onActivate();
              return KeyEventResult.handled;
            }
            return KeyEventResult.ignored;
          },
          child: MouseRegion(
            onEnter: (_) => setState(() => _hover = true),
            onExit: (_) => setState(() => _hover = false),
            child: Listener(
              onPointerDown: widget.selectMode
                  ? null
                  : (e) {
                      if (e.buttons == kPrimaryButton || e.buttons == kSecondaryButton) _select();
                    },
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: widget.selectMode ? widget.onActivate : null,
                onDoubleTap: widget.selectMode ? null : widget.onActivate,
                onSecondaryTapUp: widget.selectMode
                    ? null
                    : (d) => widget.onContextMenu(Rect.fromLTWH(d.globalPosition.dx, d.globalPosition.dy, 1, 1)),
                child: AnimatedContainer(
                  duration: MuseloMotion.of(context, MuseloMotion.fast),
                  decoration: BoxDecoration(color: background, borderRadius: BorderRadius.circular(8)),
                  child: child,
                ),
              ),
            ),
          ),
        );
      },
      child: widget.child,
    );
  }
}
