import 'package:flutter/gestures.dart' show kPrimaryButton, kSecondaryButton;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../theme/theme.dart';
import '../theme/tokens/tokens.dart';
import 'shell/controls.dart' show primaryModifierPressed;

/// 桌面歌曲列表的高亮选中（类似 Finder / 音乐 App 的表格选中）：可多选，按对象身份（identical）比较。
/// 全应用同一时间只有一组选中，在另一张表里单击会替换这里的选中。
///
/// 它与工具栏「选择」进入的勾选模式（[DesktopSongRow.selectMode]）是两回事：修饰键单击只改变高亮选中，
/// 不会切换到勾选模式（HIG › Selecting：⌘ 单击加选 / 取消、Shift 单击连选，都不改变界面模式）。
class DesktopSongSelection extends ChangeNotifier {
  final Set<Object> _items = Set.identity();

  /// Shift 连选的起点：最近一次普通单击或 ⌘/Ctrl 单击的行。
  Object? _anchor;

  /// 最近被单击或被 Shift + 方向键扩展到的行，键盘焦点应位于这一行。
  Object? _lead;

  /// Shift + ↑/↓ 正在把焦点移到相邻行：新行获得焦点时扩展选中，而不是只选中它。
  bool _extendOnFocus = false;

  bool contains(Object item) => _items.contains(item);
  int get length => _items.length;
  bool get isEmpty => _items.isEmpty;
  Object? get lead => _lead;

  /// 当前选中的行。给了 [order]（表格显示顺序）时按显示顺序返回，否则按加入选中的先后。
  List<Object> itemsInOrder([List<Object>? order]) {
    if (order == null) return _items.toList();
    return [
      for (final it in order)
        if (_items.contains(it)) it,
    ];
  }

  /// 普通单击或方向键：只选中这一行；状态没变时不通知。
  void selectOnly(Object item) {
    if (_items.length == 1 && _items.contains(item) && identical(_anchor, item) && identical(_lead, item)) return;
    _items
      ..clear()
      ..add(item);
    _anchor = item;
    _lead = item;
    notifyListeners();
  }

  /// ⌘/Ctrl 单击：加选或取消这一行，并以它作为新的连选起点。
  void toggle(Object item) {
    if (!_items.remove(item)) _items.add(item);
    _anchor = item;
    _lead = item;
    notifyListeners();
  }

  /// Shift 单击或 Shift + 方向键：选中从起点到 [item] 的连续区间（替换之前的区间，起点不变）。
  /// 没有显示顺序 [order]，或起点 / [item] 不在 [order] 中时，只把 [item] 加进选中。
  void extendTo(Object item, List<Object>? order) {
    final anchor = _anchor;
    final a = anchor == null || order == null ? -1 : _indexOf(order, anchor);
    final b = order == null ? -1 : _indexOf(order, item);
    if (a < 0 || b < 0) {
      _items.add(item);
      _anchor ??= item;
    } else {
      _items.clear();
      final (lo, hi) = a <= b ? (a, b) : (b, a);
      for (var i = lo; i <= hi; i++) {
        _items.add(order![i]);
      }
    }
    _lead = item;
    notifyListeners();
  }

  /// ⌘A / Ctrl+A：选中整张表；起点保持不变（没有时取第一行）。
  void selectAll(List<Object> order) {
    if (order.isEmpty) return;
    _items
      ..clear()
      ..addAll(order);
    _anchor ??= order.first;
    _lead ??= order.first;
    notifyListeners();
  }

  /// 清空选中及起点。
  void clear() {
    if (_items.isEmpty && _anchor == null && _lead == null) return;
    _items.clear();
    _anchor = null;
    _lead = null;
    notifyListeners();
  }

  static int _indexOf(List<Object> order, Object item) {
    for (var i = 0; i < order.length; i++) {
      if (identical(order[i], item)) return i;
    }
    return -1;
  }
}

/// 全应用共用的歌曲高亮选中。
final DesktopSongSelection desktopSongSelection = DesktopSongSelection();

/// 歌曲行内容的构建函数，拿到悬停与选中状态，用来画悬停才出现的播放 / 更多按钮。
typedef DesktopRowBuilder = Widget Function(BuildContext context, bool hover, bool selected);

/// 桌面版歌曲行的指针与键盘交互，按 PC 音乐播放器（Finder 列表、音乐 App 歌曲表）的习惯：
/// - 悬停：整行浅色底，指针保持箭头（手形只用于链接）；
/// - 单击：只选中该行（强调色淡底）；双击 / 回车：播放（[onActivate]）；
/// - ⌘ 单击（macOS）/ Ctrl 单击（Windows / Linux）：加选或取消；Shift 单击：从起点连选到这一行；
/// - ↑ / ↓ 在行间移动选中（焦点移动由 WidgetsApp 默认的方向键快捷键完成），Shift + ↑ / ↓ 扩展选中；
/// - ⌘A / Ctrl+A（行有焦点时）：全选；
/// - 右键或菜单键：所在行属于选中组时菜单作用于整组（[onSelectionContextMenu]），否则先只选中这一行；
/// - 工具栏「选择」进入的勾选模式（[selectMode]）下单击即切换勾选，没有双击延迟；修饰键单击交给 [onModifierTap]。
///
/// 连选、Shift + 方向键和全选需要表格的显示顺序 [rows]；未提供时 Shift 单击只把这一行加进选中，全选不可用。
class DesktopSongRow extends StatefulWidget {
  /// 行数据对象，按身份判断是否选中。
  final Object item;
  final bool selectMode;
  final VoidCallback onActivate;
  final void Function(Rect anchor) onContextMenu;

  /// 所在行属于多行选中时的右键菜单，收到按显示顺序排列的整组选中；为 null 时只对这一行弹菜单。
  final void Function(List<Object> selection, Rect anchor)? onSelectionContextMenu;

  /// 表格当前的显示顺序（排序后），用于 Shift 连选、Shift + 方向键与全选。
  final List<Object>? rows;

  /// 勾选模式下带修饰键的单击：[range] 为 true 表示 Shift（连选），否则为 ⌘/Ctrl（加选 / 取消）。
  /// 不在勾选模式时，修饰键单击只改变高亮选中，不调用它（不切换模式）。
  final void Function(bool range)? onModifierTap;
  final Widget? child;
  final DesktopRowBuilder? builder;

  /// 行底色的圆角；表格行用较小的值。
  final double radius;

  /// 是否画隔行浅底（表格的奇数行）。
  final bool stripe;
  const DesktopSongRow({
    super.key,
    required this.item,
    required this.selectMode,
    required this.onActivate,
    required this.onContextMenu,
    this.onSelectionContextMenu,
    this.rows,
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

  DesktopSongSelection get _selection => desktopSongSelection;

  bool get _shift => HardwareKeyboard.instance.isShiftPressed;

  void _focus() {
    if (!_focusNode.hasFocus) _focusNode.requestFocus();
  }

  /// 主键按下：按修饰键决定只选中、加选 / 取消或连选。在按下时就改变选中，与系统表格一致。
  void _onPrimaryDown() {
    final item = widget.item;
    if (_shift) {
      _selection.extendTo(item, widget.rows);
    } else if (primaryModifierPressed) {
      _selection.toggle(item);
    } else if (!_selection.contains(item) || _selection.length > 1 || !identical(_selection.lead, item)) {
      _selection.selectOnly(item);
    }
    _focus();
  }

  /// 右键按下：所在行已在选中中就保留整组（菜单作用于整组），否则只选中这一行。
  void _onSecondaryDown() {
    if (!_selection.contains(widget.item)) _selection.selectOnly(widget.item);
    _focus();
  }

  void _openContextMenu(Rect anchor) {
    final multi = widget.onSelectionContextMenu;
    if (multi != null && _selection.length > 1 && _selection.contains(widget.item)) {
      multi(_selection.itemsInOrder(widget.rows), anchor);
    } else {
      widget.onContextMenu(anchor);
    }
  }

  /// Shift + ↑/↓：把焦点移到相邻行，由新行在获得焦点时扩展选中（见 [_onFocusChange]）。
  KeyEventResult _extendByKeyboard(TraversalDirection direction) {
    _selection._extendOnFocus = true;
    final moved = FocusScope.of(context).focusInDirection(direction);
    if (!moved) _selection._extendOnFocus = false;
    return KeyEventResult.handled;
  }

  void _onFocusChange(bool focused) {
    if (!focused || widget.selectMode) return;
    final item = widget.item;
    if (_selection._extendOnFocus) {
      _selection._extendOnFocus = false;
      _selection.extendTo(item, widget.rows);
      return;
    }
    // 单击时已处理过选中（这一行就是最近点的行），焦点只是跟过来；只有方向键移来的焦点才让选中跟着走。
    if (identical(_selection.lead, item)) return;
    _selection.selectOnly(item);
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    if (event is KeyDownEvent && (key == LogicalKeyboardKey.enter || key == LogicalKeyboardKey.numpadEnter)) {
      widget.onActivate();
      return KeyEventResult.handled;
    }
    if (event is KeyDownEvent && key == LogicalKeyboardKey.contextMenu) {
      final box = context.findRenderObject() as RenderBox?;
      if (box != null) _openContextMenu(box.localToGlobal(Offset.zero) & box.size);
      return KeyEventResult.handled;
    }
    if (widget.selectMode) return KeyEventResult.ignored;
    if (_shift && key == LogicalKeyboardKey.arrowUp) return _extendByKeyboard(TraversalDirection.up);
    if (_shift && key == LogicalKeyboardKey.arrowDown) return _extendByKeyboard(TraversalDirection.down);
    final rows = widget.rows;
    if (event is KeyDownEvent && key == LogicalKeyboardKey.keyA && primaryModifierPressed && rows != null) {
      _selection.selectAll(rows);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  void dispose() {
    _focusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    return ListenableBuilder(
      listenable: _selection,
      builder: (context, _) {
        final isSelected = !widget.selectMode && _selection.contains(widget.item);
        final background = isSelected
            ? theme.tokens.glassSelection
            : _hover
            ? theme.tokens.highlight
            : widget.stripe
            ? theme.tokens.fill.withValues(alpha: theme.tokens.fill.a * 0.3)
            : const Color(0x00000000);
        final content = widget.builder?.call(context, _hover, isSelected) ?? widget.child!;
        // macOS 菜单栏「编辑 › 全选」会截获 ⌘A，以 SelectAllTextIntent 发给焦点所在处；焦点在表格行上时由这里接住，
        // 效果与直接按 ⌘A 相同（Windows / Linux 没有菜单栏，仍走 _onKey）。
        return Actions(
          actions: <Type, Action<Intent>>{
            SelectAllTextIntent: CallbackAction<SelectAllTextIntent>(
              onInvoke: (_) {
                final rows = widget.rows;
                if (!widget.selectMode && rows != null) _selection.selectAll(rows);
                return null;
              },
            ),
          },
          child: Focus(
            focusNode: _focusNode,
            onFocusChange: _onFocusChange,
            onKeyEvent: _onKey,
            child: MouseRegion(
              onEnter: (_) => setState(() => _hover = true),
              onExit: (_) => setState(() => _hover = false),
              child: Listener(
                onPointerDown: (e) {
                  if (widget.selectMode) return;
                  if (e.buttons == kPrimaryButton) {
                    _onPrimaryDown();
                  } else if (e.buttons == kSecondaryButton) {
                    _onSecondaryDown();
                  }
                },
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: widget.selectMode
                      ? () {
                          if (widget.onModifierTap != null && (primaryModifierPressed || _shift)) {
                            widget.onModifierTap!(_shift);
                          } else {
                            widget.onActivate();
                          }
                        }
                      : null,
                  // 修饰键单击是在改选中，连点两下不应触发播放。
                  onDoubleTap: widget.selectMode
                      ? null
                      : () {
                          if (!primaryModifierPressed && !_shift) widget.onActivate();
                        },
                  onSecondaryTapUp: widget.selectMode ? null : (d) => _openContextMenu(Rect.fromLTWH(d.globalPosition.dx, d.globalPosition.dy, 1, 1)),
                  child: AnimatedContainer(
                    duration: MuseloMotion.of(context, MuseloMotion.fast),
                    decoration: BoxDecoration(color: background, borderRadius: BorderRadius.circular(widget.radius)),
                    child: content,
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
