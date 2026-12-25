import 'package:flutter/widgets.dart';

import '../../lang/i18n.dart';
import '../../theme/theme.dart';
import '../../theme/tokens/tokens.dart';
import '../../utils/platform_features.dart';
import '../window.dart';
import '../window_chrome.dart' show WindowsSnapMaximizeRegion;
import 'controls.dart' show DesktopMetrics;

/// Windows / Linux 的窗口按钮（最小化、最大化 / 还原、关闭）。macOS 使用系统红绿灯，不画这些。
///
/// 外观遵循各自系统的约定：Windows 11 是贴在右上角、46 宽的方形按钮，关闭键悬停变红；顶栏比系统标题栏高，
/// 所以按钮像 WinUI 高标题栏那样占满顶栏高度，图标与顶栏里其他按钮位于同一条中线上。
/// Linux（GNOME / Adwaita）是 24px 的圆形按钮，彼此留有间距。窗口失去焦点时图标变淡，与系统窗口一致。
class DesktopWindowButtons extends StatelessWidget {
  const DesktopWindowButtons({super.key});

  @override
  Widget build(BuildContext context) {
    final window = DesktopWindow.instance;
    return ValueListenableBuilder<bool>(
      valueListenable: window.focused,
      builder: (context, focused, _) => ValueListenableBuilder<bool>(
        valueListenable: window.maximized,
        builder: (context, maximized, _) {
          final buttons = [
            (_Glyph.minimize, context.t('desktop_window_minimize'), window.minimize),
            (
              maximized ? _Glyph.restore : _Glyph.maximize,
              context.t(maximized ? 'desktop_window_restore' : 'desktop_window_maximize'),
              () => window.toggleMaximize(),
            ),
            (_Glyph.close, context.t('desktop_window_close'), window.close),
          ];
          if (isWindowsPlatform) {
            return Row(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              for (final (glyph, label, onTap) in buttons)
                if (glyph == _Glyph.minimize || glyph == _Glyph.close)
                  _WindowsCaptionButton(glyph: glyph, label: label, onTap: onTap, focused: focused)
                else
                  // 最大化按钮的区域报给原生端做 HTMAXBUTTON 命中测试，悬停时才会出现 Windows 11 的贴靠布局。
                  WindowsSnapMaximizeRegion(
                    child: _WindowsCaptionButton(glyph: glyph, label: label, onTap: onTap, focused: focused),
                  ),
            ]);
          }
          return Padding(
            padding: const EdgeInsetsDirectional.only(end: 10),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              for (final (i, (glyph, label, onTap)) in buttons.indexed) ...[
                if (i > 0) const SizedBox(width: 10),
                _AdwaitaButton(glyph: glyph, label: label, onTap: onTap, focused: focused),
              ],
            ]),
          );
        },
      ),
    );
  }
}

enum _Glyph { minimize, maximize, restore, close }

/// Windows 11 风格的标题栏按钮：46 宽、占满顶栏高度，关闭键悬停时为系统红色。
class _WindowsCaptionButton extends StatefulWidget {
  final _Glyph glyph;
  final String label;
  final VoidCallback onTap;
  final bool focused;
  const _WindowsCaptionButton({required this.glyph, required this.label, required this.onTap, required this.focused});
  @override
  State<_WindowsCaptionButton> createState() => _WindowsCaptionButtonState();
}

class _WindowsCaptionButtonState extends State<_WindowsCaptionButton> {
  bool _hover = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final tokens = context.theme.tokens;
    final close = widget.glyph == _Glyph.close;
    const closeRed = Color(0xFFC42B1C);
    final Color fill;
    final Color glyph;
    if (close && (_hover || _pressed)) {
      fill = _pressed ? closeRed.withValues(alpha: 0.9) : closeRed;
      glyph = const Color(0xFFFFFFFF);
    } else {
      fill = _pressed ? tokens.pressHighlight : _hover ? tokens.highlight : const Color(0x00000000);
      glyph = widget.focused || _hover ? tokens.label : tokens.labelTertiary;
    }
    return Semantics(
      button: true,
      label: widget.label,
      excludeSemantics: true,
      child: MouseRegion(
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: GestureDetector(
          onTapDown: (_) => setState(() => _pressed = true),
          onTapCancel: () => setState(() => _pressed = false),
          onTapUp: (_) => setState(() => _pressed = false),
          onTap: widget.onTap,
          child: Container(
            width: 46,
            height: DesktopMetrics.titleBar,
            color: fill,
            alignment: Alignment.center,
            child: CustomPaint(size: const Size(10, 10), painter: _GlyphPainter(widget.glyph, glyph, 1)),
          ),
        ),
      ),
    );
  }
}

/// GNOME / Adwaita 风格的 24px 圆形窗口按钮。
class _AdwaitaButton extends StatefulWidget {
  final _Glyph glyph;
  final String label;
  final VoidCallback onTap;
  final bool focused;
  const _AdwaitaButton({required this.glyph, required this.label, required this.onTap, required this.focused});
  @override
  State<_AdwaitaButton> createState() => _AdwaitaButtonState();
}

class _AdwaitaButtonState extends State<_AdwaitaButton> {
  bool _hover = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final tokens = context.theme.tokens;
    final label = tokens.label;
    final alpha = _pressed ? 0.28 : _hover ? 0.18 : 0.1;
    return Semantics(
      button: true,
      label: widget.label,
      excludeSemantics: true,
      child: MouseRegion(
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: GestureDetector(
          onTapDown: (_) => setState(() => _pressed = true),
          onTapCancel: () => setState(() => _pressed = false),
          onTapUp: (_) => setState(() => _pressed = false),
          onTap: widget.onTap,
          child: Container(
            width: 24,
            height: 24,
            decoration: BoxDecoration(color: label.withValues(alpha: alpha), shape: BoxShape.circle),
            alignment: Alignment.center,
            child: CustomPaint(
              size: const Size(8, 8),
              painter: _GlyphPainter(widget.glyph, widget.focused || _hover ? label : tokens.labelSecondary, 1.5),
            ),
          ),
        ),
      ),
    );
  }
}

/// 窗口按钮的细线图标：最小化横线、最大化方框、还原双方框、关闭叉。
class _GlyphPainter extends CustomPainter {
  final _Glyph glyph;
  final Color color;
  final double stroke;
  const _GlyphPainter(this.glyph, this.color, this.stroke);

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = color
      ..strokeWidth = stroke
      ..style = PaintingStyle.stroke
      ..isAntiAlias = true;
    final w = size.width, h = size.height;
    final half = stroke / 2;
    switch (glyph) {
      case _Glyph.minimize:
        canvas.drawLine(Offset(0, h / 2), Offset(w, h / 2), p);
      case _Glyph.maximize:
        canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(half, half, w - stroke, h - stroke), const Radius.circular(1)), p);
      case _Glyph.restore:
        final o = w * 0.2;
        canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(half, o + half, w - o - stroke, h - o - stroke), const Radius.circular(1)), p);
        final path = Path()
          ..moveTo(o + half, o)
          ..lineTo(o + half, half)
          ..lineTo(w - half, half)
          ..lineTo(w - half, h - o - half)
          ..lineTo(w - o, h - o - half);
        canvas.drawPath(path, p);
      case _Glyph.close:
        canvas.drawLine(Offset.zero, Offset(w, h), p);
        canvas.drawLine(Offset(w, 0), Offset(0, h), p);
    }
  }

  @override
  bool shouldRepaint(_GlyphPainter old) => old.glyph != glyph || old.color != color || old.stroke != stroke;
}
