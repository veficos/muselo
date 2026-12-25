import 'package:flutter/widgets.dart';

/// 数值动画默认时长（毫秒）。
const defaultDuration = 800;

/// [value] 变化时以 [duration] 毫秒平滑过渡，把当前插值交给 [builder]。
class AnimatedNumberBuilder extends StatelessWidget {
  final double value;
  final int duration;
  final Widget Function(BuildContext context, double value) builder;
  const AnimatedNumberBuilder({super.key, required this.value, this.duration = defaultDuration, required this.builder});
  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
        tween: Tween(end: value),
        duration: Duration(milliseconds: duration),
        builder: (context, v, _) => builder(context, v),
      );
}

/// 挂载时从 [value] 动画到 [toValue]，只播放一次。
class AnimateOnceNumberBuilder extends StatelessWidget {
  final double value;
  final double toValue;
  final int duration;
  final Widget Function(BuildContext context, double value) builder;
  const AnimateOnceNumberBuilder({super.key, required this.value, required this.toValue, this.duration = defaultDuration, required this.builder});
  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
        tween: Tween(begin: value, end: toValue),
        duration: Duration(milliseconds: duration),
        builder: (context, v, _) => builder(context, v),
      );
}
