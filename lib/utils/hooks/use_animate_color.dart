import 'package:flutter/widgets.dart';

const animateColorDuration = Duration(milliseconds: 800);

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
