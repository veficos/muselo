import 'dart:async';
import 'view_measurement.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'modal_host.dart';
import '../../utils/system_bar_insets.dart';

/// 阻止点击冒泡到模态背景。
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

  /// Compares against the visibility committed at the end of the last
  /// microtask batch, so multiple calls in one batch see the same value.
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
            child: ViewMeasurementRoot(
              child: _ModalContent(
                duration: widget.duration,
                child: PopScope(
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
