import 'package:flutter/animation.dart';

/// React Native 0.73 timing default: Easing.inOut(Easing.ease), where
/// Easing.ease is the CSS bezier(0.42, 0, 1, 1) (Flutter's Curves.easeIn).
class ReactNativeTimingCurve extends Curve {
  const ReactNativeTimingCurve();

  @override
  double transformInternal(double t) => t < 0.5
      ? Curves.easeIn.transform(t * 2) / 2
      : 1 - Curves.easeIn.transform((1 - t) * 2) / 2;
}
