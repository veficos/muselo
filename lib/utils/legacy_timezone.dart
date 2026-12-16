import 'dart:ffi';

final class _BrokenTime extends Struct {
  @Int()
  external int second;
  @Int()
  external int minute;
  @Int()
  external int hour;
  @Int()
  external int day;
  @Int()
  external int month;
  @Int()
  external int year;
  @Int()
  external int weekDay;
  @Int()
  external int yearDay;
  @Int()
  external int daylightSaving;
  @Long()
  external int offset;
  external Pointer<Char> zone;
}

final _libc = DynamicLibrary.process();
final _allocate = _libc
    .lookupFunction<
      Pointer<Void> Function(Size, Size),
      Pointer<Void> Function(int, int)
    >('calloc');
final _free = _libc
    .lookupFunction<Void Function(Pointer<Void>), void Function(Pointer<Void>)>(
      'free',
    );
final _tzset = _libc.lookupFunction<Void Function(), void Function()>('tzset');
final _time = _libc
    .lookupFunction<Long Function(Pointer<Long>), int Function(Pointer<Long>)>(
      'time',
    );
final _localtime = _libc
    .lookupFunction<
      Pointer<_BrokenTime> Function(Pointer<Long>, Pointer<_BrokenTime>),
      Pointer<_BrokenTime> Function(Pointer<Long>, Pointer<_BrokenTime>)
    >('localtime_r');

({int offsetSeconds, bool daylightSaving}) _read(int seconds) {
  _tzset();
  final epoch = _allocate(1, sizeOf<Long>()).cast<Long>();
  if (epoch == nullptr) throw StateError('Cannot allocate date timestamp');
  Pointer<_BrokenTime> time = nullptr;
  try {
    time = _allocate(1, sizeOf<_BrokenTime>()).cast<_BrokenTime>();
    if (time == nullptr) throw StateError('Cannot allocate calendar fields');
    epoch.value = seconds;
    if (_localtime(epoch, time) == nullptr) {
      throw StateError('System localtime failed');
    }
    return (
      offsetSeconds: time.ref.offset,
      daylightSaving: time.ref.daylightSaving != 0,
    );
  } finally {
    if (time != nullptr) _free(time.cast<Void>());
    _free(epoch.cast<Void>());
  }
}

/// The original queries the current offset, rather than the date's historical
/// standard offset. All supported mobile targets use the POSIX tm layout.
int legacyStandardTimezoneOffset() {
  _tzset();
  final now = _time(nullptr);
  if (now == -1) return 0;
  final fields = _read(now);
  return fields.offsetSeconds * 1000 - (fields.daylightSaving ? 3600000 : 0);
}

bool legacyIsDaylightSaving(int equivalentSeconds) =>
    _read(equivalentSeconds).daylightSaving;
