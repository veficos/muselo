import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/services.dart' show HardwareKeyboard, KeyDownEvent, KeyRepeatEvent, LogicalKeyboardKey;
import 'package:flutter/widgets.dart';

import '../../utils/platform_features.dart' show isDesktopPlatform;

import '../../theme/theme.dart';
import '../../theme/tokens/tokens.dart';
import '../../utils/native_text.dart';
import '../../utils/pixel_ratio.dart';
import '../common/modal_host.dart';
import '../common/text.dart';
import '../glass/glass.dart';
import 'ios_theme.dart';

/// 下拉菜单里的一项。[checked] 为 true 时前面显示对勾（单选：当前平台、当前排序）。
class IosMenuItem<T> {
  final T id;
  final String label;

  /// 行尾的符号（iOS 菜单把图标放在文字右侧）。
  final IconData? icon;
  final bool checked;
  final bool destructive;
  final bool disabled;
  const IosMenuItem(
    this.id,
    this.label, {
    this.icon,
    this.checked = false,
    this.destructive = false,
    this.disabled = false,
  });
}

/// 一组菜单项；组与组之间用较粗的分隔带隔开，[title] 是组顶部的小标题。
class IosMenuSection<T> {
  final String title;
  final List<IosMenuItem<T>> items;
  const IosMenuSection(this.items, {this.title = ''});
}

/// 取 [context] 对应控件在屏幕上的矩形，作为 [showIosPullDownMenu] 的锚点。
Rect? iosMenuAnchorOf(BuildContext context) {
  final box = context.findRenderObject();
  if (box is! RenderBox || !box.attached || !box.hasSize) return null;
  return box.localToGlobal(Offset.zero) & box.size;
}

/// iOS 下拉菜单（pull-down button / pop-up button 的菜单）：从锚点控件下方展开的玻璃菜单，
/// 不遮暗背景，轻点菜单外关闭。锚点在屏幕右半边时菜单与锚点尾边对齐，否则与首边对齐；
/// 下方放不下时向上展开。返回所选项的 id，取消时返回 null。
Future<T?> showIosPullDownMenu<T>({
  required BuildContext context,
  required List<IosMenuSection<T>> sections,
  Rect? anchor,
}) =>
    _showMenuLayer<T>(context: context, sections: sections, anchor: anchor);

/// iOS 上下文菜单（长按一项内容）：背景遮暗模糊，[preview] 浮在原位置上方（略微放大），
/// 菜单贴着预览展开；下方空间不够时预览上移。轻点预览或菜单外关闭。返回所选项的 id。
Future<T?> showIosContextMenu<T>({
  required BuildContext context,
  required List<IosMenuSection<T>> sections,
  required Widget preview,
  Rect? anchor,
}) {
  IosHaptics.medium();
  return _showMenuLayer<T>(context: context, sections: sections, anchor: anchor, preview: preview);
}

/// 桌面菜单栏「歌曲」菜单借用各列表自己的右键菜单，行为才和右键一模一样（各页面的菜单项、
/// 处理函数都不同）：[open] 照常让页面弹出它的菜单，这次弹出不显示，直接选中文字等于 [label] 的可用项。
/// 页面的菜单里没有这一项、或 [open] 一秒内没有弹出菜单时什么也不做；返回是否选中了。
Future<bool> pickIosMenuItemByLabel(String label, VoidCallback open) {
  _finishPick(false);
  final done = Completer<bool>();
  _pick = (label: label, done: done, timer: Timer(const Duration(seconds: 1), () => _finishPick(false)));
  open();
  return done.future;
}

({String label, Completer<bool> done, Timer timer})? _pick;

void _finishPick(bool hit) {
  final p = _pick;
  if (p == null) return;
  _pick = null;
  p.timer.cancel();
  if (!p.done.isCompleted) p.done.complete(hit);
}

Future<T?> _showMenuLayer<T>({
  required BuildContext context,
  required List<IosMenuSection<T>> sections,
  Rect? anchor,
  Widget? preview,
}) {
  final pick = _pick;
  if (pick != null) {
    IosMenuItem<T>? hit;
    for (final item in sections.expand((s) => s.items)) {
      if (!item.disabled && item.label == pick.label) {
        hit = item;
        break;
      }
    }
    _finishPick(hit != null);
    return Future<T?>.value(hit?.id);
  }
  final overlay = Overlay.maybeOf(context, rootOverlay: true);
  final rect = anchor ?? iosMenuAnchorOf(context);
  final visible = [for (final s in sections) if (s.items.isNotEmpty) s];
  if (overlay == null || rect == null || visible.isEmpty) return Future<T?>.value(null);
  // 锚点是屏幕坐标，换算到根 Overlay 坐标（两者通常重合）。
  final overlayBox = overlay.context.findRenderObject() as RenderBox?;
  final local = overlayBox == null
      ? rect
      : overlayBox.globalToLocal(rect.topLeft) & rect.size;
  final completer = Completer<T?>();
  late OverlayEntry entry;
  entry = OverlayEntry(
    builder: (context) => _PullDownLayer<T>(
      anchor: local,
      sections: visible,
      preview: preview,
      onClosed: (result) {
        entry.remove();
        entry.dispose();
        if (!completer.isCompleted) completer.complete(result);
      },
    ),
  );
  overlay.insert(entry);
  return completer.future;
}

class _PullDownLayer<T> extends StatefulWidget {
  final Rect anchor;
  final List<IosMenuSection<T>> sections;
  final Widget? preview;
  final void Function(T? result) onClosed;
  const _PullDownLayer({required this.anchor, required this.sections, required this.onClosed, this.preview});

  @override
  State<_PullDownLayer<T>> createState() => _PullDownLayerState<T>();
}

class _PullDownLayerState<T> extends State<_PullDownLayer<T>>
    with SingleTickerProviderStateMixin
    implements MuseloModalWindow {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: MuseloMotion.standard,
    reverseDuration: MuseloMotion.fast,
  )..forward();
  MuseloModalHostState? _host;
  bool _closing = false;

  @override
  bool get windowVisible => mounted && !_closing;

  @override
  void requestWindowClose() => _dismiss(null);

  @override
  void resumeWindow() {}

  void _dismiss(T? result) {
    if (_closing) return;
    _closing = true;
    _host?.unregister(this);
    _controller.reverse().whenComplete(() => widget.onClosed(result));
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final host = MuseloModalHost.maybeOf(context);
    if (host == _host) return;
    _host?.unregister(this);
    _host = host;
    if (!_closing) _host?.register(this);
  }

  @override
  void dispose() {
    _host?.unregister(this);
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.preview == null ? _buildPullDown(context) : _buildContext(context);

  /// 上下文菜单：预览在原位置（必要时上下平移让菜单放得下），菜单在预览下方或上方。
  Widget _buildContext(BuildContext context) {
    final theme = context.theme;
    final size = MediaQuery.sizeOf(context);
    final padding = MediaQuery.paddingOf(context);
    final margin = IosMetrics.groupInset;
    final gap = scaleSizeH(8);
    final a = widget.anchor;
    final previewWidth = math.min(a.width, size.width - margin * 2);
    final previewLeft = (a.left).clamp(margin, math.max(margin, size.width - margin - previewWidth)).toDouble();
    final menuWidth = math.min(scaleSizeW(250), size.width - margin * 2);
    final top = padding.top + margin;
    final bottom = size.height - padding.bottom - margin;
    // 菜单至少要有这么高的空间，否则把预览往反方向挪
    final want = math.min(scaleSizeH(320), (bottom - top - a.height - gap) * 0.75);
    final below = bottom - a.bottom >= a.top - top;
    double previewTop = a.top;
    if (below && bottom - (previewTop + a.height + gap) < want) previewTop = bottom - gap - want - a.height;
    if (!below && previewTop - gap - top < want) previewTop = top + want + gap;
    previewTop = previewTop.clamp(top, math.max(top, bottom - a.height)).toDouble();
    final menuMax = below ? bottom - (previewTop + a.height + gap) : previewTop - gap - top;
    final alignEnd = a.center.dx > size.width / 2 && a.width < size.width * 0.6;
    final double menuLeft = (alignEnd ? previewLeft + previewWidth - menuWidth : previewLeft)
        .clamp(margin, math.max(margin, size.width - margin - menuWidth))
        .toDouble();
    final reduce = MuseloMotion.reduceMotion(context);
    final curved = CurvedAnimation(parent: _controller, curve: IosMotion.sheetCurve, reverseCurve: IosMotion.exit);
    final fade = CurvedAnimation(parent: _controller, curve: Curves.easeOut, reverseCurve: Curves.easeIn);
    final shift = previewTop - a.top;

    Widget menu = ConstrainedBox(
      constraints: BoxConstraints(maxHeight: math.max(scaleSizeH(88), menuMax)),
      child: _PullDownMenu<T>(sections: widget.sections, onSelect: _dismiss, onCancel: () => _dismiss(null)),
    );
    menu = FadeTransition(
      opacity: fade,
      child: reduce
          ? menu
          : ScaleTransition(
              scale: Tween<double>(begin: 0.6, end: 1).animate(curved),
              alignment: Alignment(alignEnd ? 1 : -1, below ? -1 : 1),
              child: menu,
            ),
    );
    final radius = BorderRadius.circular(scaleSizeW(14));
    final previewCard = Semantics(
      container: true,
      child: DecoratedBox(
        decoration: ShapeDecoration(
          color: theme.tokens.background,
          shape: RoundedSuperellipseBorder(borderRadius: radius),
          shadows: [BoxShadow(color: theme.tokens.shadow, blurRadius: 24, offset: const Offset(0, 8))],
        ),
        child: ClipRSuperellipse(borderRadius: radius, child: IgnorePointer(child: widget.preview)),
      ),
    );

    return Stack(children: [
      Positioned.fill(
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => _dismiss(null),
          child: FadeTransition(
            opacity: fade,
            child: ColoredBox(color: theme.tokens.scrim, child: const SizedBox.expand()),
          ),
        ),
      ),
      AnimatedBuilder(
        animation: curved,
        builder: (context, child) => Positioned(
          left: previewLeft,
          width: previewWidth,
          top: a.top + shift * (reduce ? 1 : curved.value),
          height: a.height,
          child: child!,
        ),
        child: GestureDetector(
          onTap: () => _dismiss(null),
          child: reduce
              ? previewCard
              : ScaleTransition(scale: Tween<double>(begin: 1, end: 1.03).animate(curved), child: previewCard),
        ),
      ),
      Positioned(
        left: menuLeft,
        width: menuWidth,
        top: below ? previewTop + a.height + gap : null,
        bottom: below ? null : size.height - (previewTop - gap),
        child: menu,
      ),
    ]);
  }

  Widget _buildPullDown(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final padding = MediaQuery.paddingOf(context);
    final margin = IosMetrics.groupInset;
    final gap = scaleSizeH(6);
    // 桌面版：紧凑的系统菜单尺寸（13pt 文字、28pt 行高），更窄。
    final width = math.min(isDesktopPlatform ? 230.0 : scaleSizeW(250), size.width - margin * 2);
    final a = widget.anchor;
    final alignEnd = a.center.dx > size.width / 2;
    final spaceBelow = size.height - padding.bottom - margin - (a.bottom + gap);
    final spaceAbove = a.top - gap - padding.top - margin;
    // 估算菜单完整高度：放得下就向下展开，放不下而上方放得下就向上展开，都放不下取空间大的一侧（菜单内滚动）
    final estimate = _estimateMenuHeight(widget.sections);
    final below = spaceBelow >= estimate || (spaceAbove < estimate && spaceBelow >= spaceAbove);
    final maxHeight = math.max(scaleSizeH(88), below ? spaceBelow : spaceAbove);
    final double left = (alignEnd ? a.right - width : a.left).clamp(margin, math.max(margin, size.width - margin - width)).toDouble();
    final origin = Alignment(alignEnd ? 1 : -1, below ? -1 : 1);
    final reduce = MuseloMotion.reduceMotion(context);
    final curved = CurvedAnimation(parent: _controller, curve: IosMotion.sheetCurve, reverseCurve: IosMotion.exit);

    Widget menu = ConstrainedBox(
      constraints: BoxConstraints(maxHeight: maxHeight),
      child: _PullDownMenu<T>(sections: widget.sections, onSelect: _dismiss, onCancel: () => _dismiss(null)),
    );
    menu = FadeTransition(
      opacity: CurvedAnimation(parent: _controller, curve: Curves.easeOut, reverseCurve: Curves.easeIn),
      child: reduce
          ? menu
          : ScaleTransition(scale: Tween<double>(begin: 0.6, end: 1).animate(curved), alignment: origin, child: menu),
    );

    return Stack(children: [
      Positioned.fill(
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => _dismiss(null),
          child: const SizedBox.expand(),
        ),
      ),
      Positioned(
        left: left,
        width: width,
        top: below ? a.bottom + gap : null,
        bottom: below ? null : size.height - (a.top - gap),
        child: menu,
      ),
    ]);
  }
}

/// 菜单的大致高度：每行 44pt、组间 8pt、组标题约 32pt。
double _estimateMenuHeight<T>(List<IosMenuSection<T>> sections) {
  if (isDesktopPlatform) {
    var d = 10.0;
    for (var i = 0; i < sections.length; i++) {
      if (i > 0) d += 11;
      if (sections[i].title.isNotEmpty) d += 24;
      d += sections[i].items.length * _kDesktopRow;
    }
    return d;
  }
  var h = 0.0;
  for (var i = 0; i < sections.length; i++) {
    if (i > 0) h += scaleSizeH(8);
    if (sections[i].title.isNotEmpty) h += scaleSizeH(32);
    // 每行至少 44pt；放大的字号或宽屏缩放下，行高是上下内边距加一行正文，按两者较大者估算
    final row = math.max(IosMetrics.touchTarget, scaleSizeH(22) + setSpText(IosType.ptBody) * 1.25);
    h += sections[i].items.length * row;
  }
  return h;
}

/// 桌面菜单行高（macOS 菜单约 22pt，留出一点给指针）。
const double _kDesktopRow = 28;

class _PullDownMenu<T> extends StatelessWidget {
  final List<IosMenuSection<T>> sections;
  final void Function(T id) onSelect;
  final VoidCallback onCancel;
  const _PullDownMenu({required this.sections, required this.onSelect, required this.onCancel});

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final hair = IosMetrics.hairline(context);
    // 只要有一项可以打勾，所有行都留出对勾列，文字才能对齐。
    final checkColumn = sections.any((s) => s.items.any((i) => i.checked));
    if (isDesktopPlatform) return _DesktopMenu<T>(sections: sections, checkColumn: checkColumn, onSelect: onSelect, onCancel: onCancel);
    final children = <Widget>[];
    for (var si = 0; si < sections.length; si++) {
      final s = sections[si];
      if (si > 0) {
        children.add(SizedBox(height: scaleSizeH(8), child: ColoredBox(color: theme.tokens.fill)));
      }
      if (s.title.isNotEmpty) {
        children.add(Padding(
          padding: EdgeInsetsDirectional.fromSTEB(scaleSizeW(16), scaleSizeH(8), scaleSizeW(16), scaleSizeH(6)),
          child: Semantics(
            header: true,
            child: MuseloText(
              nativeText(s.title),
              size: IosType.ptFootnote,
              color: IosColors.secondaryLabel(theme),
              numberOfLines: 1,
            ),
          ),
        ));
        children.add(SizedBox(height: hair, child: ColoredBox(color: IosColors.separator(theme))));
      }
      for (var i = 0; i < s.items.length; i++) {
        if (i > 0) children.add(SizedBox(height: hair, child: ColoredBox(color: IosColors.separator(theme))));
        children.add(_MenuRow<T>(item: s.items[i], checkColumn: checkColumn, onSelect: onSelect));
      }
    }
    return GlassSurface(
      radius: scaleSizeW(14),
      tintAmount: GlassPanel.tintAmount,
      ownLayer: true,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: children,
        ),
      ),
    );
  }
}

/// 桌面菜单：和系统右键菜单一样紧凑——行间没有分隔线，组之间一条细线，悬停整行强调色高亮。
/// 键盘（menus.md、keyboards.md › 全键盘操作）：打开时没有高亮行，↑ / ↓ 移动高亮（跳过禁用项、首尾循环），
/// 回车 / 空格选中高亮项，Esc 关闭，直接打字跳到第一个以这些字开头的项（一秒内连续打字累加）。
/// 指针悬停与键盘共用同一个高亮，和 macOS 菜单一致。
class _DesktopMenu<T> extends StatefulWidget {
  final List<IosMenuSection<T>> sections;
  final bool checkColumn;
  final void Function(T id) onSelect;
  final VoidCallback onCancel;
  const _DesktopMenu({required this.sections, required this.checkColumn, required this.onSelect, required this.onCancel});

  @override
  State<_DesktopMenu<T>> createState() => _DesktopMenuState<T>();
}

class _DesktopMenuState<T> extends State<_DesktopMenu<T>> {
  final _focus = FocusNode(debugLabel: 'IosPullDownMenu');

  /// 打开菜单前的焦点：关闭后还给它（键盘打开菜单的按钮、文本框）。
  FocusNode? _previousFocus;
  late List<IosMenuItem<T>> _items = _flatten();
  final _rowKeys = <int, GlobalKey>{};
  int? _highlight;
  String _typed = '';
  Timer? _typedTimer;

  List<IosMenuItem<T>> _flatten() => [for (final s in widget.sections) ...s.items];

  @override
  void initState() {
    super.initState();
    _previousFocus = FocusManager.instance.primaryFocus;
    // 菜单在根 Overlay 里，autofocus 抢不过已有焦点，下一帧主动要焦点。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focus.requestFocus();
    });
  }

  @override
  void didUpdateWidget(covariant _DesktopMenu<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.sections, widget.sections)) {
      _items = _flatten();
      if (_highlight != null && _highlight! >= _items.length) _highlight = null;
    }
  }

  @override
  void dispose() {
    _typedTimer?.cancel();
    final previous = _previousFocus;
    if (_focus.hasFocus && previous != null && previous.context != null && previous.canRequestFocus) {
      previous.requestFocus();
    }
    _focus.dispose();
    super.dispose();
  }

  bool _enabled(int i) => !_items[i].disabled;

  void _setHighlight(int? i, {bool reveal = false}) {
    if (i == _highlight) return;
    final old = _highlight;
    setState(() => _highlight = i);
    // 菜单太长在滚动时，把键盘移到的行滚进可见区（往下移贴底、往上移贴顶）。
    final ctx = reveal && i != null ? _rowKeys[i]?.currentContext : null;
    if (ctx != null) {
      Scrollable.ensureVisible(
        ctx,
        alignmentPolicy: old == null || i! > old ? ScrollPositionAlignmentPolicy.keepVisibleAtEnd : ScrollPositionAlignmentPolicy.keepVisibleAtStart,
      );
    }
  }

  /// 从当前高亮往 [step] 方向找下一个可用项；没有高亮时从头（↓）或尾（↑）开始。
  void _move(int step) {
    final n = _items.length;
    if (n == 0) return;
    var i = _highlight ?? (step > 0 ? -1 : n);
    for (var k = 0; k < n; k++) {
      i = (i + step) % n;
      if (i < 0) i += n;
      if (_enabled(i)) return _setHighlight(i, reveal: true);
    }
  }

  void _typeSelect(String char) {
    _typedTimer?.cancel();
    _typedTimer = Timer(const Duration(seconds: 1), () => _typed = '');
    _typed += char.toLowerCase();
    int? find(String prefix) {
      for (var i = 0; i < _items.length; i++) {
        if (_enabled(i) && nativeText(_items[i].label).toLowerCase().startsWith(prefix)) return i;
      }
      return null;
    }

    // 连打的字找不到时退回只按这一个字找（macOS 菜单的打字选择也是这样）。
    final hit = find(_typed) ?? find(char.toLowerCase());
    if (hit != null) _setHighlight(hit, reveal: true);
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.arrowDown) {
      _move(1);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowUp) {
      _move(-1);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.home || key == LogicalKeyboardKey.pageUp) {
      _setHighlight(null);
      _move(1);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.end || key == LogicalKeyboardKey.pageDown) {
      _setHighlight(null);
      _move(-1);
      return KeyEventResult.handled;
    }
    if (event is KeyRepeatEvent) return KeyEventResult.handled;
    if (key == LogicalKeyboardKey.enter || key == LogicalKeyboardKey.numpadEnter || key == LogicalKeyboardKey.space) {
      final i = _highlight;
      if (i != null && _enabled(i)) _select(_items[i]);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.escape) {
      // 通常已被 MuseloModalHost 的全局 Esc 处理；没有宿主时自己关。
      widget.onCancel();
      return KeyEventResult.handled;
    }
    final keyboard = HardwareKeyboard.instance;
    final char = event.character;
    if (char != null && char.trim().isNotEmpty && char.runes.length == 1 && !keyboard.isControlPressed && !keyboard.isMetaPressed && !keyboard.isAltPressed) {
      _typeSelect(char);
      return KeyEventResult.handled;
    }
    // 菜单开着时其余按键不往下传（不触发窗口快捷键）。
    return KeyEventResult.handled;
  }

  void _select(IosMenuItem<T> item) {
    IosHaptics.selection();
    widget.onSelect(item.id);
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final children = <Widget>[];
    var index = 0;
    for (var si = 0; si < widget.sections.length; si++) {
      final s = widget.sections[si];
      if (si > 0) {
        children.add(Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          child: SizedBox(height: 1, child: ColoredBox(color: IosColors.separator(theme))),
        ));
      }
      if (s.title.isNotEmpty) {
        children.add(Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(12, 4, 12, 4),
          child: Semantics(
            header: true,
            child: MuseloText(
              nativeText(s.title),
              size: 11,
              fontWeight: FontWeight.w600,
              color: IosColors.secondaryLabel(theme),
              numberOfLines: 1,
              style: TextStyle(fontSize: setDesktopSpText(11)),
            ),
          ),
        ));
      }
      for (final item in s.items) {
        final i = index++;
        children.add(_DesktopMenuRow<T>(
          key: _rowKeys.putIfAbsent(i, GlobalKey.new),
          item: item,
          checkColumn: widget.checkColumn,
          highlighted: _highlight == i && !item.disabled,
          onHover: (hover) {
            if (hover && !item.disabled) {
              _setHighlight(i);
            } else if (!hover && _highlight == i) {
              _setHighlight(null);
            }
          },
          onSelect: () => _select(item),
        ));
      }
    }
    return Focus(
      focusNode: _focus,
      onKeyEvent: _onKey,
      child: GlassSurface(
        radius: 10,
        tintAmount: GlassPanel.tintAmount,
        ownLayer: true,
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(5),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
        ),
      ),
    );
  }
}

/// 桌面菜单行：高亮（悬停或键盘移到这一行）时强调色铺满整行、文字反白（macOS 菜单的高亮方式）。
/// 指针是箭头：菜单项不是链接（HIG › Pointers）。文字 13pt（macOS 菜单正文），不再过手机→桌面字号曲线。
class _DesktopMenuRow<T> extends StatelessWidget {
  final IosMenuItem<T> item;
  final bool checkColumn;
  final bool highlighted;
  final ValueChanged<bool> onHover;
  final VoidCallback onSelect;
  const _DesktopMenuRow({
    super.key,
    required this.item,
    required this.checkColumn,
    required this.highlighted,
    required this.onHover,
    required this.onSelect,
  });

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final enabled = !item.disabled;
    final color = highlighted
        ? theme.tokens.onAccent
        : item.destructive
            ? IosColors.destructive(theme)
            : IosColors.label(theme);
    return Semantics(
      button: true,
      enabled: enabled,
      selected: item.checked,
      label: nativeText(item.label),
      onTap: enabled ? onSelect : null,
      excludeSemantics: true,
      child: MouseRegion(
        onEnter: (_) => onHover(true),
        onExit: (_) => onHover(false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: enabled ? onSelect : null,
          child: Opacity(
            opacity: enabled ? 1 : 0.4,
            child: Container(
              height: _kDesktopRow,
              padding: EdgeInsetsDirectional.only(start: checkColumn ? 4 : 10, end: 10),
              decoration: BoxDecoration(
                color: highlighted ? theme.tokens.accentSolid : MuseloColors.transparent,
                borderRadius: BorderRadius.circular(6),
              ),
              child: Row(children: [
                if (checkColumn)
                  SizedBox(width: 20, child: item.checked ? Icon(CupertinoIcons.checkmark_alt, size: 13, color: color) : null),
                Expanded(
                  child: MuseloText(
                    nativeText(item.label),
                    size: 13,
                    color: color,
                    numberOfLines: 1,
                    style: TextStyle(fontSize: setDesktopSpText(13)),
                  ),
                ),
                if (item.icon != null) ...[
                  const SizedBox(width: 10),
                  Icon(item.icon, size: 14, color: highlighted ? color : IosColors.secondaryLabel(theme)),
                ],
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

class _MenuRow<T> extends StatefulWidget {
  final IosMenuItem<T> item;
  final bool checkColumn;
  final void Function(T id) onSelect;
  const _MenuRow({required this.item, required this.checkColumn, required this.onSelect});

  @override
  State<_MenuRow<T>> createState() => _MenuRowState<T>();
}

class _MenuRowState<T> extends State<_MenuRow<T>> {
  bool _down = false;
  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final item = widget.item;
    final color = item.destructive ? IosColors.destructive(theme) : IosColors.label(theme);
    final enabled = !item.disabled;
    void select() {
      IosHaptics.selection();
      widget.onSelect(item.id);
    }

    // excludeSemantics 会丢掉 GestureDetector 的点按动作，这里把它直接挂在语义节点上（VoiceOver 激活）。
    return Semantics(
      button: true,
      enabled: enabled,
      selected: item.checked,
      label: nativeText(item.label),
      onTap: enabled ? select : null,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: enabled ? (_) => setState(() => _down = true) : null,
        onTapUp: enabled ? (_) => setState(() => _down = false) : null,
        onTapCancel: enabled ? () => setState(() => _down = false) : null,
        onTap: enabled ? select : null,
        child: ColoredBox(
          color: _down ? IosColors.rowHighlight(theme) : MuseloColors.transparent,
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: IosMetrics.touchTarget),
            child: Opacity(
              opacity: enabled ? 1 : 0.4,
              child: Padding(
                padding: EdgeInsetsDirectional.fromSTEB(
                  widget.checkColumn ? scaleSizeW(10) : scaleSizeW(16),
                  scaleSizeH(11),
                  scaleSizeW(16),
                  scaleSizeH(11),
                ),
                child: Row(children: [
                  if (widget.checkColumn)
                    SizedBox(
                      width: scaleSizeW(24),
                      child: item.checked
                          ? Icon(CupertinoIcons.checkmark_alt, size: scaleSizeW(17), color: color)
                          : null,
                    ),
                  Expanded(
                    child: MuseloText(
                      nativeText(item.label),
                      size: IosType.ptBody,
                      color: color,
                      numberOfLines: 2,
                    ),
                  ),
                  if (item.icon != null) ...[
                    SizedBox(width: scaleSizeW(10)),
                    Icon(item.icon, size: scaleSizeW(18), color: color),
                  ],
                ]),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
