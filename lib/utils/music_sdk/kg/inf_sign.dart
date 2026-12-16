import '../../crypto_utils.dart' show toMD5;

/// isCDN 模式下仅附加 srcappid/clientver，然后按 key 排序拼接 key=value，首尾加盐做 md5
String infSign(Map<String, dynamic> params, {bool isCDN = true}) {
  const salt = 'NVPh5oo715z5DIWAeQlhMDsWXXQV4hwt';
  final now = DateTime.now().millisecondsSinceEpoch;
  final base = <String, dynamic>{
    'srcappid': '2919',
    'clientver': '20000',
    'clienttime': now,
    'mid': now,
    'uuid': now,
    'dfid': '-',
  };
  if (isCDN) {
    base.remove('clienttime');
    base.remove('mid');
    base.remove('uuid');
    base.remove('dfid');
  }
  final l = {...base, ...params};
  final keys = l.keys.toList()..sort();
  final s = keys.map((k) => '$k=${l[k]}').join('');
  return toMD5('$salt$s$salt');
}
