import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'modal_host.dart';
import '../../utils/system_bar_insets.dart';

/// 吞掉点击，避免点在内容上时冒泡到模态背景触发关闭。
class MuseloStopTap extends StatelessWidget {
  final Widget child;
  const MuseloStopTap({super.key, required this.child});
  @override
  Widget build(BuildContext context) => GestureDetector(
    behavior: HitTestBehavior.opaque,
    onTap: () {},
    child: child,
  );
}

/// 全屏模态层：内容通过 OverlayPortal 显示在根 Overlay 上，但组件本身仍留在原 widget 子树里（可读取所在页面的
/// 依赖）。显隐由 [MuseloModalState.setVisible] 控制，打开时淡入。
///
/// [keyHide] 控制返回键 / Esc 能否关闭，[bgHide] 控制点背景能否关闭；关闭时回调 [onHide]。
/// 所在页面被新页面完全盖住后会暂时脱离显示，App 回到前台时由 [MuseloModalHost] 恢复。
class MuseloModal extends StatefulWidget {
  final Widget child;
  final VoidCallback? onHide;
  final bool keyHide;
  final bool bgHide;
  final Color bgColor;
  final Duration duration;

  const MuseloModal({
    super.key,
    required this.child,
    this.onHide,
    this.keyHide = true,
    this.bgHide = true,
    this.bgColor = const Color(0x00000000),
    this.duration = const Duration(milliseconds: 300),
  });

  @override
  State<MuseloModal> createState() => MuseloModalState();
}

class MuseloModalState extends State<MuseloModal> implements MuseloModalWindow {
  bool _visible = false;
  // 可见性变化先记为请求，在 build 时生效；_committedVisible 在本轮微任务结束时才更新。
  bool _requestedVisible = false;
  bool _committedVisible = false;
  bool _commitScheduled = false;

  void _request(bool visible) {
    setState(() => _requestedVisible = visible);
    if (_commitScheduled) return;
    _commitScheduled = true;
    scheduleMicrotask(() {
      _commitScheduled = false;
      _committedVisible = _requestedVisible;
    });
  }

  bool _attached = true;
  OverlayPortalController? _portal;
  MuseloModalHostState? _host;
  ModalRoute<dynamic>? _owner;
  Animation<double>? _nextPageAnimation;

  @override
  bool get windowVisible => _visible && _attached;

  /// 与上一轮微任务结束时提交的可见性比较，因此同一轮里的多次调用看到的是同一个值，不会重复触发 [onHide]。
  void setVisible(bool visible) {
    if (!mounted || _committedVisible == visible) return;
    _request(visible);
    if (!visible) widget.onHide?.call();
  }

  @override
  void requestWindowClose() {
    if (!mounted || !widget.keyHide) return;
    _request(false);
    widget.onHide?.call();
  }

  void _handleBgClose() {
    if (!mounted || !widget.bgHide) return;
    _request(false);
    widget.onHide?.call();
  }

  void _handleNextPage(AnimationStatus status) {
    // 有新页面压到所在路由之上且转场完成：让模态暂时离屏，不再挡住新页面。
    if (status == AnimationStatus.completed &&
        _owner?.isCurrent == false &&
        _attached &&
        _visible) {
      setState(() => _attached = false);
    }
  }

  @override
  void resumeWindow() {
    if (!mounted || !_visible || _attached) return;
    setState(() => _attached = true);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final host = MuseloModalHost.maybeOf(context);
    if (host != _host) {
      _host?.unregister(this);
      _host = host;
      if (_visible) _host?.register(this);
    }
    _owner = ModalRoute.of(context);
    final next = _owner?.secondaryAnimation;
    if (_nextPageAnimation != next) {
      _nextPageAnimation?.removeStatusListener(_handleNextPage);
      _nextPageAnimation = next;
      next?.addStatusListener(_handleNextPage);
    }
  }

  @override
  void dispose() {
    _host?.unregister(this);
    _nextPageAnimation?.removeStatusListener(_handleNextPage);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_visible != _requestedVisible) {
      _visible = _requestedVisible;
      _committedVisible = _visible;
      if (_visible) {
        _attached = true;
        _portal = OverlayPortalController()..show();
        _host?.register(this);
      } else {
        _portal = null;
        _host?.unregister(this);
      }
    }
    if (!_visible) return const SizedBox.shrink();
    return OverlayPortal.targetsRootOverlay(
      controller: _portal!,
      overlayChildBuilder: (context) => Positioned.fill(
        child: Padding(
          padding: systemBarOverlayInsets(context),
          child: Offstage(
            offstage: !_attached,
            child: _ModalContent(
              duration: widget.duration,
              child: PopScope(
                // 挂在宿主下时返回键由 MuseloModalHost 统一处理；没有宿主时才自己拦截。
                canPop: _host != null,
                onPopInvokedWithResult: (didPop, _) {
                  if (_host == null && !didPop) requestWindowClose();
                },
                child: FocusScope(
                  parentNode: _owner?.navigator?.focusNode,
                  canRequestFocus: _attached,
                  descendantsAreFocusable: _attached,
                  autofocus: true,
                  onKeyEvent: (_, event) {
                    if (_host != null ||
                        (event.logicalKey != LogicalKeyboardKey.escape &&
                            event.logicalKey != LogicalKeyboardKey.goBack)) {
                      return KeyEventResult.ignored;
                    }
                    if (event is KeyUpEvent) requestWindowClose();
                    return KeyEventResult.handled;
                  },
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: _handleBgClose,
                    child: ColoredBox(
                      color: widget.bgColor,
                      child: widget.child,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
      child: const SizedBox.shrink(),
    );
  }
}

class _ModalContent extends StatefulWidget {
  final Duration duration;
  final Widget child;
  const _ModalContent({required this.duration, required this.child});
  @override
  State<_ModalContent> createState() => _ModalContentState();
}

class _ModalContentState extends State<_ModalContent>
    with SingleTickerProviderStateMixin {
  late final AnimationController _animation = AnimationController(
    vsync: this,
    duration: widget.duration,
  )..forward();
  @override
  void dispose() {
    _animation.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => BlockSemantics(
    child: Semantics(
      scopesRoute: true,
      explicitChildNodes: true,
      child: FadeTransition(
        opacity: _animation,
        child: Material(type: MaterialType.transparency, child: widget.child),
      ),
    ),
  );
}
