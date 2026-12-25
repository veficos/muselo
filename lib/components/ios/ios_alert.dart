import 'dart:async';

import 'package:flutter/material.dart' show Material, MaterialType;
import 'package:flutter/widgets.dart';

import '../../lang/i18n.dart';
import '../../theme/theme.dart';
import '../../utils/native_text.dart';
import '../../utils/pixel_ratio.dart';
import '../../utils/platform_features.dart' show isDesktopPlatform;
import '../common/modal_host.dart';
import '../common/text.dart';
import '../glass/glass.dart';
import 'ios_theme.dart';
import '../../theme/tokens/tokens.dart';

/// Alert / Action Sheet 里的一个按钮。
class IosAlertAction {
  final String label;

  /// 破坏性操作：红色文字，点击时有警示触感。
  final bool destructive;

  /// 取消项：Alert 里加粗并排在固定位置，Action Sheet 里单独成一张卡片。
  final bool cancel;

  /// 首选项：加粗（对应 iOS 的 default 样式）。
  final bool preferred;

  final bool disabled;

  const IosAlertAction(
    this.label, {
    this.destructive = false,
    this.cancel = false,
    this.preferred = false,
    this.disabled = false,
  });
}

/// 显示 iOS 警告框，返回被点按钮在 [actions] 中的下标；被返回键 / 遮罩关闭时返回 null。
/// [actions] 为空时只显示一个「好」。[content] 是标题与说明下方的自定义内容（如输入框），
/// 会带上调用处的 Localizations（弹层在根 Overlay 上，否则取不到）。
///
/// [barrierDismissible]：iOS 的 Alert 点遮罩不会关闭，必须点按钮做出选择（HIG）。
/// 默认 null = 点遮罩不关闭，但 Android 返回键 / 桌面 Esc 仍按「取消」关闭（返回 null）；
/// true = 两者都能关闭；false = 都不能，只能点按钮（进度类、必须选择的提示）。
/// 任何情况下都至少有一个按钮，用户总有明确的出口。
Future<int?> showIosAlert({
  required BuildContext context,
  String title = '',
  String message = '',
  List<IosAlertAction> actions = const [],
  bool? barrierDismissible,
  Widget? content,
}) {
  final items = actions.isEmpty
      ? [IosAlertAction(i18n.t('ok'), cancel: true)]
      : actions;
  final hasLocalizations = Localizations.maybeLocaleOf(context) != null;
  final body = content == null
      ? null
      : Material(type: MaterialType.transparency, child: content);
  final wrapped = body == null || !hasLocalizations
      ? body
      : Localizations.override(context: context, child: body);
  return _present(
    context: context,
    barrierDismissible: barrierDismissible ?? false,
    backDismissible: barrierDismissible ?? true,
    builder: (context, animation) => _AlertTransition(
      animation: animation,
      child: _IosAlert(title: title, message: message, actions: items, content: wrapped),
    ),
  );
}

/// 显示操作列表，返回被点按钮在 [actions] 中的下标，被关闭时返回 null。
/// 取消项用 `IosAlertAction(..., cancel: true)` 传入 [actions]，会被单独放到下方的卡片里。
Future<int?> showIosActionSheet({
  required BuildContext context,
  String title = '',
  String message = '',
  required List<IosAlertAction> actions,
  bool barrierDismissible = true,
}) {
  // PC：不从窗口底部升起整宽的操作表，改为居中对话框（按钮竖排，「取消」在最下面）。
  if (isDesktopPlatform) {
    return _present(
      context: context,
      barrierDismissible: barrierDismissible,
      builder: (context, animation) => _AlertTransition(
        animation: animation,
        child: _IosAlert(title: title, message: message, actions: actions, stacked: true),
      ),
    );
  }
  return _present(
    context: context,
    barrierDismissible: barrierDismissible,
    builder: (context, animation) => _SheetTransition(
      animation: animation,
      child: _IosActionSheet(title: title, message: message, actions: actions),
    ),
  );
}

typedef _OverlayBuilder =
    Widget Function(BuildContext context, Animation<double> animation);

// 让弹层内容关闭自己并带回结果（弹层在根 Overlay 上，不经过 Navigator）。
class _IosOverlayScope extends InheritedWidget {
  final void Function(int? result) dismiss;
  const _IosOverlayScope({required this.dismiss, required super.child});

  static void dismissWith(BuildContext context, int? result) {
    context.dependOnInheritedWidgetOfExactType<_IosOverlayScope>()?.dismiss(
      result,
    );
  }

  @override
  bool updateShouldNotify(_IosOverlayScope oldWidget) =>
      oldWidget.dismiss != dismiss;
}

/// 从弹层内容内部关闭当前警告框 / 操作列表，并以 [result] 作为按钮下标返回
/// （例如输入框按键盘「完成」时等同点了确定）。
void dismissIosOverlay(BuildContext context, int? result) => _IosOverlayScope.dismissWith(context, result);

// 在根 Overlay 上插入一层弹层，关闭动画结束后移除并完成 Future。
// barrierDismissible：点遮罩是否关闭；backDismissible：返回键 / Esc 是否关闭，未指定时与前者相同
// （操作列表两者一致，Alert 分开控制）。
Future<int?> _present({
  required BuildContext context,
  required _OverlayBuilder builder,
  required bool barrierDismissible,
  bool? backDismissible,
}) {
  final overlay = Overlay.maybeOf(context, rootOverlay: true);
  if (overlay == null) return Future<int?>.value(null);
  final completer = Completer<int?>();
  late OverlayEntry entry;
  entry = OverlayEntry(
    builder: (context) => _IosOverlayLayer(
      builder: builder,
      barrierDismissible: barrierDismissible,
      backDismissible: backDismissible ?? barrierDismissible,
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

// 根 Overlay 里的一层弹层：遮罩 + 内容 + 进出场动画，并向 MuseloModalHost 登记以接收返回键。
class _IosOverlayLayer extends StatefulWidget {
  final _OverlayBuilder builder;
  final bool barrierDismissible;
  final bool backDismissible;
  final void Function(int? result) onClosed;
  const _IosOverlayLayer({
    required this.builder,
    required this.barrierDismissible,
    required this.backDismissible,
    required this.onClosed,
  });

  @override
  State<_IosOverlayLayer> createState() => _IosOverlayLayerState();
}

class _IosOverlayLayerState extends State<_IosOverlayLayer>
    with SingleTickerProviderStateMixin
    implements MuseloModalWindow {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: IosMotion.sheet,
    reverseDuration: IosMotion.sheetOut,
  )..forward();
  MuseloModalHostState? _host;
  bool _closing = false;

  @override
  bool get windowVisible => mounted && !_closing;

  @override
  void requestWindowClose() {
    if (widget.backDismissible) _dismiss(null);
  }

  @override
  void resumeWindow() {}

  void _dismiss(int? result) {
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
  Widget build(BuildContext context) {
    final theme = AppTheme.of(context);
    return _IosOverlayScope(
      dismiss: _dismiss,
      child: Stack(
        children: [
          Positioned.fill(
            child: FadeTransition(
              opacity: _controller,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: widget.barrierDismissible ? () => _dismiss(null) : null,
                child: ColoredBox(color: IosColors.scrim(theme)),
              ),
            ),
          ),
          widget.builder(context, _controller),
        ],
      ),
    );
  }
}

// Alert：缩放淡入。
class _AlertTransition extends StatelessWidget {
  final Animation<double> animation;
  final Widget child;
  const _AlertTransition({required this.animation, required this.child});

  @override
  Widget build(BuildContext context) {
    final curved = CurvedAnimation(
      parent: animation,
      curve: IosMotion.sheetCurve,
      reverseCurve: IosMotion.exit,
    );
    return FadeTransition(
      opacity: curved,
      child: ScaleTransition(
        scale: Tween<double>(begin: 1.16, end: 1).animate(curved),
        child: Center(child: child),
      ),
    );
  }
}

// Action Sheet：从底部推上来。
class _SheetTransition extends StatelessWidget {
  final Animation<double> animation;
  final Widget child;
  const _SheetTransition({required this.animation, required this.child});

  @override
  Widget build(BuildContext context) {
    final curved = CurvedAnimation(
      parent: animation,
      curve: IosMotion.sheetCurve,
      reverseCurve: IosMotion.exit,
    );
    return SlideTransition(
      position: Tween<Offset>(
        begin: const Offset(0, 1),
        end: Offset.zero,
      ).animate(curved),
      child: Align(alignment: Alignment.bottomCenter, child: child),
    );
  }
}

class _IosAlert extends StatelessWidget {
  final String title;
  final String message;
  final List<IosAlertAction> actions;

  /// 标题与说明下方的自定义内容（如输入框）。
  final Widget? content;

  /// 按钮总是竖排（PC 上的操作表：选项是一列，不并排挤压）。
  final bool stacked;
  const _IosAlert({
    required this.title,
    required this.message,
    required this.actions,
    this.content,
    this.stacked = false,
  });

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final hair = IosMetrics.hairline(context);
    final horizontal = actions.length == 2 && !stacked;
    // 按钮顺序统一（不论调用方怎么排）：两个按钮并排时「取消」在左、操作在右；竖排时「取消」在最下面。
    // 返回值仍是调用方给的下标。
    final order = [for (var i = 0; i < actions.length; i++) i];
    order.sort((a, b) {
      final ca = actions[a].cancel ? 1 : 0, cb = actions[b].cancel ? 1 : 0;
      if (ca == cb) return a.compareTo(b);
      return horizontal ? cb - ca : ca - cb;
    });

    Widget buttons;
    if (horizontal) {
      buttons = IntrinsicHeight(
        child: Row(
          children: [
            Expanded(child: _AlertButton(action: actions[order[0]], index: order[0])),
            SizedBox(
              width: hair,
              child: ColoredBox(color: IosColors.separator(theme)),
            ),
            Expanded(child: _AlertButton(action: actions[order[1]], index: order[1])),
          ],
        ),
      );
    } else {
      buttons = Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < order.length; i++) ...[
            if (i > 0)
              SizedBox(
                height: hair,
                child: ColoredBox(color: IosColors.separator(theme)),
              ),
            _AlertButton(action: actions[order[i]], index: order[i]),
          ],
        ],
      );
    }

    return Padding(
      padding: EdgeInsetsDirectional.only(
        start: MuseloSpace.xxl,
        end: MuseloSpace.xxl,
        // 键盘弹出时整体上移，避开键盘。
        bottom: MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: IosMetrics.alertWidth,
          maxHeight: MediaQuery.sizeOf(context).height * 0.76,
        ),
        child: GlassSurface(
          radius: IosMetrics.alertRadius,
          tintAmount: GlassPanel.tintAmount,
          ownLayer: true,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Flexible(
                child: SingleChildScrollView(
                  child: Padding(
                    padding: EdgeInsetsDirectional.fromSTEB(
                      scaleSizeW(16),
                      scaleSizeH(19),
                      scaleSizeW(16),
                      scaleSizeH(19),
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (title.isNotEmpty)
                          MuseloText(
                            nativeText(title),
                            size: IosType.ptHeadline,
                            fontWeight: IosType.semibold,
                            textAlign: TextAlign.center,
                            color: IosColors.label(theme),
                          ),
                        if (title.isNotEmpty && message.isNotEmpty)
                          SizedBox(height: scaleSizeH(4)),
                        if (message.isNotEmpty)
                          MuseloText(
                            nativeText(message),
                            size: IosType.ptFootnote,
                            textAlign: TextAlign.center,
                            color: IosColors.label(theme),
                          ),
                        if (content != null) ...[
                          SizedBox(height: scaleSizeH(14)),
                          content!,
                        ],
                      ],
                    ),
                  ),
                ),
              ),
              SizedBox(
                height: hair,
                child: ColoredBox(color: IosColors.separator(theme)),
              ),
              buttons,
            ],
          ),
        ),
      ),
    );
  }
}

class _AlertButton extends StatefulWidget {
  final IosAlertAction action;
  final int index;
  const _AlertButton({required this.action, required this.index});

  @override
  State<_AlertButton> createState() => _AlertButtonState();
}

class _AlertButtonState extends State<_AlertButton> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final a = widget.action;
    final color = a.destructive
        ? IosColors.destructive(theme)
        : IosColors.tint(theme);
    final weight = a.cancel || a.preferred ? IosType.semibold : IosType.regular;
    return Semantics(
      button: true,
      enabled: !a.disabled,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: a.disabled ? null : (_) => setState(() => _down = true),
        onTapUp: a.disabled ? null : (_) => setState(() => _down = false),
        onTapCancel: a.disabled ? null : () => setState(() => _down = false),
        onTap: a.disabled
            ? null
            : () {
                // 只在确认破坏性操作时给一次警示触感；普通按钮轻点不震（HIG）。
                if (a.destructive) IosHaptics.warning();
                _IosOverlayScope.dismissWith(context, widget.index);
              },
        child: ColoredBox(
          color: _down
              ? IosColors.rowHighlight(theme)
              : MuseloColors.transparent,
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: IosMetrics.touchTarget),
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: scaleSizeW(10),
                vertical: scaleSizeH(11),
              ),
              child: Center(
                child: Opacity(
                  opacity: a.disabled ? 0.4 : 1,
                  child: MuseloText(
                    nativeText(a.label),
                    size: IosType.ptBody,
                    fontWeight: weight,
                    color: color,
                    textAlign: TextAlign.center,
                    numberOfLines: 1,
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

class _IosActionSheet extends StatelessWidget {
  final String title;
  final String message;
  final List<IosAlertAction> actions;
  const _IosActionSheet({
    required this.title,
    required this.message,
    required this.actions,
  });

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final hair = IosMetrics.hairline(context);
    final inset = scaleSizeW(8);
    final radius = scaleSizeW(13);

    final options = <(int, IosAlertAction)>[];
    final cancels = <(int, IosAlertAction)>[];
    for (var i = 0; i < actions.length; i++) {
      (actions[i].cancel ? cancels : options).add((i, actions[i]));
    }

    Widget card(List<Widget> children) => GlassSurface(
      radius: radius,
      tintAmount: GlassPanel.tintAmount,
      ownLayer: true,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    );

    final hasHeader = title.isNotEmpty || message.isNotEmpty;
    return SafeArea(
      top: false,
      minimum: EdgeInsets.only(bottom: MuseloSpace.sm),
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: inset),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(context).height * 0.7,
              ),
              child: card([
                if (hasHeader) ...[
                  Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal: scaleSizeW(16),
                      vertical: scaleSizeH(14),
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (title.isNotEmpty)
                          MuseloText(
                            nativeText(title),
                            size: IosType.ptFootnote,
                            fontWeight: IosType.semibold,
                            textAlign: TextAlign.center,
                            color: IosColors.secondaryLabel(theme),
                          ),
                        if (title.isNotEmpty && message.isNotEmpty)
                          SizedBox(height: scaleSizeH(3)),
                        if (message.isNotEmpty)
                          MuseloText(
                            nativeText(message),
                            size: IosType.ptFootnote,
                            textAlign: TextAlign.center,
                            color: IosColors.secondaryLabel(theme),
                          ),
                      ],
                    ),
                  ),
                  SizedBox(
                    height: hair,
                    child: ColoredBox(color: IosColors.separator(theme)),
                  ),
                ],
                Flexible(
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (var i = 0; i < options.length; i++) ...[
                          if (i > 0)
                            SizedBox(
                              height: hair,
                              child: ColoredBox(
                                color: IosColors.separator(theme),
                              ),
                            ),
                          _SheetButton(
                            action: options[i].$2,
                            index: options[i].$1,
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ]),
            ),
            for (final c in cancels) ...[
              SizedBox(height: scaleSizeH(8)),
              card([_SheetButton(action: c.$2, index: c.$1)]),
            ],
          ],
        ),
      ),
    );
  }
}

class _SheetButton extends StatefulWidget {
  final IosAlertAction action;
  final int index;
  const _SheetButton({required this.action, required this.index});

  @override
  State<_SheetButton> createState() => _SheetButtonState();
}

class _SheetButtonState extends State<_SheetButton> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final a = widget.action;
    final color = a.destructive
        ? IosColors.destructive(theme)
        : IosColors.tint(theme);
    return Semantics(
      button: true,
      enabled: !a.disabled,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: a.disabled ? null : (_) => setState(() => _down = true),
        onTapUp: a.disabled ? null : (_) => setState(() => _down = false),
        onTapCancel: a.disabled ? null : () => setState(() => _down = false),
        onTap: a.disabled
            ? null
            : () {
                // 只在确认破坏性操作时给一次警示触感；普通按钮轻点不震（HIG）。
                if (a.destructive) IosHaptics.warning();
                _IosOverlayScope.dismissWith(context, widget.index);
              },
        child: ColoredBox(
          color: _down
              ? IosColors.rowHighlight(theme)
              : MuseloColors.transparent,
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: scaleSizeH(57)),
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: scaleSizeW(16),
                vertical: scaleSizeH(14),
              ),
              child: Center(
                child: Opacity(
                  opacity: a.disabled ? 0.4 : 1,
                  child: MuseloText(
                    nativeText(a.label),
                    size: IosType.ptTitle3,
                    fontWeight: a.cancel ? IosType.semibold : IosType.regular,
                    color: color,
                    textAlign: TextAlign.center,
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
