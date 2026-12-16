import '../../legacy_undefined.dart';
import '../../../config/legacy_values.dart' show legacyParseInt, legacyTruthy;
import '../../legacy_string.dart'
    show legacyJsonEqual, legacyJsonNumber, legacyString;
import '../../common.dart' show formatPlayTime, sizeFormate;

class TxUndefined extends LegacyUndefined {
  const TxUndefined();
}

const txMissing = TxUndefined();
bool txNullish(dynamic value) => value == null || identical(value, txMissing);
dynamic txOutput(dynamic value) => identical(value, txMissing) ? null : value;
bool txTruthy(dynamic value) =>
    !identical(value, txMissing) && legacyTruthy(value);
String txString(dynamic value) =>
    identical(value, txMissing) ? 'undefined' : legacyString(value);
num txNumber(dynamic value) =>
    identical(value, txMissing) ? double.nan : legacyJsonNumber(value);
num txParseInt(dynamic value) => legacyParseInt(txString(value));
bool txEqual(dynamic a, dynamic b) =>
    identical(a, txMissing) || identical(b, txMissing)
    ? txNullish(a) && txNullish(b)
    : legacyJsonEqual(a, b);
dynamic txRead(dynamic object, String key) {
  if (txNullish(object)) throw ArgumentError('Cannot read property $key');
  if (object is Map) return object.containsKey(key) ? object[key] : txMissing;
  if (object is List || object is String) {
    if (key == 'length') return object.length;
    final index = int.tryParse(key);
    if (index != null &&
        index >= 0 &&
        '$index' == key &&
        index < object.length) {
      return object[index];
    }
  }
  return txMissing;
}

dynamic txOptional(dynamic object, String key) =>
    txNullish(object) ? txMissing : txRead(object, key);
String txSize(dynamic value) => sizeFormate(txOutput(value));
String txTime(dynamic value) =>
    formatPlayTime(identical(value, txMissing) ? double.nan : value);
String txCover(dynamic singers, dynamic albumId, bool singerFallback) {
  if (!singerFallback) {
    return 'https://y.gtimg.cn/music/photo_new/T002R500x500M000${txString(albumId)}.jpg';
  }
  return txTruthy(txOptional(singers, 'length'))
      ? 'https://y.gtimg.cn/music/photo_new/T001R500x500M000${txString(txRead(txRead(singers, '0'), 'mid'))}.jpg'
      : '';
}

/// 按 file.size_* 依次登记 128k、320k、flac、flac24bit：[types] 追加 {type, size}，[types_] 记 type → {size}。
/// [loose128] 为 true 时 128k 用 JS 宽松相等判断是否为 0（与 320k 等的严格判断不同，保持各调用方原样）。
void txAddFileTypes(dynamic file, List<Map<String, dynamic>> types, Map<String, dynamic> types_, {required bool loose128}) {
  void add(String key, String type) {
    final size = txSize(txRead(file, key));
    types.add({'type': type, 'size': size});
    types_[type] = {'size': size};
  }

  if (loose128 ? !txEqual(txRead(file, 'size_128mp3'), 0) : txRead(file, 'size_128mp3') != 0) add('size_128mp3', '128k');
  if (txRead(file, 'size_320mp3') != 0) add('size_320mp3', '320k');
  if (txRead(file, 'size_flac') != 0) add('size_flac', 'flac');
  if (txRead(file, 'size_hires') != 0) add('size_hires', 'flac24bit');
}
