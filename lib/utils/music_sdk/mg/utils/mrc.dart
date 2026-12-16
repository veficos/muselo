const int _delta = 2654435769;
const int _minLength = 32;
const List<int> _keyArr = [
  27303562373562475,
  18014862372307051,
  22799692160172081,
  34058940340699235,
  30962724186095721,
  27303523720101991,
  27303523720101998,
  31244139033526382,
  28992395054481524,
];

List<int> _teaDecrypt(List<int> data, List<int> key) {
  final length = data.length;
  if (length >= 1) {
    var j2 = data[0];
    var j3 = (6 + (52 ~/ length)) * _delta;
    while (true) {
      final j4 = j3;
      if (j4 == 0) break;
      final j5 = 3 & (j4 >> 2);
      var j6 = length;
      while (true) {
        j6--;
        if (j6 > 0) {
          final j7 = data[j6 - 1];
          final i = j6;
          j2 =
              data[i] -
              (((j2 ^ j4) + (j7 ^ key[(3 & j6) ^ j5])) ^
                  (((j7 >> 5) ^ (j2 << 2)) + ((j2 >> 3) ^ (j7 << 4))));
          data[i] = j2;
        } else {
          break;
        }
      }
      final j8 = data[length - 1];
      j2 =
          data[0] -
          (((key[(j6 & 3) ^ j5] ^ j8) + (j2 ^ j4)) ^
              (((j8 >> 5) ^ (j2 << 2)) + ((j2 >> 3) ^ (j8 << 4))));
      data[0] = j2;
      j3 = j4 - _delta;
    }
  }
  return data;
}

String _longArrToString(List<int> data) {
  final codeUnits = <int>[];
  for (final j in data) {
    final bytes = _longToBytes(j);
    for (var i = 0; i + 1 < bytes.length; i += 2) {
      codeUnits.add(bytes[i] | (bytes[i + 1] << 8));
    }
  }
  return String.fromCharCodes(codeUnits);
}

List<int> _longToBytes(int l) {
  final result = List<int>.filled(8, 0);
  for (var i = 0; i < 8; i++) {
    result[i] = l & 0xFF;
    l >>= 8;
  }
  return result;
}

List<int> _toBigintArray(String data) {
  final length = data.length ~/ 16;
  final jArr = List<int>.filled(length, 0);
  for (var i = 0; i < length; i++) {
    jArr[i] = _toLong(data.substring(i * 16, (i * 16) + 16));
  }
  return jArr;
}

int _toLong(String str) => BigInt.parse(str, radix: 16).toSigned(64).toInt();

dynamic decrypt(dynamic data) {
  if (data == null) return data;
  if (data is num) {
    throw RangeError('Invalid array length');
  }
  if (data is! String) {
    throw TypeError();
  }
  return data.length < _minLength
      ? data
      : _longArrToString(_teaDecrypt(_toBigintArray(data), _keyArr));
}
