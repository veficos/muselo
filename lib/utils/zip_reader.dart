import 'dart:convert';
import 'dart:io' show ZLibDecoder;
import 'dart:typed_data';

/// zip 中的一个条目，内容在调用 [read] 时才解压。
class ZipEntry {
  final String name;
  final int size;
  final Uint8List _zip;
  final int _localOffset, _method, _compressedSize;
  ZipEntry._(this.name, this.size, this._zip, this._localOffset, this._method, this._compressedSize);

  bool get isFile => !name.endsWith('/');

  /// 解压并返回内容。只支持 stored(0) 和 deflate(8)，其他压缩方式或数据损坏时返回 null。
  Uint8List? read() {
    final b = ByteData.sublistView(_zip);
    // 本地文件头固定 30 字节，其后是文件名与 extra 字段，二者长度以本地头为准（可能与中央目录不同）。
    if (_localOffset + 30 > _zip.length || b.getUint32(_localOffset, Endian.little) != 0x04034b50) return null;
    final start = _localOffset + 30 + b.getUint16(_localOffset + 26, Endian.little) + b.getUint16(_localOffset + 28, Endian.little);
    if (start + _compressedSize > _zip.length) return null;
    final data = Uint8List.sublistView(_zip, start, start + _compressedSize);
    try {
      return switch (_method) {
        0 => Uint8List.fromList(data),
        8 => Uint8List.fromList(ZLibDecoder(raw: true).convert(data)),
        _ => null,
      };
    } on FormatException {
      return null;
    }
  }
}

/// 解析 zip 中央目录，返回全部条目；格式不对时抛 [FormatException]。
///
/// 只服务于从源仓库压缩包里取少量小文本文件，所以不支持 zip64 与加密。刻意不引入 archive 包（约 200 KB）。
List<ZipEntry> readZipEntries(Uint8List zip) {
  final b = ByteData.sublistView(zip);
  var eocd = -1;
  // EOCD 记录至少 22 字节，末尾可能跟最多 0xffff 字节的注释，因此只在这个窗口内从后往前找签名。
  for (var i = zip.length - 22; i >= 0 && i >= zip.length - 22 - 0xffff; i--) {
    if (b.getUint32(i, Endian.little) == 0x06054b50) {
      eocd = i;
      break;
    }
  }
  if (eocd < 0) throw const FormatException('zip: end of central directory not found');
  final count = b.getUint16(eocd + 10, Endian.little);
  var p = b.getUint32(eocd + 16, Endian.little);
  final out = <ZipEntry>[];
  for (var i = 0; i < count; i++) {
    if (p + 46 > zip.length || b.getUint32(p, Endian.little) != 0x02014b50) {
      throw const FormatException('zip: bad central directory');
    }
    final method = b.getUint16(p + 10, Endian.little);
    final compressed = b.getUint32(p + 20, Endian.little);
    final size = b.getUint32(p + 24, Endian.little);
    final nameLen = b.getUint16(p + 28, Endian.little);
    final extraLen = b.getUint16(p + 30, Endian.little);
    final commentLen = b.getUint16(p + 32, Endian.little);
    final local = b.getUint32(p + 42, Endian.little);
    if (p + 46 + nameLen > zip.length) throw const FormatException('zip: bad central directory');
    final name = utf8.decode(Uint8List.sublistView(zip, p + 46, p + 46 + nameLen), allowMalformed: true);
    out.add(ZipEntry._(name, size, zip, local, method, compressed));
    p += 46 + nameLen + extraLen + commentLen;
  }
  return out;
}
