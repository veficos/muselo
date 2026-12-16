import 'dart:async';
import 'dart:math';

import '../config/legacy_values.dart' show legacyNumberString, legacyTruthy;
import 'legacy_date.dart';
import 'legacy_string.dart' show legacyJsonNumber;

final _random = Random();

/// 获取两个数之间的随机整数，大于等于min，小于max
int getRandom(int min, int max) =>
    (_random.nextDouble() * (max - min)).floor() + min;

String sizeFormate(dynamic size) {
  if (!legacyTruthy(size)) return '0 B';
  final value = legacyJsonNumber(size).toDouble();
  const units = ['B', 'KiB', 'MiB', 'GiB', 'TiB'];
  final number = (log(value) / log(1024)).floorToDouble();
  final unit = number.isFinite && number >= 0 && number < units.length
      ? units[number.toInt()]
      : 'undefined';
  return '${(value / pow(1024, number)).toStringAsFixed(2)} $unit';
}

/// Original toDateObj preserves both the empty result and Invalid Date.
dynamic toDateObj(dynamic date) {
  if (identical(date, legacyDateUndefined) || !legacyTruthy(date)) return '';
  if (date is String) {
    final text = date.contains('T')
        ? date
        : date.split('.')[0].replaceAll('-', '/');
    return LegacyDate(text);
  }
  if (date is num) return LegacyDate(date);
  if (date is DateTime || date is LegacyDate || date is Map || date is List) {
    return date;
  }
  return '';
}

String _dateNumFix(num n) =>
    n < 10 ? '0${legacyNumberString(n)}' : legacyNumberString(n);

/// 时间格式化 Y-M-D h:m:s, including the original Invalid Date fields.
String dateFormat(dynamic date, [String format = 'Y-M-D h:m:s']) {
  final object = toDateObj(date);
  if (!legacyTruthy(object)) return '';
  final fields =
      (object is DateTime ? LegacyDate(object) : object as LegacyDate)
          .localFields;
  return format
      .replaceFirst('Y', legacyNumberString(fields[0]))
      .replaceFirst('M', _dateNumFix(fields[1]))
      .replaceFirst('D', _dateNumFix(fields[2]))
      .replaceFirst('h', _dateNumFix(fields[3]))
      .replaceFirst('m', _dateNumFix(fields[4]))
      .replaceFirst('s', _dateNumFix(fields[5]));
}

String _playNumFix(num value) =>
    value < 10 ? '0${legacyNumberString(value)}' : legacyNumberString(value);

String formatPlayTime(dynamic time) {
  final value = legacyJsonNumber(time).toDouble();
  final m = (value / 60).truncateToDouble();
  final s = value.remainder(60).truncateToDouble();
  return m == 0 && s == 0 ? '--/--' : '${_playNumFix(m)}:${_playNumFix(s)}';
}

String formatPlayTime2(dynamic time) {
  final value = legacyJsonNumber(time).toDouble();
  final m = (value / 60).truncateToDouble();
  final s = value.remainder(60).truncateToDouble();
  return '${_playNumFix(m)}:${_playNumFix(s)}';
}

bool isUrl(String path) => RegExp(r'https?://').hasMatch(path);

/// 生成节流函数
void Function([List<dynamic>? args]) throttle(
  FutureOr<void> Function(List<dynamic>? args) fn, [
  int delay = 100,
]) {
  Timer? timer;
  List<dynamic>? args0;
  return ([List<dynamic>? args]) {
    args0 = args;
    if (timer != null) return;
    timer = Timer(Duration(milliseconds: delay), () {
      timer = null;
      fn(args0);
    });
  };
}

/// 生成防抖函数
void Function([List<dynamic>? args]) debounce(
  FutureOr<void> Function(List<dynamic>? args) fn, [
  int delay = 100,
]) {
  Timer? timer;
  return ([List<dynamic>? args]) {
    timer?.cancel();
    timer = Timer(Duration(milliseconds: delay), () {
      timer = null;
      fn(args);
    });
  };
}

final _fileNameRxp = RegExp(r'[\\/:*?#"<>|]');
String filterFileName(String name) => name.replaceAll(_fileNameRxp, '');

double similar(String a, String b) {
  if (a.isEmpty || b.isEmpty) return 0;
  if (a.length > b.length) {
    final t = b;
    b = a;
    a = t;
  }
  final al = a.length;
  final bl = b.length;
  final mp = List<int>.generate(bl + 1, (i) => i);
  for (var i = 1; i <= al; i++) {
    final ai = a[i - 1];
    var lt = mp[0];
    mp[0] = mp[0] + 1;
    for (var j = 1; j <= bl; j++) {
      final tmp = min(
        min(mp[j] + 1, mp[j - 1] + 1),
        lt + (ai == b[j - 1] ? 0 : 1),
      );
      lt = mp[j];
      mp[j] = tmp;
    }
  }
  return 1 - (mp[bl] / bl);
}

/// 排序插入
void sortInsert<T>(List<({num num, T data})> arr, ({num num, T data}) data) {
  final key = data.num;
  var left = 0;
  var right = arr.length - 1;
  while (left <= right) {
    final middle = (left + right) ~/ 2;
    if (key == arr[middle].num) {
      left = middle;
      break;
    } else if (key < arr[middle].num) {
      right = middle - 1;
    } else {
      left = middle + 1;
    }
  }
  while (left > 0) {
    if (arr[left - 1].num != key) break;
    left--;
  }
  arr.insert(left, data);
}

List<T> arrPush<T>(List<T> list, List<T> newList) {
  list.addAll(newList);
  return list;
}

List<T> arrUnshift<T>(List<T> list, List<T> newList) {
  list.insertAll(0, newList);
  return list;
}

List<T> arrShuffle<T>(List<T> array) {
  array.shuffle(_random);
  return array;
}

/// JS 中 `parseInt` 的宽松实现
int? jsParseInt(dynamic v) {
  if (v == null) return null;
  if (v is int) return v;
  if (v is num) return v.toInt();
  final m = RegExp(r'^\s*([+-]?\d+)').firstMatch(v.toString());
  return m == null ? null : int.tryParse(m.group(1)!);
}
