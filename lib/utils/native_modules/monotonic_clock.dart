import 'dart:ffi';
import 'dart:io';

final class _Timespec extends Struct {
  @Long()
  external int seconds;

  @Long()
  external int nanoseconds;
}

class _PosixMonotonicClock {
  _PosixMonotonicClock() {
    final library = Platform.isAndroid
        ? DynamicLibrary.open('libc.so')
        : DynamicLibrary.process();
    _read = library
        .lookupFunction<
          Int Function(Int, Pointer<_Timespec>),
          int Function(int, Pointer<_Timespec>)
        >('clock_gettime');
    _allocate = library
        .lookupFunction<
          Pointer<Void> Function(Size, Size),
          Pointer<Void> Function(int, int)
        >('calloc');
    _free = library
        .lookupFunction<
          Void Function(Pointer<Void>),
          void Function(Pointer<Void>)
        >('free');
  }

  late final int Function(int, Pointer<_Timespec>) _read;
  late final Pointer<Void> Function(int, int) _allocate;
  late final void Function(Pointer<Void>) _free;

  double now() {
    final value = _allocate(1, sizeOf<_Timespec>()).cast<_Timespec>();
    if (value == nullptr)
      throw StateError('Cannot allocate monotonic timestamp');
    try {
      if (_read(1, value) != 0) {
        throw StateError('Cannot read CLOCK_MONOTONIC');
      }
      final nanoseconds =
          value.ref.seconds * 1000000000 + value.ref.nanoseconds;
      return nanoseconds.toDouble() / 1000000.0;
    } finally {
      _free(value.cast<Void>());
    }
  }
}

final _posixClock = _PosixMonotonicClock();
final _portableClock = Stopwatch()..start();

/// Android uses the same monotonic epoch and conversion order as RN's clock.
/// Other non-POSIX development targets retain a relative, microsecond clock;
/// that fallback does not share Android's clock epoch.
double monotonicPerformanceNow() => Platform.isAndroid || Platform.isLinux
    ? _posixClock.now()
    : _portableClock.elapsedMicroseconds / 1000.0;
