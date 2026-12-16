// RN 0.73.11 Libraries/Animated/bezier.js and Easing.inOut(Easing.ease).
// The float32 lookup and iteration thresholds preserve the upstream solver.
// Portions Copyright Meta Platforms; BezierEasing Copyright 2014-2015
// Gaetan Renaudeau. MIT license; see the React Native license in this project.
import 'dart:typed_data';

double _a(double x1, double x2) => 1 - 3 * x2 + 3 * x1;
double _b(double x1, double x2) => 3 * x2 - 6 * x1;
double _c(double x1) => 3 * x1;
double _bezier(double t, double x1, double x2) =>
    ((_a(x1, x2) * t + _b(x1, x2)) * t + _c(x1)) * t;
double _slope(double t, double x1, double x2) =>
    3 * _a(x1, x2) * t * t + 2 * _b(x1, x2) * t + _c(x1);

final _samples = Float32List.fromList([
  for (var i = 0; i < 11; i++) _bezier(i * 0.1, 0.42, 1),
]);

double _ease(double x) {
  if (x == 0 || x == 1) return x;
  var interval = 0.0;
  var sample = 1;
  while (sample != 10 && _samples[sample] <= x) {
    interval += 0.1;
    sample++;
  }
  sample--;
  final distance =
      (x - _samples[sample]) / (_samples[sample + 1] - _samples[sample]);
  var t = interval + distance * 0.1;
  final slope = _slope(t, 0.42, 1);
  if (slope >= 0.001) {
    for (var i = 0; i < 4; i++) {
      final currentSlope = _slope(t, 0.42, 1);
      if (currentSlope == 0) break;
      t -= (_bezier(t, 0.42, 1) - x) / currentSlope;
    }
  } else if (slope != 0) {
    var low = interval, high = interval + 0.1;
    for (var i = 0; i < 10; i++) {
      t = low + (high - low) / 2;
      final delta = _bezier(t, 0.42, 1) - x;
      if (delta > 0) {
        high = t;
      } else {
        low = t;
      }
      if (delta.abs() <= 0.0000001) break;
    }
  }
  return _bezier(t, 0, 1);
}

double playLineDefaultEasing(double t) =>
    t < 0.5 ? _ease(t * 2) / 2 : 1 - _ease((1 - t) * 2) / 2;

List<double> playLineNativeFrames(int milliseconds) {
  final count = (milliseconds / (1000 / 60)).round();
  return [
    for (var frame = 0; frame < count; frame++)
      playLineDefaultEasing(frame / count),
    playLineDefaultEasing(1),
  ];
}
