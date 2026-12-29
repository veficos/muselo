import 'dart:async';
import 'dart:math';

import '../config/legacy_values.dart' show legacyNumberString, legacyTruthy;
import 'legacy_string.dart' show legacyJsonNumber;

final _random = Random();

/// 返回 [min, max) 区间内的随机整数。
int getRandom(int min, int max) =>
    (_random.nextDouble() * (max - min)).floor() + min;

/// 把字节数格式化为带二进制单位的字符串，如 `1.50 MiB`；假值返回 `0 B`。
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

String _two(int n) => n.toString().padLeft(2, '0');

/// 按本地时间格式化日期；[format] 中的 Y/M/D/h/m/s 各替换第一次出现的位置，除年份外补齐两位。
String dateFormat(DateTime date, [String format = 'Y-M-D h:m:s']) {
  final d = date.toLocal();
  return format
      .replaceFirst('Y', d.year.toString())
      .replaceFirst('M', _two(d.month))
      .replaceFirst('D', _two(d.day))
      .replaceFirst('h', _two(d.hour))
      .replaceFirst('m', _two(d.minute))
      .replaceFirst('s', _two(d.second));
}

String _playNumFix(num value) =>
    value < 10 ? '0${legacyNumberString(value)}' : legacyNumberString(value);

/// 把秒数格式化为 `mm:ss`。
String formatPlayTime2(dynamic time) {
  final value = legacyJsonNumber(time).toDouble();
  final m = (value / 60).truncateToDouble();
  final s = value.remainder(60).truncateToDouble();
  return '${_playNumFix(m)}:${_playNumFix(s)}';
}

/// 是否包含 http(s):// 地址。
bool isUrl(String path) => RegExp(r'https?://').hasMatch(path);

/// 生成节流函数：[delay] 毫秒内最多执行一次，执行时使用窗口内最后一次调用的参数。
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

/// 生成防抖函数：最后一次调用后静默 [delay] 毫秒才执行。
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
/// 去掉文件名中不允许或有歧义的字符。
String filterFileName(String name) => name.replaceAll(_fileNameRxp, '');

/// 基于编辑距离的字符串相似度，范围 [0, 1]，1 为完全相同；任一为空返回 0。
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

/// 按 num 升序把 [data] 二分插入已排序的 [arr]；键相同时插在所有同键元素之前。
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

/// 把 [newList] 追加到 [list] 末尾，返回 [list] 本身。
List<T> arrPush<T>(List<T> list, List<T> newList) {
  list.addAll(newList);
  return list;
}

/// 把 [newList] 插到 [list] 开头，返回 [list] 本身。
List<T> arrUnshift<T>(List<T> list, List<T> newList) {
  list.insertAll(0, newList);
  return list;
}

/// 原地打乱 [array] 并返回它。
List<T> arrShuffle<T>(List<T> array) {
  array.shuffle(_random);
  return array;
}
