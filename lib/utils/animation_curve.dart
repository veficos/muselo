import 'package:flutter/animation.dart';

import 'native_modules/play_line_easing.dart' show playLineDefaultEasing;

/// React Native 0.73 timing default: Easing.inOut(Easing.ease).
/// Reuse the existing upstream Bezier solver, including its float32 samples.
class ReactNativeTimingCurve extends Curve {
  const ReactNativeTimingCurve();

  @override
  double transformInternal(double t) => playLineDefaultEasing(t);
}
