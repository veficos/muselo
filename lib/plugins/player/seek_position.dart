import 'dart:typed_data';

/// RN passes MusicModule.seekTo a Java float; Utils.toMillis then widens to
/// double, multiplies by 1000 and casts to long (truncation, NaN=0, saturation).
int originalSeekMilliseconds(num seconds) {
  final nativeSeconds = Float32List(1)..[0] = seconds.toDouble();
  final milliseconds = nativeSeconds[0] * 1000;
  if (milliseconds.isNaN) return 0;
  if (milliseconds >= 9223372036854775808.0) return 0x7fffffffffffffff;
  if (milliseconds <= -9223372036854775808.0) return -0x7fffffffffffffff - 1;
  return milliseconds.truncate();
}
