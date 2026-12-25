import 'dart:async';
import 'package:flutter/widgets.dart';

// 复刻原版 JS 的定时器滚动动画：每 10ms 用 easeInOutQuad 计算一次位置并 jumpTo（取整到像素）。

double _easeInOutQuad(double t, double b, double c, double d) {
  t /= d / 2;
  if (t < 1) return (c / 2) * t * t + b;
  t--;
  return (-c / 2) * (t * (t - 2) - 1) + b;
}

class _ScrollRequest {
  final double to;
  final int duration;
  final void Function()? done;
  const _ScrollRequest(this.to, this.duration, this.done);
}

class _ScrollState {
  bool active = false;
  Timer? timer;
  _ScrollRequest? next;

  void clean() {
    active = false;
    next = null;
    timer?.cancel();
    timer = null;
  }
}

// 每个 ScrollController 的动画状态。
final _states = Expando<_ScrollState>();

void Function() _start(
  ScrollController controller,
  _ScrollState state,
  _ScrollRequest request,
) {
  if (!controller.hasClients) {
    request.done?.call();
    return () {};
  }
  if (state.active) {
    state.next = request;
    return state.clean;
  }
  final start = controller.offset;
  var target = request.to;
  if (target > start) {
    final max = controller.position.maxScrollExtent;
    if (target > max) target = max;
  } else if (target < start) {
    if (target < 0) target = 0;
  }
  final change = target - start;
  if (change == 0) {
    request.done?.call();
    return () {};
  }
  if (request.duration <= 0) {
    controller.jumpTo(target);
    request.done?.call();
    return () {};
  }
  var currentTime = 0;
  void tick() {
    state.timer = null;
    if (!controller.hasClients) {
      state.clean();
      return;
    }
    currentTime += 10;
    final value = _easeInOutQuad(
      currentTime.toDouble(),
      start,
      change,
      request.duration.toDouble(),
    ).truncateToDouble();
    controller.jumpTo(value);
    if (currentTime < request.duration) {
      state.timer = Timer(const Duration(milliseconds: 10), tick);
    } else {
      final next = state.next;
      state.clean();
      if (next != null) {
        _start(controller, state, next);
      } else {
        request.done?.call();
      }
    }
  }

  state.active = true;
  tick();
  return state.clean;
}

/// 以 [duration] 毫秒动画滚动到 [to]（夹在可滚动范围内），完成后调用 [fn]；[duration] ≤ 0 时直接跳转。
/// 同一控制器上已有动画时，新请求排在当前动画结束后执行（只保留最新一个）。返回取消函数。
void Function() scrollTo(
  ScrollController controller,
  double to, {
  int duration = 300,
  void Function()? fn,
}) {
  return _start(controller, _states[controller] ??= _ScrollState(), _ScrollRequest(to, duration, fn));
}
