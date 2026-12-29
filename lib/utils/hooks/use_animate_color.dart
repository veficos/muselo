import 'package:flutter/widgets.dart';

/// 颜色过渡的默认时长。
const animateColorDuration = Duration(milliseconds: 800);

/// [color] 变化时以 [duration] 平滑过渡，并把当前插值颜色交给 [builder]。
class AnimatedColorBuilder extends StatelessWidget {
  final Color color;
  final Duration duration;
  final Widget Function(BuildContext context, Color color) builder;
  const AnimatedColorBuilder({super.key, required this.color, this.duration = animateColorDuration, required this.builder});
  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<Color?>(
        tween: ColorTween(end: color),
        duration: duration,
        builder: (context, c, _) => builder(context, c ?? color),
      );
}
