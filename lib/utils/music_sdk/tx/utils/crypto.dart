import 'dart:convert';

import '../../../crypto_utils.dart' show hashSHA1;

const _part1Indexes = [23, 14, 6, 36, 16, 40, 7, 19];
const _part2Indexes = [16, 1, 32, 12, 19, 27, 8, 5];
const _scrambleValues = [
  89,
  39,
  179,
  150,
  218,
  82,
  58,
  252,
  177,
  52,
  186,
  123,
  120,
  64,
  242,
  133,
  143,
  161,
  121,
  179,
];

final _b64FilterRxp = RegExp(r'[\\/+=]');

String _pickHashByIdx(String hash, List<int> indexes) =>
    indexes.map((idx) => idx < hash.length ? hash[idx] : '').join('');

String _base64Encode(List<int> data) =>
    base64.encode(data).replaceAll(_b64FilterRxp, '');

Future<String> zzcSign(String text) async {
  final hash = await hashSHA1(text);
  final part1 = _pickHashByIdx(hash, _part1Indexes);
  final part2 = _pickHashByIdx(hash, _part2Indexes);
  final part3 = <int>[
    for (var i = 0; i < _scrambleValues.length; i++)
      (_scrambleValues[i] ^
              int.parse(hash.substring(i * 2, i * 2 + 2), radix: 16)) &
          0xff,
  ];
  final b64Part = _base64Encode(part3).replaceAll(_b64FilterRxp, '');
  return 'zzc$part1$b64Part$part2'.toLowerCase();
}
