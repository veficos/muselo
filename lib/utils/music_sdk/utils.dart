import '../crypto_utils.dart' as crypto;
import '../index.dart' show decodeName;
import '../legacy_string.dart' show legacyString, legacyJsonNumber;
import '../../config/legacy_values.dart' show legacyTruthy;

String toMD5(String str) => crypto.toMD5(str);

/// 评论总页数：total / limit 向上取整，结果为 0 或 NaN 时按 1 页。
num commentMaxPage(dynamic total, int limit) {
  final page = (legacyJsonNumber(total) / limit).ceilToDouble();
  return legacyTruthy(page) ? page : 1;
}

/// 格式化歌手
String formatSingerName(
  dynamic singers, [
  dynamic nameKey = 'name',
  dynamic join = '、',
]) {
  return decodeName(singerNameText(singers, nameKey, join));
}

/// Text passed to the original HTML decoder, before entities are replaced.
String singerNameText(
  dynamic singers, [
  dynamic nameKey = 'name',
  dynamic join = '、',
]) {
  if (singers is List) {
    final singer = <dynamic>[];
    for (final item in singers) {
      if (item == null) throw StateError('Cannot read singer name of null');
      final key = legacyString(nameKey);
      dynamic name;
      if (item is Map) {
        name = item[key];
      } else if (key == 'length' && item is List) {
        name = item.length;
      } else if (key == 'length' && item is String) {
        name = item.length;
      } else if (item is List || item is String) {
        final index = int.tryParse(key);
        if (index != null &&
            index >= 0 &&
            '$index' == key &&
            index < item.length) {
          name = item[index];
        }
      }
      if (legacyTruthy(name)) singer.add(name);
    }
    final separator = legacyString(join);
    return singer.map(legacyString).join(separator);
  }
  return legacyString(singers ?? '');
}
