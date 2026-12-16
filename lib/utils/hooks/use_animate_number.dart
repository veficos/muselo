import 'package:flutter/widgets.dart';

const defaultDuration = 800;

/// useAnimateNumber：数值变化时以 duration 过渡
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

/// useAnimateOnecNumber：挂载时从 value 动画到 toValue 一次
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
