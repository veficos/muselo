import 'dart:async';
import '../config/legacy_values.dart' show legacyTrim, legacyParseInt;
import '../utils/legacy_string.dart';
import '../utils/legacy_undefined.dart';
import '../utils/legacy_type_error.dart';
import '../utils/native_modules/monotonic_clock.dart';
import '../utils/native_modules/timing.dart';

final RegExp timeFieldExp = RegExp(r'^(?:\[[\d:.]+\])+');
final RegExp timeExp = RegExp(r'\d{1,3}(:\d{1,3}){0,2}(?:\.\d{1,3})');
final RegExp _msTimeRxp = RegExp(r'\[\d{1,3}(:\d{1,3}){0,2}\.\d{3}]');

const Map<String, String> tagRegMap = {
  'title': 'ti',
  'artist': 'ar',
  'album': 'al',
  'offset': 'offset',
  'by': 'by',
};

num _defaultGetNow() => NativeTiming.isAvailable
    ? NativeTiming.current.performanceNow()
    : monotonicPerformanceNow();

/// 对应 lrc-file-parser 的 `Lines[number]`
class LyricLine {
  int time;
  String text;
  final List<String> extendedLyrics;

  LyricLine({
    required this.time,
    required this.text,
    List<String>? extendedLyrics,
  }) : extendedLyrics = extendedLyrics ?? [];

  @override
  String toString() => 'LyricLine($time, $text, $extendedLyrics)';
}

typedef Lines = List<LyricLine>;
typedef OnPlay = void Function(int line, String text);
typedef OnSetLyric = void Function(Lines lines);

void _noopPlay(int line, String text) {}
void _noopSetLyric(Lines lines) {}

String formatTimeLabel(String label) {
  return label
      .replaceFirstMapped(RegExp(r'^0+(\d+)'), (m) => m[1]!)
      .replaceAllMapped(RegExp(r':0+(\d+)'), (m) => ':${m[1]}')
      .replaceFirstMapped(RegExp(r'\.0+(\d+)'), (m) => '.${m[1]}');
}


String _requireStringMethod(dynamic value, String method) {
  if (value is String) return value;
  if (legacyNullish(value)) {
    throw LegacyTypeError(
      "Cannot read property '$method' of ${legacyString(value)}",
    );
  }
  final member = legacyProperty(value, method);
  final text = member is List || member is Map
      ? 'Object'
      : legacyString(member);
  throw LegacyTypeError('$text is not a function');
}

Iterable<dynamic> _extendedValues(dynamic value) {
  if (value is List) return value;
  if (value is String) return value.runes.map(String.fromCharCode);
  throw LegacyTypeError('iterator method is not callable');
}

void _parseExtendedLyric(
  Map<String, LyricLine> lrcLinesMap,
  dynamic extendedLyric,
) {
  final extendedLines = _requireStringMethod(
    extendedLyric,
    'split',
  ).split(RegExp(r'\r\n|\n|\r'));
  for (final rawLine in extendedLines) {
    final line = legacyTrim(rawLine);
    final result = timeFieldExp.firstMatch(line);
    if (result == null) continue;
    final timeField = result[0]!;
    final text = legacyTrim(line.replaceAll(timeFieldExp, ''));
    if (text.isEmpty) continue;
    final times = timeExp.allMatches(timeField).map((m) => m[0]!).toList();
    if (times.isEmpty) continue;
    for (final time in times) {
      final timeStr = formatTimeLabel(time);
      final targetLine = lrcLinesMap[timeStr];
      if (targetLine != null) targetLine.extendedLyrics.add(text);
    }
  }
}

abstract interface class _LyricTimeout {
  void start(void Function() callback, num timeout, num Function() getNow);
  void clear();
}

final _nativeLyricTimeouts = Expando<_TimeoutTools>('lyric module timeout');

class _TimeoutTools implements _LyricTimeout {
  _TimeoutTools(this.timing);
  final NativeTiming timing;
  num _invokeTime = 0;
  int? _animationFrameId;
  int? _timeoutId;
  void Function()? _callback;
  late num Function() _getNow;

  void _run() {
    _animationFrameId = timing.requestAnimationFrame((_) {
      _animationFrameId = null;
      final diff = _invokeTime.toDouble() - _getNow().toDouble();
      if (diff > 0) {
        if (diff < 200) {
          _run();
        } else {
          _timeoutId = timing.setTimeout(() {
            _timeoutId = null;
            _run();
          }, diff - 200);
        }
        return;
      }
      _callback!();
    });
  }

  @override
  void start(void Function() callback, num timeout, num Function() getNow) {
    _callback = callback;
    _getNow = getNow;
    _invokeTime = getNow().toDouble() + timeout.toDouble();
    _run();
  }

  @override
  void clear() {
    if (_animationFrameId != null) {
      timing.cancelAnimationFrame(_animationFrameId);
      _animationFrameId = null;
    }
    if (_timeoutId != null) {
      timing.clearTimeout(_timeoutId);
      _timeoutId = null;
    }
    _callback = null;
  }
}

/// Dart Timer fallback used when NativeTiming is unavailable (non-Android, e.g. iOS).
/// A Lyric given an explicit [Lyric.timing] owner never uses it.
class _PortableTimeoutTools implements _LyricTimeout {
  Timer? _timer;
  static final _maximumChunk = BigInt.from(2147483647) * BigInt.from(1000);
  @override
  void start(void Function() callback, num timeout, num Function() getNow) {
    clear();
    if (timeout == double.infinity) return;
    final wholeMilliseconds = timeout.truncateToDouble();
    var duration =
        BigInt.from(wholeMilliseconds) * BigInt.from(1000) +
        BigInt.from(((timeout - wholeMilliseconds) * 1000).ceil());
    if (duration.isNegative) duration = BigInt.zero;
    final startedAt = getNow().toDouble();
    var remaining = duration;
    void schedule() {
      final chunk = remaining > _maximumChunk ? _maximumChunk : remaining;
      _timer = Timer(Duration(microseconds: chunk.toInt()), () {
        _timer = null;
        final elapsed = BigInt.from(
          ((getNow().toDouble() - startedAt) * 1000).floorToDouble(),
        );
        remaining = duration - elapsed;
        if (remaining > BigInt.zero) {
          schedule();
        } else {
          callback();
        }
      });
    }

    schedule();
  }

  @override
  void clear() {
    _timer?.cancel();
    _timer = null;
  }
}

class LyricTags {
  String title = '';
  String artist = '';
  String album = '';
  dynamic offset = 0;
  String by = '';
}

class Lyric {
  dynamic lyric;
  dynamic extendedLyrics;
  LyricTags tags = LyricTags();
  Lines lines = [];
  OnPlay onPlay;
  OnSetLyric onSetLyric;
  bool isPlay = false;
  int curLineNum = 0;
  int maxLine = 0;

  /// 全局偏移时间（ms），默认 0
  num globalOffset;

  /// 歌词 offset 标签提供的偏移时间（ms）
  num offset = 0;
  bool isRemoveBlankLine;
  dynamic _playbackRate;
  num _performanceTime = 0;
  num _startTime = 0;
  final num Function() getNow;
  final NativeTiming? timing;
  late final _portableTimeout = _PortableTimeoutTools();

  _LyricTimeout get _timeoutTools {
    if (timing == null && !NativeTiming.isAvailable) return _portableTimeout;
    final owner = timing ?? NativeTiming.current;
    return _nativeLyricTimeouts[owner] ??= _TimeoutTools(owner);
  }

  Lyric({
    this.lyric = '',
    this.extendedLyrics,
    this.globalOffset = 0,
    dynamic playbackRate = 1,
    OnPlay? onPlay,
    OnSetLyric? onSetLyric,
    this.isRemoveBlankLine = true,
    num Function()? getNow,
    this.timing,
  }) : onPlay = onPlay ?? _noopPlay,
       onSetLyric = onSetLyric ?? _noopSetLyric,
       // ignore: prefer_initializing_formals
       _playbackRate = playbackRate is LegacyUndefined ? 1 : playbackRate,
       getNow = getNow ?? timing?.performanceNow ?? _defaultGetNow {
    _init();
  }

  void _init() {
    if (legacyNullish(lyric)) lyric = '';
    if (legacyNullish(extendedLyrics)) extendedLyrics = <dynamic>[];
    _initTag();
    _initLines();
    onSetLyric(lines);
  }

  void _initTag() {
    tags = LyricTags();
    final text = _requireStringMethod(lyric, 'match');
    String? match(String tag) => RegExp(
      '\\[${tagRegMap[tag]}:([^\\]]*)]',
      caseSensitive: false,
    ).firstMatch(text)?[1];
    tags.title = match('title') ?? '';
    tags.artist = match('artist') ?? '';
    tags.album = match('album') ?? '';
    tags.by = match('by') ?? '';
    final offsetStr = match('offset');
    if (offsetStr != null) tags.offset = offsetStr;
    if (offsetStr != null && offsetStr.isNotEmpty) {
      final parsedOffset = legacyParseInt(offsetStr);
      offset = parsedOffset.isNaN ? 0 : parsedOffset;
    } else {
      offset = 0;
    }
  }

  void _initLines() {
    lines = [];
    final text = _requireStringMethod(lyric, 'split');
    final isMsTime = _msTimeRxp.hasMatch(text);
    final rawLines = text.split(RegExp(r'\r\n|\n|\r'));
    final linesMap = <String, LyricLine>{};
    for (final rawLine in rawLines) {
      final line = legacyTrim(rawLine);
      final result = timeFieldExp.firstMatch(line);
      if (result == null) continue;
      final timeField = result[0]!;
      final text = legacyTrim(line.replaceAll(timeFieldExp, ''));
      if (text.isEmpty && isRemoveBlankLine) continue;
      final times = timeExp.allMatches(timeField).map((m) => m[0]!).toList();
      if (times.isEmpty) continue;
      for (final time in times) {
        final timeStr = formatTimeLabel(time);
        final exists = linesMap[timeStr];
        if (exists != null) {
          exists.extendedLyrics.add(text);
          continue;
        }
        final timeArr = timeStr.split(':');
        if (timeArr.length > 3) continue;
        while (timeArr.length < 3) {
          timeArr.insert(0, '0');
        }
        if (timeArr[2].contains('.')) {
          final parts = timeArr[2].split('.');
          timeArr.removeAt(2);
          timeArr.insertAll(2, parts);
        }
        var msTime = timeArr.length > 3 && timeArr[3].isNotEmpty
            ? timeArr[3]
            : '0';
        if (!isMsTime) {
          if (msTime.length == 1) msTime = '0$msTime';
          msTime = '${msTime}0';
        }
        linesMap[timeStr] = LyricLine(
          time:
              int.parse(timeArr[0]) * 60 * 60 * 1000 +
              int.parse(timeArr[1]) * 60 * 1000 +
              int.parse(timeArr[2]) * 1000 +
              int.parse(msTime),
          text: text,
        );
      }
    }
    for (final lrc in _extendedValues(extendedLyrics)) {
      _parseExtendedLyric(linesMap, lrc);
    }
    lines = linesMap.values.toList();
    mergeSort(lines);
    maxLine = lines.length - 1;
  }

  /// 稳定排序（与 JS Array.prototype.sort 一致）
  static void mergeSort(List<LyricLine> list) {
    final indexed = list.asMap().entries.toList()
      ..sort((a, b) {
        final c = a.value.time.compareTo(b.value.time);
        return c != 0 ? c : a.key.compareTo(b.key);
      });
    for (var i = 0; i < indexed.length; i++) {
      list[i] = indexed[i].value;
    }
  }

  num getOffsetTime() => globalOffset + offset;

  num rawCurrentTime() =>
      (getNow() - _performanceTime) * legacyJsonNumber(_playbackRate) +
      _startTime;

  num currentTime() => rawCurrentTime() + getOffsetTime();

  int _findCurLineNum(num curTime, [int startIndex = 0]) {
    if (curTime <= 0) return 0;
    final length = lines.length;
    for (var index = startIndex; index < length; index++) {
      if (curTime <= lines[index].time) return index == 0 ? 0 : index - 1;
    }
    return length - 1;
  }

  void _handleMaxLine() {
    onPlay(curLineNum, lines[curLineNum].text);
    pause();
  }

  void _refresh() {
    curLineNum++;
    if (curLineNum >= maxLine) {
      _handleMaxLine();
      return;
    }
    final curLine = lines[curLineNum];
    final curTime = currentTime();
    final driftTime = curTime - curLine.time;
    if (driftTime >= 0 || curLineNum == 0) {
      final nextLine = lines[curLineNum + 1];
      final delay =
          (nextLine.time - curLine.time - driftTime) /
          legacyJsonNumber(_playbackRate);
      if (delay > 0) {
        if (isPlay) {
          _timeoutTools.start(
            () {
              if (!isPlay) return;
              _refresh();
            },
            delay,
            getNow,
          );
        }
        onPlay(curLineNum, curLine.text);
      } else {
        final newCurLineNum = _findCurLineNum(curTime, curLineNum + 1);
        if (newCurLineNum > curLineNum) curLineNum = newCurLineNum - 1;
        _refresh();
      }
      return;
    }
    curLineNum = _findCurLineNum(curTime, curLineNum) - 1;
    _refresh();
  }

  /// 播放歌词，[curTime] 单位 ms
  void play([num curTime = 0]) {
    if (lines.isEmpty) return;
    pause();
    isPlay = true;
    _performanceTime = getNow();
    _startTime = curTime;
    curLineNum = _findCurLineNum(currentTime()) - 1;
    _refresh();
  }

  /// 暂停歌词
  void pause() {
    if (!isPlay) return;
    isPlay = false;
    _timeoutTools.clear();
    if (curLineNum == maxLine) return;
    final curLineNum0 = _findCurLineNum(currentTime());
    if (curLineNum != curLineNum0) {
      curLineNum = curLineNum0;
      onPlay(curLineNum0, lines[curLineNum0].text);
    }
  }

  /// 设置播放速率
  void setPlaybackRate(dynamic playbackRate) {
    final curTime = rawCurrentTime();
    _playbackRate = playbackRate;
    if (lines.isEmpty) return;
    if (!isPlay) return;
    play(curTime);
  }


  /// 设置歌词
  void setLyric(dynamic lyric, [dynamic extendedLyrics]) {
    if (isPlay) pause();
    this.lyric = _requireStringMethod(
      lyric,
      'replace',
    ).replaceAll('\u00A0', ' ');
    final extended = extendedLyrics ?? <dynamic>[];
    if (extended is! List) {
      throw LegacyTypeError(
        '${legacyString(legacyProperty(extended, 'map'))} is not a function',
      );
    }
    this.extendedLyrics = [
      for (final l in extended)
        _requireStringMethod(l, 'replace').replaceAll('\u00A0', ' '),
    ];
    _init();
  }
}
