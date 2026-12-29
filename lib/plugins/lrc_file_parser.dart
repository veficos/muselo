import 'dart:async';
import '../config/legacy_values.dart' show legacyTrim, legacyParseInt;
import '../utils/legacy_string.dart';
import '../utils/legacy_undefined.dart';
import '../utils/legacy_type_error.dart';

// LRC 歌词解析与按时间推进的播放器，行为移植自 JS 库 lrc-file-parser（含其异常文案与边界行为，
// 例如传入非字符串时抛出与 JS 一致的 TypeError 文案）。时间单位均为毫秒。

/// 行首的一个或多个时间标签，如 `[00:12.34][01:02.03]`。
final RegExp timeFieldExp = RegExp(r'^(?:\[[\d:.]+\])+');
/// 时间标签中的时间值，如 `00:12.34`。
final RegExp timeExp = RegExp(r'\d{1,3}(:\d{1,3}){0,2}(?:\.\d{1,3})');
/// 存在三位小数的时间标签时，小数部分按毫秒解析；否则按百分秒（补零到三位）解析。
final RegExp _msTimeRxp = RegExp(r'\[\d{1,3}(:\d{1,3}){0,2}\.\d{3}]');

/// 标签名 → LRC 中的标签关键字（如 `[ti:...]`）。
const Map<String, String> tagRegMap = {
  'title': 'ti',
  'artist': 'ar',
  'album': 'al',
  'offset': 'offset',
  'by': 'by',
};

final _clock = Stopwatch()..start();

/// 单调递增的毫秒时间，相当于 JS 的 performance.now()。
num _defaultGetNow() => _clock.elapsedMicroseconds / 1000.0;

/// 一行歌词（对应 lrc-file-parser 的 `Lines[number]`）：时间（ms）、正文，以及翻译 / 罗马音等扩展歌词。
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

/// 规范化时间标签：去掉各段的前导零，使 `01:02.03` 与 `1:2.3` 视为同一时间，用作行合并的键。
String formatTimeLabel(String label) {
  return label
      .replaceFirstMapped(RegExp(r'^0+(\d+)'), (m) => m[1]!)
      .replaceAllMapped(RegExp(r':0+(\d+)'), (m) => ':${m[1]}')
      .replaceFirstMapped(RegExp(r'\.0+(\d+)'), (m) => '.${m[1]}');
}


/// 模拟 JS 对非字符串调用字符串方法时的报错；是字符串则原样返回。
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

/// 模拟 JS 对扩展歌词做迭代：列表逐项，字符串逐字符，其他抛错。
Iterable<dynamic> _extendedValues(dynamic value) {
  if (value is List) return value;
  if (value is String) return value.runes.map(String.fromCharCode);
  throw LegacyTypeError('iterator method is not callable');
}

/// 把一份扩展歌词（翻译 / 罗马音）按时间标签挂到对应主歌词行上；没有对应主歌词行的忽略。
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

/// 行切换计时器。等待时长按微秒计算，超过 Dart [Timer] 上限的长等待拆成多段，每段结束后按实际流逝时间重算剩余量。
class _TimeoutTools {
  Timer? _timer;
  static final _maximumChunk = BigInt.from(2147483647) * BigInt.from(1000);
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

  void clear() {
    _timer?.cancel();
    _timer = null;
  }
}

/// 歌词头部标签：标题、艺术家、专辑、偏移（原始值）、制作者。
class LyricTags {
  String title = '';
  String artist = '';
  String album = '';
  dynamic offset = 0;
  String by = '';
}

/// 歌词播放器：解析歌词后，按播放时间与速率定时推进当前行，并通过 [onPlay] 回调行号与正文；
/// 设置歌词后通过 [onSetLyric] 回调全部行。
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

  /// 全局偏移时间（ms），默认 0。
  num globalOffset;

  /// 歌词 offset 标签提供的偏移时间（ms）。
  num offset = 0;
  bool isRemoveBlankLine;
  dynamic _playbackRate;
  num _performanceTime = 0;
  num _startTime = 0;
  final num Function() getNow;
  final _timeoutTools = _TimeoutTools();

  Lyric({
    this.lyric = '',
    this.extendedLyrics,
    this.globalOffset = 0,
    dynamic playbackRate = 1,
    OnPlay? onPlay,
    OnSetLyric? onSetLyric,
    this.isRemoveBlankLine = true,
    num Function()? getNow,
  }) : onPlay = onPlay ?? _noopPlay,
       onSetLyric = onSetLyric ?? _noopSetLyric,
       // ignore: prefer_initializing_formals
       _playbackRate = playbackRate is LegacyUndefined ? 1 : playbackRate,
       getNow = getNow ?? _defaultGetNow {
    _init();
  }

  /// 解析标签与行，并通知新歌词。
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

  /// 解析全部歌词行：一行可带多个时间标签；同一时间的后续行作为扩展歌词并入先出现的行。
  /// 随后合并 [extendedLyrics]，并按时间稳定排序。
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

  /// 按时间稳定排序（与 JS Array.prototype.sort 的稳定性一致）。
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

  /// 总偏移：全局偏移 + 歌词 offset 标签。
  num getOffsetTime() => globalOffset + offset;

  /// 未加偏移的当前播放时间：起点时间 + 流逝时间 × 播放速率。
  num rawCurrentTime() =>
      (getNow() - _performanceTime) * legacyJsonNumber(_playbackRate) +
      _startTime;

  /// 加上偏移后的当前歌词时间。
  num currentTime() => rawCurrentTime() + getOffsetTime();

  /// 从 [startIndex] 开始找 [curTime] 所在的行号。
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

  /// 前进到下一行：时间已到则回调该行并为下一行定时；落后太多时跳行追赶；超前时回退重找。
  /// 到达最后一行时回调并暂停。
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

  /// 从 [curTime]（ms）开始播放歌词。
  void play([num curTime = 0]) {
    if (lines.isEmpty) return;
    pause();
    isPlay = true;
    _performanceTime = getNow();
    _startTime = curTime;
    curLineNum = _findCurLineNum(currentTime()) - 1;
    _refresh();
  }

  /// 暂停歌词；当前行与实际时间不一致时补发一次 [onPlay]。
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

  /// 设置播放速率；播放中会从当前时间重新开始计时。
  void setPlaybackRate(dynamic playbackRate) {
    final curTime = rawCurrentTime();
    _playbackRate = playbackRate;
    if (lines.isEmpty) return;
    if (!isPlay) return;
    play(curTime);
  }


  /// 设置歌词与扩展歌词（不间断空格替换为普通空格），并重新解析。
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
