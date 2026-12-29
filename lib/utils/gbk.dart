import 'dart:convert';
import 'dart:io' show ZLibDecoder;
import 'dart:typed_data';

// GBK（CP936）编解码，用于读写 ID3v1 等老标签和歌词文件里的中文。
//
// 码表取自 ICU gbkuni30（与原先使用的 fast_gbk 完全一致）：双字节区 0x81–0xFE × 0x40–0xFE，
// 按行优先逐项存 Unicode 码位的差分（0 为未定义），zlib 压缩后以 base64 内嵌，约 23 KB；
// 若写成 Dart Map 字面量，每个平台的二进制都要多占 1.3 MB。码表在首次使用时才解压。

const _leadMin = 0x81, _trailMin = 0x40, _trailCount = 191;

// GBK 编码 → Unicode，下标为 (lead - 0x81) * 191 + (trail - 0x40)，0 表示未定义。
Uint16List? _decodeTable;

// Unicode → GBK 编码：由解码表反推，再补上只能单向编码的私用区字符。
Map<int, int>? _encodeTable;

// 编码时遇到 GBK 中不存在的字符所写入的替代编码（与 fast_gbk 相同）。
const _replacementGbk = 0xA7F6;

Uint16List _table() {
  final cached = _decodeTable;
  if (cached != null) return cached;
  final bytes = ZLibDecoder().convert(base64.decode(_tableData));
  final deltas = Uint8List.fromList(bytes).buffer.asUint16List();
  final table = Uint16List(deltas.length);
  var prev = 0;
  for (var i = 0; i < deltas.length; i++) {
    prev = (prev + deltas[i]) & 0xFFFF;
    table[i] = prev;
  }
  return _decodeTable = table;
}

int? _lookup(int lead, int trail) {
  final row = lead - _leadMin, col = trail - _trailMin;
  if (row < 0 || row >= 126 || col < 0 || col >= _trailCount) return null;
  final u = _table()[row * _trailCount + col];
  return u == 0 ? null : u;
}

/// 严格解码 GBK：遇到未定义或不完整的双字节序列抛 [FormatException]，调用方据此回退到其他编码。
/// 双字节 FE FF（误写入的 BOM）直接跳过。
String gbkDecode(List<int> bytes) {
  final out = StringBuffer();
  for (var i = 0; i < bytes.length; i++) {
    final b = bytes[i] & 0xFF;
    if (b < 0x80) {
      out.writeCharCode(b);
      continue;
    }
    if (++i >= bytes.length) throw FormatException('Unfinished GBK octet sequence', bytes, i);
    final t = bytes[i] & 0xFF;
    if (b == 0xFE && t == 0xFF) continue;
    final u = _lookup(b, t);
    if (u == null) throw FormatException('Bad GBK encoding 0x${(b << 8 | t).toRadixString(16)}');
    out.writeCharCode(u);
  }
  return out.toString();
}

/// 编码为 GBK；GBK 中没有的字符（包括 BMP 以外的字符）写成替代编码 0xA7F6。
Uint8List gbkEncode(String s) {
  final map = _encodeTable ??= _buildEncodeTable();
  final out = BytesBuilder(copy: false);
  final units = s.codeUnits;
  for (var i = 0; i < units.length; i++) {
    final c = units[i];
    if (c < 0x80) {
      out.addByte(c);
      continue;
    }
    if (c >= 0xD800 && c <= 0xDBFF && i + 1 < units.length) i++; // 代理对整体算作一个字符。
    final g = (c >= 0xD800 && c <= 0xDFFF) ? null : map[c];
    final code = g ?? _replacementGbk;
    out
      ..addByte(code >> 8)
      ..addByte(code & 0xFF);
  }
  return out.takeBytes();
}

Map<int, int> _buildEncodeTable() {
  final table = _table();
  final map = <int, int>{};
  for (var i = 0; i < table.length; i++) {
    final u = table[i];
    if (u != 0) map[u] = ((i ~/ _trailCount) + _leadMin) << 8 | (i % _trailCount + _trailMin);
  }
  map.addAll(_encodeOnly);
  return map;
}

// gbkuni30 的单向映射：这些私用区码位可以编码，但对应的 GBK 码解码时会得到别的字符。
const _encodeOnly = <int, int>{0xE815: 0xFE50,0xE819: 0xFE54,0xE81A: 0xFE55,0xE81B: 0xFE56,0xE81C: 0xFE57,0xE81D: 0xFE58,0xE81F: 0xFE5A,0xE820: 0xFE5B,0xE821: 0xFE5C,0xE822: 0xFE5D,0xE823: 0xFE5E,0xE824: 0xFE5F,0xE825: 0xFE60,0xE827: 0xFE62,0xE828: 0xFE63,0xE829: 0xFE64,0xE82A: 0xFE65,0xE82D: 0xFE68,0xE82E: 0xFE69,0xE82F: 0xFE6A,0xE830: 0xFE6B,0xE833: 0xFE6E,0xE834: 0xFE6F,0xE835: 0xFE70,0xE836: 0xFE71,0xE837: 0xFE72,0xE838: 0xFE73,0xE839: 0xFE74,0xE83A: 0xFE75,0xE83C: 0xFE77,0xE83D: 0xFE78,0xE83E: 0xFE79,0xE83F: 0xFE7A,0xE840: 0xFE7B,0xE841: 0xFE7C,0xE842: 0xFE7D,0xE844: 0xFE80,0xE845: 0xFE81,0xE846: 0xFE82,0xE847: 0xFE83,0xE848: 0xFE84,0xE849: 0xFE85,0xE84A: 0xFE86,0xE84B: 0xFE87,0xE84C: 0xFE88,0xE84D: 0xFE89,0xE84E: 0xFE8A,0xE84F: 0xFE8B,0xE850: 0xFE8C,0xE851: 0xFE8D,0xE852: 0xFE8E,0xE853: 0xFE8F,0xE856: 0xFE92,0xE857: 0xFE93,0xE858: 0xFE94,0xE859: 0xFE95,0xE85A: 0xFE96,0xE85B: 0xFE97,0xE85C: 0xFE98,0xE85D: 0xFE99,0xE85E: 0xFE9A,0xE85F: 0xFE9B,0xE860: 0xFE9C,0xE861: 0xFE9D,0xE862: 0xFE9E,0xE863: 0xFE9F};

const _tableData =
    'eNrlfQd4VEUX6Nyyvab3XgjpJHRCb4KAIF1EOoIoCiIC0lWKgIooVUUBQRBBQKSEXhIgJIR00nvv2Wyydd7cm7blbhLN//883/vu'
    'l83uLXNnzjlz+pzBJ+AAQwcPEIAFuPR3HH2nflHfmg4WIJuv4OgbB/1R92DoG9Z8vumv5SD0fmE6d+n+IsDqC19PYDd/p86xUIss'
    'gxaarvDROwn6zqY+knRPsObPphba+ogbvIt6kt36i938PKu1daL1qZaeMI2KTV8XND/dcpUw6C2h02tCpzdtren+5hi9kQlmpN4v'
    'lh6cWa3tkTo9a3sPxogL6pCfF0wkmp/FW6Ha9ouCKMn4JK73lrbxMo0FN3o/bpImdFvSHzVu8n5TB95KIczvIjrZiuF35h60tEYy'
    'jBpnvL/xHG9SR7Do3LX2DxJRCKFHCyRjD1v+qLu5zbSkS+GYzvN4K5Z0Md40y8hWOOCtNIE3z12cEUtY81X9s0Tzs5zW+arbE47e'
    'fGqZC0TrWeo624DbYDq9+PX3ma/rz0X90eAmYI63M19xhjPc5m8cPepgpnfDeYUzzJ/25wHO2DZpxJVxHXolWrFsCFGckZrauBpL'
    'j0vg9GhbKI1Ft4zrQaaNX684+/VkfajhOrRA6GHB1Nh18cDRaYmlw5FYQNRKkU3UQSJJ1/Kb3dxTdvMbidbe40bUwNPDOs5AyyQN'
    'D9LoOtEqq0idZwjUIq4zj7BmiDZBVUBfYemNjzDiWrjOvNaXuaQJLtvUj9QzPlPb3qd/vW0WGVM5wYgJlo4UxlrlE9E8/9jAcJYR'
    'DPoBbkLC4AwcBtPpHUsPoi0jInUoWvc6YTAzcCMZgOu1ThiNndCjVNNcmdRrUR8bR08vmIa36iFMc5owIVuM+cXfkxbtzabOtdIG'
    'H44Rv9blzkQrDAgD2jD9Jn2IkoCt1wOSQevAW/XPpt88nVmEG1BKCww3/7plOtsIrgTjuNnN+CY60KaMn26jLlKHznBG2aev5enr'
    'X8bvNZ6vzBoO/rd1CsIEJkzpKEQnsEoY9H7VqT0zMBPQb5/q2x8B3iHVdxYOhIG2zowznAGHpIEMbaF9Ukez0ufVpI7cZRu1abrH'
    'hAFFsXTeYcxh2/r3xslTM1kmtC1m7kDoWEyEgeaDdwhbXQ2Gy2gR4AYzBmekS2NdGjeabe1TBtNZ416z/qad0Xl7grpzyi+/v6Fv'
    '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';
